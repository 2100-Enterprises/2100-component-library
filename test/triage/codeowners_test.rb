require "minitest/autorun"
require "open3"
require "tmpdir"
require_relative "../../script/review_policy"
require_relative "review_policy_test"

# CODEOWNERS decides whose review GitHub requires, and ReviewPolicy::SENSITIVE decides what
# bin/pr-triage holds back. Until the label gate goes, the two have to agree.
class CodeownersTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  def tracked
    output, status = Open3.capture2("git", "-C", ROOT, "ls-files")
    assert status.success?, "git ls-files failed"
    output.lines(chomp: true)
  end

  def patterns = ReviewPolicy.owned_patterns

  def test_every_sensitive_file_is_owned
    sensitive = ReviewPolicy.new("acme/library").sensitive(tracked)

    refute_empty sensitive
    assert_equal sensitive, ReviewPolicy.owned(sensitive, patterns)
  end

  # Every sample path the policy test calls sensitive, tracked or not, is owned too.
  def test_every_sample_sensitive_path_is_owned
    sample = ReviewPolicyTest::SENSITIVE

    assert_equal sample, ReviewPolicy.owned(sample, patterns)
    assert_empty ReviewPolicy.owned(ReviewPolicyTest::HARMLESS, patterns)
  end

  def test_codeowners_owns_itself
    assert ReviewPolicy.owned?(".github/CODEOWNERS", patterns)
  end

  def test_every_pattern_matches_a_tracked_file
    files = tracked

    patterns.each do |pattern|
      assert ReviewPolicy.owned(files, [pattern]).any?, "#{pattern} matches no tracked file"
    end
  end

  def test_matcher
    owned = ["lib/", "Gemfile", "*.gemspec"]

    assert ReviewPolicy.owned?("lib/a/b.rb", owned)
    assert ReviewPolicy.owned?("Gemfile", owned)
    assert ReviewPolicy.owned?("component_library_2100.gemspec", owned)
    refute ReviewPolicy.owned?("Gemfile.lock", owned)
    refute ReviewPolicy.owned?("docs/lib/notes.md", owned)
    refute ReviewPolicy.owned?("library/x.rb", owned)
    refute ReviewPolicy.owned?("gemfiles/old.gemspec", owned)
  end

  def test_refuses_patterns_it_cant_read_the_way_github_does
    ["lib/", "/**", "/lib/**/*.rb", "/app/*/x.rb"].each do |pattern|
      Dir.mktmpdir do |dir|
        path = File.join(dir, "CODEOWNERS")
        File.write(path, "# comment\n\n/Gemfile @someone\n#{pattern} @someone\n")

        assert_raises(ReviewPolicy::Stop) { ReviewPolicy.owned_patterns(path) }
      end
    end
  end

  def test_skips_comments_and_blank_lines
    Dir.mktmpdir do |dir|
      path = File.join(dir, "CODEOWNERS")
      File.write(path, "# /not/a/pattern\n\n  /Gemfile   @someone\n")

      assert_equal ["Gemfile"], ReviewPolicy.owned_patterns(path)
    end
  end
end
