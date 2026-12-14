## Why
<!-- The problem or need. Link the issue or hardware finding if there is one. -->

## What changed
<!-- Behaviour and files, in plain words. Say what you deliberately left alone. -->

## Type
<!-- Keep one. The PR title must follow Conventional Commits: fix(storage): ... -->
- [ ] fix
- [ ] feat
- [ ] refactor / chore / docs / test / ci

## Protected areas touched
<!-- See docs/PROTECTED_AREAS.md. Delete the lines that do not apply. -->
- [ ] Bluetooth protocol or capture (`lib/devices/`, `diagnostics.dart`)
- [ ] Storage, history or backup (`json_storage.dart`, `measurement_history.dart`, `backup.dart`)
- [ ] Calculations or reports
- [ ] Android identity, permissions or signing
- [ ] Pipeline, hooks or validators
- [ ] None of the above

## Data and compatibility
- [ ] Raw readings, offsets, units and timestamps are still stored separately and unchanged
- [ ] Existing stored records still load (no field removed or renamed, new fields are optional)
- [ ] Restore and backup still accept files written by the previous release
- [ ] Not applicable (no storage change)

## Hardware safety
- [ ] No new Bluetooth command was invented; commands come from a driver under `lib/devices/`
- [ ] The laser is only activated by an operator action
- [ ] Permanent Laser behaviour is unchanged or re-tested
- [ ] Not applicable (no Bluetooth change)

## Verification evidence
<!-- Paste real results. "Not run" is acceptable; an invented result is not. -->
| Check | Result |
|---|---|
| `dart run tool/validate_all.dart` | |
| `flutter analyze --no-fatal-infos` | |
| `flutter test` (count passed) | |
| `flutter build apk --debug` | |
| Physical device and Bosch tool (what was done, which build) | |

## Not verified and risks
<!-- Anything you could not check, and what could go wrong. -->

## Rollback
<!-- How to undo this safely. Stored data is not reverted by reverting code: say so if it matters. -->

## Checklist
- [ ] No secrets, signing keys, Bluetooth device addresses, captures or customer data in this change
- [ ] Documentation updated where behaviour changed (`docs/`, `CHANGELOG.md`)
- [ ] Tests added or updated for new logic
- [ ] Application ID and signing identity are unchanged
- [ ] AI assistance used: yes / no. If yes, I reviewed every changed line myself
