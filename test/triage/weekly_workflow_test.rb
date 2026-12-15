require "json"
require "minitest/autorun"
require "open3"
require "yaml"

# The weekly ruleset check opens an issue when development stops requiring a code owner's
# approval. Its jq filter runs here against sample rules, as gh api would return them.
class WeeklyWorkflowTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def workflow = YAML.load_file(File.join(ROOT, ".github/workflows/weekly.yml"))

  def job = workflow.dig("jobs", "ruleset")

  def missing(rules)
    output, status = Open3.capture2e("jq", "-r", job.dig("env", "MISSING"), stdin_data: rules.to_json)
    assert status.success?, output
    output.lines(chomp: true)
  end

  def reviews(code_owner: true, dismiss: true)
    {type: "pull_request", parameters: {require_code_owner_review: code_owner, dismiss_stale_reviews_on_push: dismiss}}
  end

  def checks(*names) = {type: "required_status_checks", parameters: {required_status_checks: names.map { |name| {context: name} }}}

  def test_quiet_when_protected
    assert_empty missing([{type: "deletion"}, reviews, checks("CI passed")])
  end

  def test_names_everything_missing_when_unprotected
    assert_equal ["a required code-owner review that a push dismisses", "the required CI passed check"], missing([])
  end

  def test_needs_both_review_settings
    assert_equal ["a required code-owner review that a push dismisses"], missing([reviews(code_owner: false), checks("CI passed")])
    assert_equal ["a required code-owner review that a push dismisses"], missing([reviews(dismiss: false), checks("CI passed")])
  end

  def test_needs_ci_passed
    assert_equal ["the required CI passed check"], missing([reviews, checks("Something else")])
  end

  def test_can_only_read_and_open_issues
    assert_equal({"contents" => "read"}, workflow.fetch("permissions"))
    assert_equal({"contents" => "read", "issues" => "write"}, job.fetch("permissions"))
  end

  def test_the_triage_alert_is_gone
    refute workflow.fetch("jobs").key?("triage")
  end
end
