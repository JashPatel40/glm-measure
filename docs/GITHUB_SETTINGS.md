# GitHub settings checklist

Settings live on GitHub, not in the repository, so they are applied by hand once and re-checked when the team or plan changes. Nothing here has been applied by a script.

## What the plan allows today
Checked on 10 Dec 2026 against `JashPatel40/glm-measure` (private):

| Feature | Status |
|---|---|
| Branch protection (`/branches/main/protection`) | Unavailable: HTTP 403 "Upgrade to GitHub Pro or make this repository public" |
| Rulesets (`/rulesets`) | Unavailable: same 403 |
| GitHub Actions | Available |
| Dependabot alerts and version updates | Available |
| Pull request template, Markdown issue templates, CODEOWNERS file | Available (CODEOWNERS is advisory without protection) |
| YAML issue forms (`.yml`) | Not available here: GitHub reported 0 templates for valid forms on `main`, and community threads say forms are not offered on private repositories. The issue templates are Markdown for that reason |

Because protection is unavailable, the repository relies on hooks, CI and the owner ([GIT_WORKFLOW.md](GIT_WORKFLOW.md)).

## Apply now
1. **Settings, General, Pull Requests**
   - Allow squash merging: on. Allow merge commits: on. Allow rebase merging: **off** (one history style).
   - Automatically delete head branches: leave **off**. With it on, GitHub deletes the head branch of every merged pull request, and the `develop` into `main` pull request has `develop` as its head, so `develop` itself would be deleted. Branch protection would prevent that, but this plan has none. Delete finished `feature/*`, `fix/*` and `chore/*` branches by hand instead.
2. **Settings, Actions, General, Workflow permissions**: "Read repository contents and packages permissions". Workflows that need more ask for it explicitly, as `release.yml` does.
3. **Settings, Code security**: enable the dependency graph, Dependabot alerts and Dependabot security updates.
4. **Labels**: `hardware`, `needs-hardware-test`, `security` and `blocked` were created on 11 Dec 2026; `dependencies`, `bug` and `enhancement` already existed.
5. **Settings, Secrets and variables, Actions**
   - `DEBUG_KEYSTORE_BASE64`: needed for the automatic APK on `main`. How to set it without displaying it: [RELEASE_PROCESS.md](RELEASE_PROCESS.md), "Signing identity".
   - `RELEASE_KEYSTORE_BASE64`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS`, `RELEASE_KEY_PASSWORD`: only when the first signed release is planned.
   - Never paste any of them into issues or chat.
5b. **Storage**: GitHub Free gives 500 MB shared by Actions artifacts and packages (checked in GitHub's billing documentation, 10 Dec 2026). The workflows keep APKs out of artifacts for this reason. Release assets are not part of that pool.
6. **Default branch**: keep `main`. Day-to-day work happens on `develop`.

## Apply when the plan supports protection (Pro, or a public repository)
Protect `main` and `develop`:
- Require a pull request before merging; require the owner's review
- Require status checks to pass: `Gate (validators, format, analyze)`, `Test`, `Build debug APK`
- Require branches to be up to date; require conversation resolution
- Block force pushes and branch deletion
- Do not allow bypass, including administrators, on `main`

Example (do not run until the plan supports it):
```text
gh api -X PUT repos/JashPatel40/glm-measure/branches/main/protection --input protection.json
```
`protection.json` sets `required_status_checks.contexts` to the three job names above, `enforce_admins` to true, `required_pull_request_reviews.required_approving_review_count` to 1, and `allow_force_pushes` to false.

## When a second contributor joins
- Invite with **Write** access, never Admin.
- Add their handle to [../.github/CODEOWNERS](../.github/CODEOWNERS) for the areas they own.
- Have them run the steps in [ONBOARDING.md](ONBOARDING.md) and open their first pull request as a small, reviewed change.
- The ERP repository has 21 collaborators (20 with write access) and none of the pull requests sampled had a required review. Without protection, "who may merge" is only a habit. Keep the owner as the single merger.

## Review every quarter
- Collaborators and their permissions
- Secrets: remove unused ones, rotate old ones
- Stale branches (the ERP repository has 100 or more, none protected; delete merged branches)
- Dependabot pull requests waiting for hardware validation
