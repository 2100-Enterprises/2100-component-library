require "minitest/autorun"
require "yaml"

class ReleaseWorkflowTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def workflow = YAML.load_file(File.join(ROOT, ".github/workflows/release.yml"))

  def job = workflow.dig("jobs", "release")

  # YAML reads the bare key "on" as true.
  def test_runs_only_for_a_version_change_on_development
    assert_equal ["development"], workflow.dig(true, "push", "branches")
    assert_equal ["lib/component_library_2100/version.rb"], workflow.dig(true, "push", "paths")
  end

  def test_publishes_only_after_ci_and_the_review_audit
    assert_equal %w[ci audit], job.fetch("needs")
    assert_equal "./.github/workflows/ci.yml", workflow.dig("jobs", "ci", "uses")
  end

  # The audit walks back to the last release tag, so it needs the whole history.
  def test_the_audit_reads_full_history_and_can_write_nothing
    audit = workflow.dig("jobs", "audit")
    checkout = audit.fetch("steps").first

    assert_equal 0, checkout.dig("with", "fetch-depth")
    assert_equal false, checkout.dig("with", "persist-credentials")
    assert(audit.fetch("steps").any? { |step| step["run"] == "bin/review-audit" })
    assert_equal({"contents" => "read", "pull-requests" => "read"}, audit.fetch("permissions"))
  end

  def test_only_the_publish_job_can_write
    assert_equal({"contents" => "read"}, workflow.fetch("permissions"))
    assert_equal({"contents" => "write"}, job.fetch("permissions"))
  end

  def test_ci_checks_the_release_on_every_pr
    ci = YAML.load_file(File.join(ROOT, ".github/workflows/ci.yml"))
    assert(ci.dig("jobs", "package", "steps").any? { |step| step["run"] == "bin/release check" })
  end
end
