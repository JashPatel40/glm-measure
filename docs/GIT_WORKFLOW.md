# Git workflow

## Branches
| Branch | Purpose | Who changes it |
|---|---|---|
| `main` | Released, hardware-validated code. Every release tag points here. | Pull request from `develop` only |
| `develop` | Integration. Next release candidate. CI must be green. | Pull requests from feature and fix branches |
| `feature/<name>` | One new capability | Contributor, branched from `develop` |
| `fix/<name>` | One bug fix | Contributor, branched from `develop` |
| `release/vX.Y.Z` | Version, changelog and known-issues update for one release | Branched from `develop`, merged to `main` (see [RELEASE_PROCESS.md](RELEASE_PROCESS.md)) |
| `hotfix/<name>` | Urgent fix to a released version | Branched from `main`, merged to `main` and back to `develop` |

Names are lowercase with hyphens. Delete a `feature/*`, `fix/*`, `chore/*` or `release/*` branch by hand after it merges. Never delete `main` or `develop`, and do not turn on GitHub's "automatically delete head branches": it would delete `develop` when you merge it into `main`.

## Commits
[Conventional Commits](https://www.conventionalcommits.org/). The `commit-msg` hook rejects anything else.

```text
<type>(<optional scope>): <what changed, imperative, 72 characters or fewer>
```
Types: `feat` `fix` `perf` `refactor` `docs` `test` `build` `ci` `chore` `security` `revert` `release`.

Good: `fix(inspection): save the physical-button reading once`
Bad: `fixed stuff`, `wip`, `update`

The type feeds the changelog, so choose it honestly.

## Pull requests
1. Push your branch and open a pull request into `develop`.
2. The title is a Conventional Commit subject.
3. Fill in the template completely. Evidence is pasted, never summarised from memory.
4. CI must pass: validators, analyze, tests, debug build.
5. The owner reviews. Protected areas ([PROTECTED_AREAS.md](PROTECTED_AREAS.md)) need extra evidence.
6. Merge with **squash** for small changes, **merge commit** when the individual commits are worth keeping. Never rebase shared branches.

## Merging to `main`
Only from `develop`, only after the release checklist in [RELEASE_PROCESS.md](RELEASE_PROCESS.md): CI green and the hardware validation record filled in. Open a pull request `develop` into `main`, review it, and merge with a **merge commit** so `main` shows where each batch of work landed.

## What happens at each step
| You do | What runs automatically | What comes out |
|---|---|---|
| `git commit` on your branch | `pre-commit` validators on staged files; `commit-msg` format check | The commit is accepted or refused on your machine |
| `git push` your branch | `pre-push` blocks `main` and `develop`, runs analyze and tests | The branch is on GitHub |
| Open or update a pull request into `develop` | CI: validators, format (advisory), analyze, tests, debug build | A green or red check on the pull request |
| Merge into `develop` | CI again on the merged result | `develop` stays releasable. No APK is stored |
| Open a pull request `develop` into `main` | CI again | Evidence for the release, in the pull request template |
| Merge into `main` | CI again; when it passes, **Build APK (main)** | An APK attached to a GitHub pre-release named `main-<commit>` |
| Push a tag `vX.Y.Z` (later, when signing is set up) | CI, then **Release** | A signed APK in a draft release, for you to review and publish |

Nothing is deployed to S3 or any server. The only places a build can end up are the Releases page of this repository and your own download.

## Asking before pushing
Pushing triggers CI and is visible to others. Commit locally as often as you like; push when you have run the checks. Assistants and scripts must ask the owner before any `git push`.

The `pre-push` hook blocks direct pushes to `main` and `develop`. An intentional owner push is `ALLOW_PROTECTED_PUSH=1 git push`.

## Why hooks and CI, not branch protection
GitHub branch protection and rulesets are not available on a private repository without a paid plan (the API returns HTTP 403). Until the plan changes, three layers stand in:
1. **Local hooks** reject bad commits, bad messages and direct pushes.
2. **CI on every pull request** repeats the checks where they cannot be skipped.
3. **The owner** is the only person who merges.

If the repository moves to a plan that supports protection, enable it using [GITHUB_SETTINGS.md](GITHUB_SETTINGS.md).

## Undoing things
- Local, unpushed: `git reset` or `git restore` is fine.
- Pushed to a shared branch: add a new commit (`git revert`). Do not rewrite history.
- Stored data is not reverted by reverting code. If a change touched storage, check the data after reverting.
