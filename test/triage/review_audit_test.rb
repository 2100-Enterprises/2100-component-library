require "fileutils"
require "json"
require "minitest/autorun"
require "open3"
require "tmpdir"

# Runs the real script in a throwaway git repo, with a stand-in for gh.
class ReviewAuditTest < Minitest::Test
  SCRIPT = File.expand_path("../../bin/review-audit", __dir__)
  REPOSITORY = "acme/library"

  def setup
    @dir = File.realpath(Dir.mktmpdir)
    @stubs = File.join(@dir, "stubs")
    @repo = File.join(@dir, "repo")
    @responses = {}
    FileUtils.mkdir_p([@stubs, @repo])
    File.write(File.join(@stubs, "gh"), <<~RUBY)
      #!/usr/bin/env ruby
      require "json"
      responses = JSON.parse(File.read(ENV.fetch("GH_RESPONSES")))
      endpoint = ARGV.last
      abort "no stub for \#{endpoint}" unless responses.key?(endpoint)
      puts responses[endpoint].to_json
    RUBY
    File.chmod(0o755, File.join(@stubs, "gh"))

    git("init", "-q", "-b", "development")
    commit("README.md", "start")
    git("tag", "v0.1.0")
  end

  def teardown = FileUtils.remove_entry(@dir)

  def git(*arguments)
    output, status = Open3.capture2e({"GIT_AUTHOR_NAME" => "t", "GIT_AUTHOR_EMAIL" => "t@e", "GIT_COMMITTER_NAME" => "t", "GIT_COMMITTER_EMAIL" => "t@e"},
      "git", "-C", @repo, "-c", "commit.gpgsign=false", *arguments)
    assert status.success?, output
    output.strip
  end

  def commit(path, message)
    FileUtils.mkdir_p(File.dirname(File.join(@repo, path)))
    File.write(File.join(@repo, path), "#{message}\n", mode: "a")
    git("add", path)
    git("commit", "-q", "-m", message)
    git("rev-parse", "HEAD")
  end

  # Merges a branch that changes path, as PR number, with reviews of its last commit.
  def merged_pr(number, path, reviews:)
    git("checkout", "-q", "-b", "pr-#{number}")
    head = commit(path, "change #{number}")
    git("checkout", "-q", "development")
    git("merge", "-q", "--no-ff", "-m", "Merge PR #{number}", "pr-#{number}")
    merge = git("rev-parse", "HEAD")

    @responses["repos/#{REPOSITORY}/commits/#{merge}/pulls"] = [{number: number, merge_commit_sha: merge, head: {sha: head}, changed_files: 1}]
    @responses["repos/#{REPOSITORY}/pulls/#{number}/files?per_page=100"] = [[{filename: path}]]
    @responses["repos/#{REPOSITORY}/pulls/#{number}/reviews?per_page=100"] = [reviews.map { |login| {user: {login: login, type: "User"}, state: "APPROVED", commit_id: head} }]
  end

  def direct(path)
    sha = commit(path, "direct")
    @responses["repos/#{REPOSITORY}/commits/#{sha}/pulls"] = []
    sha
  end

  def audit
    responses = File.join(@dir, "responses.json")
    File.write(responses, @responses.to_json)
    Open3.capture2e({
      "PATH" => "#{@stubs}:#{ENV.fetch("PATH")}", "GH_RESPONSES" => responses,
      "GITHUB_REPOSITORY" => REPOSITORY, "GITHUB_SHA" => git("rev-parse", "HEAD")
    }, SCRIPT, chdir: @repo)
  end

  def test_passes_approved_and_unowned_changes
    merged_pr(1, "lib/a.rb", reviews: %w[the-codetrane])
    merged_pr(2, "README.md", reviews: [])
    output, status = audit

    assert status.success?, output
    assert_includes output, "2 commit(s) since v0.1.0 are clear"
  end

  def test_lists_every_unapproved_owned_change
    merged_pr(1, "lib/a.rb", reviews: %w[the-codetrane])
    sha = direct("lib/b.rb")
    merged_pr(2, "config/c.rb", reviews: [])
    merged_pr(3, "lib/d.rb", reviews: %w[someone-else])
    output, status = audit

    refute status.success?, output
    assert_includes output, "3 changes need a code owner's approval"
    assert_includes output, "#{sha[0, 7]} changes lib/b.rb outside a pull request."
    assert_includes output, "PR #2 changes config/c.rb"
    assert_includes output, "PR #3 changes lib/d.rb"
    refute_includes output, "PR #1"
  end

  def test_checks_only_since_the_last_release
    direct("lib/old.rb")
    git("tag", "v0.2.0")
    merged_pr(1, "README.md", reviews: [])
    output, status = audit

    assert status.success?, output
    assert_includes output, "since v0.2.0"
  end

  def test_stops_when_github_cant_be_asked
    merged_pr(1, "lib/a.rb", reviews: %w[the-codetrane])
    @responses.delete_if { |endpoint, _| endpoint.end_with?("/reviews?per_page=100") }
    output, status = audit

    refute status.success?, output
    assert_includes output, "Review audit stopped this release"
  end
end
