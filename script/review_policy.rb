# What counts as a high-stakes change, and whether its code owner approved it. CODEOWNERS is
# the list, and GitHub enforces it: the development ruleset requires a code owner's approval
# before a PR that changes an owned path can merge, and a push dismisses that approval. This
# reads the same file so bin/review-audit can check the result again before a release.
require "json"
require "open3"

class ReviewPolicy
  Stop = Class.new(StandardError)

  CODEOWNERS = File.expand_path("../.github/CODEOWNERS", __dir__).freeze

  # One CODEOWNERS line: the pattern, without its leading /, and the logins it names, without @.
  Rule = Struct.new(:pattern, :owners) do
    def match?(file)
      return file.start_with?(pattern) if pattern.end_with?("/")

      File.fnmatch(pattern, file, File::FNM_PATHNAME | File::FNM_DOTMATCH)
    end
  end

  # Only anchored patterns are allowed: an exact file, a directory ending in /, or a * glob
  # within one segment. Anything else raises, because a pattern GitHub reads differently from
  # this could leave a file unowned.
  def self.rules(path = CODEOWNERS)
    File.readlines(path, chomp: true).filter_map do |line|
      pattern, *owners = line.strip.split
      next if pattern.nil? || pattern.start_with?("#")

      Rule.new(anchored_pattern(path, pattern), owners.map { |owner| owner.delete_prefix("@") })
    end
  end

  def self.owned_patterns(path = CODEOWNERS) = rules(path).map(&:pattern)

  def self.anchored_pattern(path, pattern)
    raise Stop, "#{path}: #{pattern} isn't anchored. Start it with /." unless pattern.start_with?("/")
    raise Stop, "#{path}: #{pattern} globs below the top level or across segments." if pattern.include?("**") || (pattern.include?("*") && pattern.count("/") > 1)

    pattern.delete_prefix("/")
  end

  def self.owned?(file, patterns = owned_patterns)
    patterns.any? { |pattern| Rule.new(pattern, []).match?(file) }
  end

  def self.owned(paths, patterns = owned_patterns)
    paths.select { |file| owned?(file, patterns) }
  end

  # Who owns a file: as in GitHub, the last matching line decides. Nil when no line matches.
  def self.owners_of(file, rules = self.rules)
    rules.reverse.find { |rule| rule.match?(file) }&.owners
  end

  def initialize(repository, rules: self.class.rules)
    @repository = repository
    @rules = rules
  end

  def owned(paths) = paths.select { |file| self.class.owners_of(file, @rules) }

  # True when every owned path the PR changes has an approval, on the PR's last commit, from
  # one of that path's owners. A login is read only from a user's latest decisive review, so
  # a dismissed approval, or changes requested after it, doesn't count. A team owner can't be
  # checked here, so a path that only a team owns never counts as approved.
  def approved?(pull_request)
    paths = owned(changed_paths(pull_request))
    return true if paths.empty?

    approvers = approvers(pull_request)
    paths.all? { |file| self.class.owners_of(file, @rules).intersect?(approvers) }
  end

  # A rename out of an owned path counts. GitHub lists at most 3,000 files, so a shorter list
  # than the PR's own count can't be trusted.
  def changed_paths(pull_request)
    number = pull_request.fetch("number")
    files = paginated("pulls/#{number}/files?per_page=100")
    expected = pull_request["changed_files"] || api("pulls/#{number}").fetch("changed_files")
    raise Stop, "PR ##{number} changes more files than GitHub will list." if files.size != expected

    files.flat_map { |file| [file["filename"], file["previous_filename"]].compact }
  end

  def api(path)
    JSON.parse(gh("repos/#{@repository}/#{path}"))
  end

  def paginated(path)
    JSON.parse(gh("--paginate", "--slurp", "repos/#{@repository}/#{path}")).flatten
  end

  def gh(*arguments)
    run_command("gh", "api", *arguments)
  end

  def run_command(*command)
    output, status = Open3.capture2e(*command)
    raise Stop, "#{command.first(3).join(" ")} failed: #{output.strip}" unless status.success?

    output
  end

  private

  DECISIVE = %w[APPROVED CHANGES_REQUESTED DISMISSED].freeze

  def approvers(pull_request)
    head = pull_request.dig("head", "sha") || raise(Stop, "PR ##{pull_request["number"]} has no head commit.")

    latest_decisions(pull_request.fetch("number"))
      .select { |_, review| review["state"] == "APPROVED" && review["commit_id"] == head }
      .keys
  end

  # Each person's latest approval, request for changes or dismissal, by login. Bots don't count.
  def latest_decisions(number)
    paginated("pulls/#{number}/reviews?per_page=100")
      .select { |review| DECISIVE.include?(review["state"]) && review.dig("user", "type") == "User" }
      .to_h { |review| [review.dig("user", "login"), review] }
  end
end
