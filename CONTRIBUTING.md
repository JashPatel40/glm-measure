# Contributing to SendMe Measure

SendMe Measure is a Flutter Android app that reads a Bosch GLM laser tool over Bluetooth and records ANFD blade clearances. Readings are measurement records: they must never be lost, altered or invented. These rules exist to protect that.

This repository is private and carries no open-source licence. The code belongs to the owner; do not copy or share it outside the project.

## Before you start
1. Read [docs/ONBOARDING.md](docs/ONBOARDING.md) to set up Flutter, a phone and the git hooks.
2. Read [docs/GIT_WORKFLOW.md](docs/GIT_WORKFLOW.md) for branches, commits and pull requests.
3. Read [docs/PROTECTED_AREAS.md](docs/PROTECTED_AREAS.md) before touching Bluetooth, storage, calculations or Android signing.

## The short version
- Branch from `develop`: `feature/<short-name>` or `fix/<short-name>`.
- Commit with [Conventional Commits](https://www.conventionalcommits.org/): `fix(storage): keep raw readings when a restore is retried`.
- Open a pull request into `develop`. Fill in the whole template, including real verification results.
- Never push straight to `main` or `develop`. Never force-push shared branches.
- One logical change per pull request. Smallest change that fully solves the problem.

## Rules that are never negotiable
- **Preserve data.** Raw readings, offsets, units, timestamps and device information are stored separately and kept. Storage changes stay backward compatible; fields are added, never removed or renamed.
- **Do not invent Bluetooth commands.** Every command comes from a device driver under `lib/devices/` (the Bosch commands are in `lib/devices/bosch_glm/bosch_protocol.dart`) and a captured, documented observation.
- **The laser is only activated by an operator action.** Permanent Laser behaviour must keep working.
- **Keep identity.** The application ID (`com.example.glm_measure`) and the signing identity do not change. The one planned exception is the move from the debug key to the release key ([docs/RELEASE_PROCESS.md](docs/RELEASE_PROCESS.md)); after that move the release key never changes.
- **Keep private material out of git.** No keys, passwords, Bluetooth device addresses, raw captures, bug reports, customer data or APKs.
- **State what you did not verify.** An honest "not tested on hardware" is welcome. An invented result is not.

## Checks you must run
```text
dart run tool/validate_all.dart     # secrets, identifiers, files, layer rules
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```
The git hooks run the first checks for you. CI repeats all of them on every pull request.

## Reviews
The owner reviews every pull request. Pull requests that touch a protected area need the matching evidence in the template (tests, and a hardware record where Bluetooth is involved). See [docs/DEFINITION_OF_DONE.md](docs/DEFINITION_OF_DONE.md).

## Using AI assistants
You may use them. You stay responsible: read every changed line, run the checks yourself, and tick the disclosure box in the pull request. Assistant instruction files, prompts and session logs stay on your machine.

## Reporting problems
Use the issue templates. Security problems follow [SECURITY.md](SECURITY.md).
