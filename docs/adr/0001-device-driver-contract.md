# ADR 0001: Device driver contract

- Status: accepted
- Date: 11 Dec 2026
- Deciders: owner

## Context
The app was written for one tool, the Bosch GLM 100-25 C. Its service IDs, commands, name pattern and frame decoding were read directly inside the Bluetooth session class (`lib/diagnostics.dart`). The owner expects to support other Bosch models and other makes of tool, and to change functionality over time, without disturbing the parts that already work: stored readings, calculations, inspections and reports.

## Decision
Everything specific to a family of tools lives in a **driver** under `lib/devices/`. A driver implements `DeviceDriver` (`lib/devices/device_driver.dart`): name hint, service and characteristic UUIDs, the enable and measure commands, frame decoding and laser-ready detection. `Diagnostics` takes a driver (the Bosch one by default) and asks it for those facts. The Bosch protocol moved, unchanged, to `lib/devices/bosch_glm/`.

The rules are enforced by `tool/validators/layer_boundaries.dart`: device code is pure Dart, may only reach outside its own folder to import the contract, and the rest of the app imports a `*_driver.dart` file, never a protocol file.

## Options considered
| Option | For | Against |
|---|---|---|
| Contract plus one folder per device (chosen) | New device is a new folder; shared code is untouched; checks can enforce it | A small amount of indirection |
| Copy the Bluetooth session per device | No shared contract to design | Every fix to scanning, connection or capture has to be repeated |
| Keep one class and add `if (bosch) ... else ...` | Least code today | Each new tool touches the code that already works, including Permanent Laser handling |

## Consequences
- **No behaviour change.** Evidence: the 27 existing tests pass unchanged apart from import paths; the fixture replay prints the same result before and after; `bosch_protocol.dart` is a 100 percent rename with no edited lines; six new tests cover the driver, including a made-up second device used through the same `Diagnostics`.
- **Adding a device** means a new folder with its protocol file and driver, replay tests from real captures, and a hardware validation record. No command or frame layout may be invented.
- **Not built yet:**
  - choosing between several drivers at run time (today there is one, set at construction);
  - a field on stored readings saying which driver produced them (it can be added as an optional field, so old records stay valid);
  - quantity types for angle, area or volume, which `docs/ARCHITECTURE.md` already says need a storage migration;
  - capability flags for tools that differ from the Bosch (for example reference-level control).
- Log text and the stored file name `verified-bosch.json` keep their Bosch wording on purpose: changing them is a behaviour change and a storage change, and belongs to a later step.
