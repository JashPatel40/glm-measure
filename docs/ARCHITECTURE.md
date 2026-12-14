# Architecture

`main.dart` coordinates BLE discovery, connection and measurement events. Everything specific to a measuring tool lives in a driver under `lib/devices/`: the contract is `lib/devices/device_driver.dart`, and the Bosch GLM driver with its frame decoder is in `lib/devices/bosch_glm/`. `lib/diagnostics.dart` runs the Bluetooth session and asks the driver for the names, UUIDs, commands and frame decoding. `measurement_history.dart` stores readings. Inspection setup, capture, unit conversion and reporting live in the `inspection_*` modules. Android platform channels open the document picker and print preview.

The current record represents a distance in metres. Area, volume and angle support will require explicit quantity types, compatible units and a storage migration.

## Adding a device
1. Create a folder under `lib/devices/` named for the device family, with its protocol file and a `<name>_driver.dart` implementing `DeviceDriver`.
2. Take every command and frame layout from a capture. Keep captures and device addresses local; commit only sanitized frames as test fixtures.
3. Add replay tests like `test/device_driver_test.dart` and `test/capture_test.dart`, then a hardware validation record (`docs/HARDWARE_TESTING.md`).
4. Do not edit shared code for one device. The validators reject a driver that imports Flutter, a plugin, another device or app code, and reject app code that imports a protocol file instead of a driver.

Today `Diagnostics` is given one driver (Bosch by default). Choosing between several drivers at run time is not built yet; see `docs/adr/0001-device-driver-contract.md`.