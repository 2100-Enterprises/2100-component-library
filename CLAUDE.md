# component_library_2100

A Rails engine gem of ViewComponents, Stimulus controllers and a Tailwind theme, used by the
2100 Enterprises apps. The repo is public, so never put secrets, client names or internal
hostnames in code, commits or PRs.

[README.md](README.md) is the reference for components, theming, development, merging and
releasing. Read its **Development**, **Merging** and **Releasing** sections before changing how
any of those work. This file only adds what an agent needs on top.

## Commands

```bash
bundle exec rake test                       # unit and component tests (Minitest), no browser
bundle exec rake test:system                # browser tests in test/system, needs Chrome
bundle exec ruby -Itest test/system/combobox_system_test.rb   # one file
bundle exec rubocop
```

There is no `bin/rails`, `bin/setup` or `bin/ci`: it's a gem, not an app. Tests boot a small
in-process app from `test/test_helper.rb`. `Gemfile.lock` isn't committed.

## Rules

- **Branches:** work on a feature branch and open a PR into `development`, then turn on
  auto-merge with `gh pr merge --auto --merge`. Never push to `development` directly. `gh`
  and `git push` act as the 2100-enterprises-agent GitHub App, not as a person.
- **Every change ships with tests** in `test/`, mirroring `app/` and `lib/`. A new component
  also needs a Lookbook preview, or `test/previews_test.rb` fails.
- **Owned paths need a person.** A PR that changes a path in `.github/CODEOWNERS`, including
  `.claude/` and this file, waits for a code owner's approval and merges itself after it. Say
  so in the PR description. Don't approve, merge by hand or try to get around the ruleset:
  those are a person's to do.
- **Nothing reaches an app until a release.** Note user-visible changes under `## Unreleased`
  in `CHANGELOG.md`. Only a person raises the version.
- **Pin GitHub Actions to a full commit SHA.** The repo's Actions policy requires it.
