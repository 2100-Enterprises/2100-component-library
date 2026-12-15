require "minitest/autorun"
require "yaml"

class DependabotAutoMergeWorkflowTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def workflow = YAML.load_file(File.join(ROOT, ".github/workflows/dependabot-auto-merge.yml"))

  def job = workflow.dig("jobs", "enable")

  # YAML reads the bare key "on" as true. A plain pull_request run gets no write token or
  # secrets on a fork's PR, so this file never needs pull_request_target.
  def test_runs_on_pull_request_only
    assert_equal ["pull_request"], workflow.fetch(true).keys
  end

  def test_acts_only_on_dependabots_prs_into_development
    assert_includes job.fetch("if"), "github.event.pull_request.user.login == 'dependabot[bot]'"
    assert_includes job.fetch("if"), "github.event.pull_request.base.ref == 'development'"
  end

  def test_grants_nothing_but_read
    assert_equal({}, workflow.fetch("permissions"))
    assert_equal({"contents" => "read"}, job.fetch("permissions"))
  end

  def test_never_checks_out_code
    refute(job.fetch("steps").any? { |step| step["uses"].to_s.start_with?("actions/checkout") })
  end

  # The App's installation can do more than this needs, so the token asks for less.
  def test_narrows_the_app_token
    app = job.fetch("steps").first.fetch("with")
    assert_equal "${{ github.event.repository.name }}", app.fetch("repositories")
    assert_equal %w[permission-contents permission-pull-requests permission-workflows], app.keys.grep(/\Apermission-/).sort
  end

  # A merge made with GITHUB_TOKEN starts no workflows, so the App's token turns auto-merge on.
  def test_enables_auto_merge_with_the_app_token
    step = job.fetch("steps").last
    assert_equal "${{ steps.app.outputs.token }}", step.dig("env", "GH_TOKEN")
    assert_includes step.fetch("run"), "gh pr merge --auto --merge"
  end
end
