require "minitest/autorun"
require "open3"
require "tmpdir"
require_relative "../../script/review_policy"

# CODEOWNERS decides whose approval GitHub requires before a merge, and bin/review-audit reads
# it again before a release. These keep the file readable the same way by both.
class CodeownersTest < Minitest::Test
  ROOT = File.expand_path("../..", __dir__)

  OWNED = %w[
    .claude/settings.json
    .github/CODEOWNERS
    .github/dependabot.yml
    .github/workflows/ci.yml
    .rubocop.yml
    CLAUDE.md
    Gemfile
    LICENSE
    Rakefile
    SECURITY.md
    app/javascript/component_library_2100/index.js
    bin/release
    bin/review-audit
    component_library_2100.gemspec
    config/importmap.rb
    gemfiles/oldest.gemfile
    lib/component_library_2100.rb
    lib/component_library_2100/version.rb
    lib/generators/component_library_2100/install/install_generator.rb
    lib/tasks/component_library_2100.rake
    script/review_policy.rb
  ].freeze

  NOT_OWNED = %w[
    CHANGELOG.md
    README.md
    app/assets/tailwind/component_library_2100/engine.css
    app/components/component_library_2100/button_component.rb
    docs/lib/notes.md
    test/components/button_component_test.rb
  ].freeze

  def tracked
    output, status = Open3.capture2("git", "-C", ROOT, "ls-files")
    assert status.success?, "git ls-files failed"
    output.lines(chomp: true)
  end

  def patterns = ReviewPolicy.owned_patterns

  def test_owned_paths
    assert_equal OWNED, ReviewPolicy.owned(OWNED, patterns)
    assert_empty ReviewPolicy.owned(NOT_OWNED, patterns)
  end

  def test_every_owned_path_has_an_owner
    OWNED.each { |file| refute_empty ReviewPolicy.owners_of(file).to_a, "#{file} has no owner" }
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

  def codeowners(text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "CODEOWNERS")
      File.write(path, text)
      yield path
    end
  end

  def test_refuses_patterns_it_cant_read_the_way_github_does
    ["lib/", "/**", "/lib/**/*.rb", "/app/*/x.rb"].each do |pattern|
      codeowners("# comment\n\n/Gemfile @someone\n#{pattern} @someone\n") do |path|
        assert_raises(ReviewPolicy::Stop) { ReviewPolicy.owned_patterns(path) }
      end
    end
  end

  def test_skips_comments_and_blank_lines
    codeowners("# /not/a/pattern\n\n  /Gemfile   @someone\n") do |path|
      assert_equal ["Gemfile"], ReviewPolicy.owned_patterns(path)
    end
  end

  # As in GitHub, the last matching line decides, and a line with no owners leaves a path
  # owned by nobody who can approve it.
  def test_owners_of_takes_the_last_match
    codeowners("/lib/ @ana @raj\n/lib/secret.rb @ana\n/config/\n") do |path|
      rules = ReviewPolicy.rules(path)

      assert_equal %w[ana raj], ReviewPolicy.owners_of("lib/a.rb", rules)
      assert_equal %w[ana], ReviewPolicy.owners_of("lib/secret.rb", rules)
      assert_equal [], ReviewPolicy.owners_of("config/x.rb", rules)
      assert_nil ReviewPolicy.owners_of("README.md", rules)
    end
  end
end
