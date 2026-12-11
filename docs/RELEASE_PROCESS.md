# Release process

A release is a tagged, signed APK built by CI from `main`. Nothing reaches an operator's phone without passing every phase below.

## Phases and gates
| Phase | Where | Gate to leave it | Evidence |
|---|---|---|---|
| 0. Local | Contributor's machine | Hooks pass: validators, commit message, analyze, tests | Hook output |
| 1. Pull request | `feature/*` or `fix/*` into `develop` | CI green: validators, analyze, tests, debug build. Owner review | Pull request template |
| 2. Integration | `develop` | CI green on the merged result. A local debug build installs and starts | CI run |
| 3. Hardware validation | Phone and real tool | [HARDWARE_TESTING.md](HARDWARE_TESTING.md) filled in for this build | Hardware validation issue |
| 4. Release candidate | `release/vX.Y.Z` into `main` | Version, changelog, known issues updated. CI green | Pull request |
| 4b. Main build | Merge into `main` | CI passes, then **Build APK (main)** attaches a release-mode APK (not an app bundle) to a pre-release `main-<commit>` | Pre-release with `SHA256SUMS.txt` |
| 5. Release | Tag `vX.Y.Z` on `main` | CI repeats all checks, builds the signed APK, creates a **draft** release | Draft release with `SHA256SUMS.txt` |
| 6. Publish | GitHub release | Owner installs the signed APK on a clean phone, checks it, then publishes | Install note |
| 7. After release | Field | Watch for reports for one week. Roll back if needed | Issues |

Phases 3 and 6 are manual because only a person with the tool can do them. They are not optional.

## Versioning
`pubspec.yaml` holds `version: MAJOR.MINOR.PATCH+BUILD`. The tag is `v` plus the part before `+`.
- PATCH: fixes. MINOR: new capability, backward compatible. MAJOR: a stored-data format change that needs migration.
- Increase `BUILD` on every release; Android uses it as the version code and it must only go up.
- The version changes in the release pull request. A bot never commits version bumps to a branch (the ERP repository does; that races with other pushes).

## Cutting a release
1. `git checkout develop && git pull`, then `git checkout -b release/vX.Y.Z`.
2. Update `pubspec.yaml`, add a `## [X.Y.Z] - date` section to `CHANGELOG.md`, update [KNOWN_ISSUES.md](KNOWN_ISSUES.md).
3. Open a pull request into `main`. Attach the hardware validation record.
4. After it merges: `git tag vX.Y.Z` on `main`, then `git push origin vX.Y.Z`.
5. Review the draft release, install the APK, publish.

The release workflow refuses to run when the tag does not match `pubspec.yaml`, when the changelog has no section for the version, or when the signing secrets are missing. It never signs with the debug key.

## Where the APK is stored
On GitHub, on this repository's **Releases** page, because that is the one place that is free for large files and does not count against the storage limit.

| Place | Used? | Why |
|---|---|---|
| S3 or any other server | No | Not needed; nothing is deployed anywhere |
| Your PC | Only if you download it | Builds run on GitHub's machines, not yours. Download from the Releases page in a browser (you must be signed in; the repository is private), or run `gh release download main-<commit>` |
| Actions artifacts | Only the small coverage file | GitHub Free has 500 MB shared by artifacts and packages. One debug APK is about 165 MB, so a few runs would block all uploads |
| GitHub Releases | **Yes** | No total size limit, files up to 2 GiB, not part of the 500 MB pool |

Pre-releases named `main-<commit>` accumulate. They use no quota; delete old ones from the Releases page when the list gets long.

Because the repository is private, only people with access can download. There is no public link.

## Signing identity (read before the first automatic build)
An APK can only update the app already installed on a phone when both are signed with the **same key**. A debug APK built on GitHub would otherwise get a new random key on every run and could not update your phone (it would also break the "keep the signing identity" rule).

So the main build uses the project's own debug key, stored as a repository secret:
1. On your PC, the key is `%USERPROFILE%\.android\debug.keystore`. It is a secret; do not paste it anywhere.
2. Store it without displaying it (run this yourself, once, in PowerShell):
   `[Convert]::ToBase64String([IO.File]::ReadAllBytes("$env:USERPROFILE\.android\debug.keystore")) | gh secret set DEBUG_KEYSTORE_BASE64 -R JashPatel40/glm-measure`
3. Until that secret exists the workflow does not build; it prints a warning explaining why.

The main build is a **release-mode** APK (about 49 MB, optimised), signed with this same existing key. Checked on this PC on 10 Dec 2026: a release APK built that way has the same signing certificate as the debug builds already installed on the phone, so it installs over them as an update.

A debug key is acceptable for internal testing. For anything you hand to other people, create a proper release key and sign with it (see below). A different key means existing installs must be migrated: export a backup, install the new build, restore.

**Release mode has not been validated on the Bosch yet.** It is optimised and behaves differently from the debug builds you have tested. Install the first main-<commit> build and run [HARDWARE_TESTING.md](HARDWARE_TESTING.md) before trusting it.

## Signing for tagged releases
- Secrets (set by the owner in the repository settings): `RELEASE_KEYSTORE_BASE64`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS`, `RELEASE_KEY_PASSWORD`.
- The key stays offline and backed up. Losing it means installed users cannot update in place.
- **First signed release:** an app signed with a different key cannot replace the installed debug build. Export a backup, verify it, then migrate. Plan this once, before the first signed release.
- `applicationId` and the signing identity are never changed casually. See [DATABASE.md](DATABASE.md).

## Data checks before every release
- The previous release's backup file restores on the new build.
- Existing history and inspections load with no loss (compare counts before and after).
- Raw values, offsets, units and timestamps are unchanged on a sample of records.

## Rollback
1. Publish the previous release again, or re-install its APK. Keep it available.
2. Do not delete user data. Code can be reverted; stored records cannot.
3. Revert the faulty change on `develop` with a new commit, then release a patch.
4. Record what happened in the changelog and in [KNOWN_ISSUES.md](KNOWN_ISSUES.md).

## What the ERP repository teaches us here
It promotes through four channels (staging, beta, stable, master), each with its own workflow, a quality gate before every deploy, a skipped-step summary, and an auto-opened promotion pull request. We keep the ideas (gates, summaries, one-way promotion, release notes from commit prefixes) and drop the parts that do not fit a single-app, single-channel product: version-bump bot commits and a workflow per channel.
