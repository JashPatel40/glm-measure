# Definition of done

A change is done when every box that applies is ticked and the evidence is written down. "Probably works" is not done.

## Every change
- [ ] The smallest change that fully solves the problem; no unrelated edits
- [ ] `dart run tool/validate_all.dart` passes
- [ ] `flutter analyze --no-fatal-infos` shows no new warnings or errors
- [ ] `flutter test` passes; new logic has a test
- [ ] `flutter build apk --debug` succeeds
- [ ] Documentation and `CHANGELOG.md` updated where behaviour changed
- [ ] No secrets, device addresses, captures, APKs or customer data in the diff

## Storage or data format change
- [ ] Data written by the previous release still loads
- [ ] Raw reading, offset, unit, timestamp and device fields are unchanged on a sample
- [ ] Backup from the previous release restores; counts match
- [ ] No field removed or renamed; new fields are optional
- [ ] Failure case tested: an interrupted write loses nothing

## Calculation change
- [ ] Tests assert exact values with a stated tolerance
- [ ] Every unit and a negative result are covered
- [ ] The calculation has no UI imports

## Bluetooth change
- [ ] Decoding covers only observed frames, with a replay test
- [ ] No new command was invented; any command is documented with its capture source
- [ ] Physical button capture saves one reading
- [ ] App capture saves one reading
- [ ] Permanent Laser on and off both work, with the reference level you used recorded
- [ ] Reconnect works
- [ ] A hardware validation record is attached ([HARDWARE_TESTING.md](HARDWARE_TESTING.md))

## Release
- [ ] Everything in [RELEASE_PROCESS.md](RELEASE_PROCESS.md) phases 0 to 6

## Writing the evidence
Use [evidence/TEMPLATE.md](evidence/TEMPLATE.md) for anything longer than a pull request description. State the build, the date, what you ran and the real result. List what you did not verify.
