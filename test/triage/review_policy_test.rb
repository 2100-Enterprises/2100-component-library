require "minitest/autorun"
require_relative "../../script/review_policy"

# approved? decides whether bin/review-audit lets an owned change into a release. GitHub's
# answers are stubbed in place of gh.
class ReviewPolicyTest < Minitest::Test
  HEAD = "abc123"
  OLD = "def456"

  class StubbedPolicy < ReviewPolicy
    def initialize(files:, reviews:)
      super("acme/library", rules: [Rule.new("lib/", %w[ana raj]), Rule.new("lib/secret.rb", %w[ana]), Rule.new("config/", [])])
      @files = files
      @reviews = reviews
    end

    def paginated(path)
      return @files if path.end_with?("/files?per_page=100")
      return @reviews if path.end_with?("/reviews?per_page=100")

      raise "no stub for #{path}"
    end
  end

  def pull_request(changed_files) = {"number" => 7, "head" => {"sha" => HEAD}, "changed_files" => changed_files}

  def review(login, state, commit = HEAD, type: "User")
    {"user" => {"login" => login, "type" => type}, "state" => state, "commit_id" => commit}
  end

  def approved?(paths, reviews, files: nil)
    files ||= paths.map { |path| {"filename" => path} }
    StubbedPolicy.new(files: files, reviews: reviews).approved?(pull_request(files.size))
  end

  def test_needs_nothing_when_no_owned_path_changes
    assert approved?(%w[README.md], [])
  end

  def test_an_owner_approving_the_last_commit
    assert approved?(%w[lib/a.rb README.md], [review("raj", "APPROVED")])
  end

  def test_an_approval_of_an_older_commit_doesnt_count
    refute approved?(%w[lib/a.rb], [review("raj", "APPROVED", OLD)])
  end

  def test_a_reviewer_who_doesnt_own_the_path_doesnt_count
    refute approved?(%w[lib/a.rb], [review("someone", "APPROVED")])
    refute approved?(%w[lib/secret.rb], [review("raj", "APPROVED")])
  end

  def test_a_dismissed_approval_doesnt_count
    refute approved?(%w[lib/a.rb], [review("raj", "DISMISSED")])
  end

  def test_changes_requested_after_an_approval_wins
    refute approved?(%w[lib/a.rb], [review("raj", "APPROVED"), review("raj", "CHANGES_REQUESTED")])
    assert approved?(%w[lib/a.rb], [review("raj", "APPROVED"), review("raj", "COMMENTED")])
  end

  def test_a_bot_approval_doesnt_count
    refute approved?(%w[lib/a.rb], [review("ana", "APPROVED", type: "Bot")])
  end

  def test_every_owned_path_needs_one_of_its_own_owners
    refute approved?(%w[lib/a.rb lib/secret.rb], [review("raj", "APPROVED")])
    assert approved?(%w[lib/a.rb lib/secret.rb], [review("ana", "APPROVED")])
  end

  def test_a_path_owned_by_nobody_is_never_approved
    refute approved?(%w[config/x.rb], [review("ana", "APPROVED")])
  end

  def test_a_rename_out_of_an_owned_path_counts
    refute approved?(nil, [], files: [{"filename" => "docs/a.rb", "previous_filename" => "lib/a.rb"}])
  end

  def test_refuses_a_file_list_shorter_than_the_pr
    policy = StubbedPolicy.new(files: [{"filename" => "README.md"}], reviews: [])

    assert_raises(ReviewPolicy::Stop) { policy.approved?(pull_request(3001)) }
  end
end
