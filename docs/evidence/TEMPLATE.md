# Verification note: <change or release name>

Copy this file to `docs/evidence/<date>-<short-name>.md` for work that needs a record beyond a pull request description, such as a release or a storage migration. Pattern taken from the ERP repository's verification notes: write exactly what was run so a reviewer does not need to re-run it.

| | |
|---|---|
| Date | |
| Branch and commit | |
| App version | |
| Author | |

## Environment
Flutter and Dart versions, Android version and phone, tool model. Say anything unusual (for example, a build assembled outside Gradle).

## What was run
For each check: the command or action, what you expected, and the real result.

| # | Check | Result |
|---|---|---|
| 1 | `dart run tool/validate_all.dart` | |
| 2 | `flutter analyze --no-fatal-infos` | |
| 3 | `flutter test` | |
| 4 | `flutter build apk --debug` | |
| 5 | Install over previous build, data still present | |
| 6 | Hardware: physical button, app capture, Permanent Laser on and off, reconnect | |

## Data checks (storage changes only)
Counts and a sample of values before and after. Never include real customer data.

## Not verified
Everything you did not do, and why. A short honest list.

## Result
PASS, FAIL or PARTIAL, and the one-line reason.
