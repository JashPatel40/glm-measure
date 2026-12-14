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

## Release key
One key signs every APK we hand out: the automatic `main-<commit>` pre-releases and the tagged releases. **The debug key is never used for release builds**, and `build-apk.yml` refuses to publish an APK signed with an Android debug certificate.

| | |
|---|---|
| Created | 11 Dec 2026, on the owner's PC |
| Where | `%USERPROFILE%\.sendme-release\`: `sendme-release.jks` (the key) and `signing.env` (its passwords). Readable by the owner's Windows account only |
| Type | RSA 4096, alias `sendme-release`, valid until 28 Apr 2054 |
| Certificate SHA-256 | `6E:87:3D:08:A6:AB:56:C7:5F:B8:05:89:CA:B2:AB:78:40:8A:9F:9C:87:6C:D7:EB:E8:BC:16:52:0F:A8:45:A4` (public; compare with `apksigner verify --print-certs` to confirm an APK is genuine) |

**Back it up now.** This folder cannot be recreated. If it is lost, installed apps can never be updated in place. Copy the whole folder to two separate offline places (for example a USB stick and a password manager). Never put it in git, chat, e-mail or cloud notes; the validators block `.jks`, `.keystore` and `.env` files.

**Build locally:** `powershell -ExecutionPolicy Bypass -File tool/build_release.ps1` loads the key for that one build, builds `app-release.apk` and prints its SHA-256.

**Let GitHub build it:** run `tool/set_release_secrets.ps1` once. It uploads `RELEASE_KEYSTORE_BASE64`, `RELEASE_STORE_PASSWORD`, `RELEASE_KEY_ALIAS` and `RELEASE_KEY_PASSWORD` and prints only their names. Until all four exist, **Build APK (main)** builds nothing and says why.

## Moving the installed app to the release key (one time)
The app on the phone today is signed with the old debug key. Android refuses to update an app with an APK signed by a different key, so the first move needs a backup:
1. In the app, menu, **Export backup**. Keep the file somewhere other than the phone.
2. Uninstall the app. Its stored data is deleted with it.
3. Install the release APK.
4. Menu, **Restore backup**. Compare the number of readings and inspections with before.

The backup holds history, inspections and templates. It does not hold the remembered-tool shortcut or the display settings (decimal places), so reconnect the tool and set those again. After this move every APK must be signed with the release key.

## Release mode and the hardware
A release APK is optimised and behaves differently from the debug builds tested so far. Run [HARDWARE_TESTING.md](HARDWARE_TESTING.md) on the first release APK before relying on it.

The Bluetooth diagnostics button (bug icon) exists only in debug builds, so a release APK has no log screen. To capture a log on hardware, use a debug build (`flutter run` or `flutter build apk --debug`).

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
