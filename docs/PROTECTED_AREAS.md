# Protected areas

Some files can corrupt a measurement, lose a record, or change what a physical tool does. Changes there need more evidence. Everything else can move faster. The pattern comes from the ERP repository's "protected files" rule; the areas are specific to this app.

Code owners ([.github/CODEOWNERS](../.github/CODEOWNERS)) are asked to review these paths.

## Bluetooth protocol and device capture
| Files | `lib/devices/` (every driver and protocol file), `lib/diagnostics.dart`, `docs/BOSCH_PROTOCOL.md`, `test/capture_test.dart`, `tool/check_bosch_fixture.dart` |
|---|---|
| Why | A wrong decode produces a wrong measurement that looks plausible. A wrong command can change the tool. |
| Rules | Only decode frames that were observed. Never invent a command: add it to the device's protocol file under `lib/devices/` with a captured source. The laser is only activated by an operator action. Permanent Laser must keep working. Only `diagnostics.dart` talks to the Bluetooth plugin. A driver is pure Dart and only imports its own folder and the contract; the validators check this. |
| Evidence | A replay test of the captured frames, plus a hardware validation record for the reference levels and Permanent Laser setting you touched. |

## Storage, history and backup
| Files | `lib/json_storage.dart`, `lib/measurement_history.dart`, `lib/backup.dart`, `docs/DATABASE.md` |
|---|---|
| Why | Readings are the product. They cannot be re-measured later. |
| Rules | Raw reading, offset, derived result, unit, timestamp and device information stay separate. Fields are added, never removed or renamed. A write is staged before it is committed. Restore merges and never replaces. Reverting code does not revert stored data. |
| Evidence | A test that loads data written by the previous version. Counts before and after on a restore. |

## Calculations and reports
| Files | `lib/inspection_units.dart`, `lib/inspection_report.dart` |
|---|---|
| Why | Clearance = raw distance minus offset. A rounding or unit slip is silent. |
| Rules | Calculation code has no UI imports. Tests assert exact values with a stated tolerance, never "greater than zero". |
| Evidence | Tests for every unit and for negative results. |

## Android identity, permissions and signing
| Files | `android/`, `pubspec.yaml`, `pubspec.lock` |
|---|---|
| Why | Changing the application ID or signing key stops in-place updates. A new permission changes what users agree to. |
| Rules | `com.example.glm_measure` and the signing identity are unchanged, except the one-time move from the debug key to the release key described in [RELEASE_PROCESS.md](RELEASE_PROCESS.md). No credentials in files. Dependencies stay pinned. A `universal_ble` update needs hardware validation. |
| Evidence | Install over the previous build on a phone and confirm data survives. |

## Pipeline and guard rails
| Files | `.github/`, `.githooks/`, `tool/` |
|---|---|
| Why | These protect every other area. |
| Rules | A change that weakens a check needs a written reason in the pull request. |
| Evidence | `dart run tool/validate_all.dart --self-test` passes. |

## Everything else
UI layout, copy and styling can be changed freely, as long as the layer rules hold: calculation and storage code never imports UI, and UI never decodes Bluetooth frames. `dart run tool/validate_all.dart` enforces the layer rules.
