# gh-repo-init

A `gh` CLI extension that walks a GitHub repository up to a consistent baseline — merge strategy,
commit message format, branch cleanup, and starter agent instruction files.

GitHub has no account-level, organization-level, or template-level defaults for any of this. Repos
created from a template don't inherit it either. So every new repository starts on stock settings,
and you re-pick the same handful of options by hand, or more likely forget to.

This asks once and applies the answers.

## Install

```bash
gh extension install oak-wildwood/gh-repo-init
```

Requires [`gh`](https://cli.github.com) and [`jq`](https://jqlang.github.io/jq/).

## Use

```bash
cd your-repo
gh repo-init
```

Run it from inside a clone of the repo you want to set up. It reads the repo from that checkout's
remote, shows you what's currently set, asks what you want, and applies it. Settings and files always
go to that same repo; there's no option to point it at a different one.

```bash
gh repo-init --dry-run           # show what would change, touch nothing
gh repo-init --yes               # take the recommended answer to everything
```

Re-running is safe. Settings converge, and existing files are never overwritten.

## What it asks about

**Merge strategy.** Squash-only, squash-plus-rebase, everything, or leave it alone. The default
keeps rebase available as an escape hatch for the occasional branch whose individual commits are
worth preserving.

**Squash commit message.** Pull request title alone, or title plus description. Title-only pairs
well with conventional commits: the PR title becomes the commit subject, so it's the permanent
record rather than a label on a discussion.

**Branch cleanup.** Whether merged branches delete themselves.

**Branch protection**, as a ruleset. Off by default, because a misconfigured rule can lock a solo
maintainer out of their own default branch. When enabled it requires a pull request but *no*
reviewers — you can't approve your own PR, so requiring one would make the branch unmergeable — and
blocks deletion and force-pushes. It asks for the name of a status check to require, since a fresh
repo has none and requiring a context that never reports leaves the branch stuck.

It also asks whether repository admins may bypass it. Worth answering deliberately: with bypass the
rule is a guardrail you can step over, and `git push` to a protected branch will succeed while
printing what looks like a rejection. Note that a ruleset-protected branch returns 404 from the
classic `/branches/*/protection` endpoint, so checking protection the old way reports "not
protected".

**Agent instruction files.** `AGENTS.md`, a `CLAUDE.md` that imports it, the Claude Code GitHub
workflow, and `.gitignore` entries for agent-local files. Each is asked about separately (defaulting
to yes for the two Claude workflows, since every recent repo has wanted them) and skipped if already
present. Like `claude-nightly.yml`, `claude.yml` is a thin caller into this repo's reusable
`.github/workflows/claude.yml`, pinned to a `@v1`-style tag so a fix there doesn't change your repo's
behavior until you move the pin.

**A nightly cron for unattended work.** Only offered once the Claude Code GitHub workflow is
present, since it reuses that same GitHub App and `CLAUDE_CODE_OAUTH_TOKEN`. Asks for the cron
schedule (default `0 9 * * *`, ~2am Pacific — GitHub cron runs in UTC). Each night it claims the
oldest open issue labeled `claude-task` with no open blocker, runs Claude against it at the model
tier its `model:haiku` / `model:sonnet` / `model:opus` label picks (`model:fable` issues are handed
back for a local session instead), and always opens a pull request for review rather than merging
anything itself. `claude-nightly.yml` is a thin caller into this repo's reusable
`.github/workflows/nightly.yml`, pinned the same way as `claude.yml`. Its default `--allowedTools`
ships with `npm` as a placeholder — override the `allowed_tools` input for whatever the project
actually uses to install and test. `allowed_tools` only pre-approves tools, so the nightly also
passes `--disallowedTools` for subagents (`Agent`), `ScheduleWakeup`, `CronCreate` and `Monitor`.
Those all hand work off and wait for a later notification, and a headless run ends as soon as
the agent ends its turn, so that notification never arrives. Issues that need parallel research
belong in a cloud session (`claude --cloud`), not the nightly.

Adding the nightly cron creates the standard label set if any are missing: `claude-task`,
`claude-in-progress`, `human-task`, and the four `model:*` tier labels.

**Flytrap, on request.** On by default. Adds `flytrap.yml`, which runs
[Flytrap](https://github.com/oak-wildwood/flytrap) when a collaborator with write access comments
`@flytrap` on a pull request: one comment-only review with a verdict, a summary, and an inline
comment per finding, with a one-click suggested change where it has one. It needs the
`CLAUDE_CODE_OAUTH_TOKEN` secret but not the Claude GitHub App, since it posts with the workflow's
own `github.token`, so it's offered whether or not `claude.yml` is present. Read-only, and nothing
runs it automatically. It only runs from the default branch's copy of the workflow, so merge it
before trying it. Like the other workflows it's pinned to a `@v1` tag, so a Flytrap fix
reaches your repo when a release is cut, not the moment it merges. Flytrap cuts its own `v1` releases, so nothing needs
moving here when it ships one.

**A conventional-commit check on pull request titles.** Only offered when your earlier answers made
the PR title the commit subject — under a merge commit, or a message format that keeps the branch
commits, a wrong title is untidy rather than permanent, and a check nobody needs is just a red X
people learn to ignore. Fifteen lines of `grep`, no third-party action to pin.

**A PR checks skeleton, on request.** Off by default. Adds `pr-checks.yml`, which runs on every push to
a pull request and cancels the run still going for the previous commit, so a burst of pushes costs one
run of Actions minutes instead of one each. It can't know how your project installs, lints, tests or
builds, so its last step fails on purpose until you replace it. A skeleton that passed would be a
check nobody was running.

**Dependabot.** On by default. Adds `.github/dependabot.yml` for weekly update PRs: one grouped PR
for GitHub Actions, and, when there's a `package.json`, one grouped PR for npm minor and patch
updates plus one per major version. Private repos get a monthly schedule instead, since their Actions minutes are metered and each Dependabot PR runs CI. Titles start `chore: bump`, so they pass the title check. A
Dependabot PR is only as safe to merge as the checks it runs, so when nothing runs tests on pull
requests yet, the summary says so and points at the PR checks skeleton.

## Releasing a fix

Merging to `main` here doesn't change anything for a repo pinned to `@v1` — that's the point of the
pin. To roll a fix out, move the tag deliberately: `gh workflow run release.yml --ref main -f
tag=v1`. It's `workflow_dispatch`-only on purpose, so a fix ships when you choose to ship it rather
than the instant it merges. The workflow skips itself on any ref other than `main`, and creates the
tag if it doesn't exist yet (for a new major version like `v2`).

## Keeping the model IDs current

`actions/lib/resolve-model.sh` maps the `haiku`, `sonnet` and `opus` tiers to model IDs for every
repo's `@claude` and Nightly runs. `.github/workflows/model-drift.yml` checks those IDs on the 8th of
each month against the model status table on Anthropic's
[model deprecations page](https://platform.claude.com/docs/en/about-claude/model-deprecations). When
a tier's model is deprecated or retired, or its family has a newer active model, it opens a
`claude-task` issue titled **Model tiers are out of date** for this repo's Nightly. The fix still
needs a release (above) before other repos get it. The same workflow re-enables this repo's
scheduled workflows each month, since GitHub turns them off after 60 days without activity in a
public repository.

## Fixes to the templates reach new repos only

The `@v1` workflows (`claude.yml`, `claude-nightly.yml`, `flytrap.yml`) pick up a fix when you move
the tag. Everything else is a template: it's copied once and never overwritten, so a fix to a template
reaches repositories created afterward and nothing that already has the file. To adopt one in an
existing repo, copy the change by hand. The one that saves the most Actions minutes is cancelling
superseded runs. Add this to any workflow that runs on `pull_request`, but not to a deploy or release
workflow, where cancelling partway can leave things half done:

```yaml
concurrency:
  group: pr-checks-${{ github.event.pull_request.number }}
  cancel-in-progress: true
```

The other is `pr-title.yml`: drop `synchronize` from its `types`, since a push can't change a title.

## Why there's no skill or plugin here

The script asks its own questions in plain shell prompts, which works for everyone — whichever
assistant you use, or none.

The division it's built around: **deterministic work belongs in the script**, because applying
settings has exactly one right answer and shouldn't route through a model that might transpose a
flag. **Judgment work belongs to you**, because writing a repository's `AGENTS.md` requires knowing
what the project is for and what breaks quietly in it.

The `AGENTS.md` template reflects that. It's a skeleton of prompts rather than filled-in prose,
because a generic `AGENTS.md` is worse than none: it occupies the slot where real knowledge should
go while teaching an agent nothing. [AGENTS.md](./AGENTS.md) in this repo tells any agent how to
help you fill it in — one file, no per-vendor variants to maintain.

## License

MIT — see [LICENSE](./LICENSE).
