# GLM Measure for Android

Contributing: read [CONTRIBUTING.md](CONTRIBUTING.md) first. The documentation index is [docs/README.md](docs/README.md).

## Inspection workflow

### Data protection

History groups readings by local date. Choose **Filter by date** for today, a single day or an inclusive range. Tap the date filter to change it or the **×** beside it to clear it. Changing the filter clears the selection. Tap a reading to select it, or tap anywhere on **Select all for this date**. The red **Delete selected** action asks for confirmation and only affects that date. Assigned inspection copies stay intact.

New readings are staged in a flushed local journal before committing a JSON snapshot. On startup, staged records are recovered by ID without inserting duplicates. A negative calculated clearance is retained but requires verification and does not complete an inspection cell.

Use the app bar's **Backup and restore** menu with the Bosch disconnected and saves finished. Export to a file using Android's document picker. Restore merges history, inspection attempts and templates without replacing existing records. Keep a separate copy outside the phone. Restore can be retried if interrupted; it is not a transaction across all three files.

### Production signing

Release APKs are signed with a dedicated release key and never with the debug key. Build one with `powershell -ExecutionPolicy Bypass -File tool/build_release.ps1`, which reads the key settings (`SENDME_KEYSTORE`, `SENDME_STORE_PASSWORD`, `SENDME_KEY_ALIAS`, `SENDME_KEY_PASSWORD`) from a private file outside the repository. A plain `flutter build apk --release` is left unsigned on purpose. Keep the release key backed up offline and never commit it or its passwords. The signing identity must not change again; see [docs/RELEASE_PROCESS.md](docs/RELEASE_PROCESS.md), including the one-time move from the old debug key (export a backup first).

Use **Devices** to connect the instrument. **Measure** starts empty on launch and shows only the latest standalone result captured there during this app session. Offset mode subtracts the configured millimetres from each new raw distance. The previous result keeps its capture-time offset. **History** automatically stores received readings on the phone across all tabs. An empty or invalid offset leaves the captured raw distance available without a derived clearance.

In **Inspect**, tap **Start inspection** and choose a built-in template, create your own template, or copy a previous inspection's setup. Enter the inspection name. Project and machine are optional and editable from the inspection settings menu. Copying a setup carries over blade and position counts, labels, angles, offset, project and machine. New inspections start with empty reading histories. **Save setup as template** stores a named copy on this phone.

Tap a diagram marker to select it. Hold it, tap it again, or use **Edit position** to enter a name or angle. The diagram shows angles in degrees when entered and keeps the markers in position order. Larger configurations use a grid. Labels apply across blades and appear on the report.

Select the blade and position. Use the physical Bosch button or the fixed **Capture new reading** control. Each fresh distance saves automatically. Retakes append attempts. The two readouts show the latest device result and the current manual reference. Tap **Enter manual reading** to add a reference. A new laser reading in the same cell clears the manual box, so enter a new reference to compare again. Earlier manual readings stay in the attempt list and the report. The difference uses device clearance minus manual clearance.

**Auto-advance after measurement** is off by default and is remembered on this phone. When on, a valid saved device clearance moves to the next incomplete position. Manual entry, raw-only distances, negative readings awaiting review and failed saves never advance. A check marks a valid clearance, a pencil marks a manual entry, a ruler marks raw distance and a warning marks a negative value awaiting review.

The selected blade and position stay in place after each reading. Use **Next cell**, the previous button or the diagram when ready to move. Changing positions never fires the laser.

The [GLM 100-25 C specifications](https://www.bosch-professional.com/in/en/products/glm-100-25-c-0601072YK0) give a minimum distance of 80 mm and a maximum measurement time of four seconds. A valid single-length packet below the minimum ends the request immediately. The limit applies to the raw distance before any offset. If the tool sends no usable result, the app unlocks capture after five seconds and asks you to check the distance. A missing response alone does not establish the cause.

After a cancelled or timed-out request, late readings go to History as unassigned. Start a fresh app capture or reconnect to resume position assignment. For a failed inspection write use **Retry save**. For a pending History copy open **History** and tap **Retry**.

The app stores inspections in a separate versioned JSON file in its documents directory and replaces it after each successful save. Each assigned reading includes its original capture time, unit, raw distance and applied offset. Keep the app installed to retain local records.

### Editing and reporting

Use the reading menu in History or an inspection cell to edit or delete an entry. An assigned reading is a snapshot. Edits to History leave existing inspections independent. Laser corrections retain the original instrument capture.

**Inspection offset** applies to future captures. Leave it blank to save raw distance or enter zero for direct clearance. Saved attempts retain their original offset.

Open **View report** on an inspection card. A report reaches Complete when every blade and position has a manual clearance or an offset-adjusted laser clearance. Raw-only cells are marked separately. Each cell expands to show attempts. **Print / Save as PDF** opens Android print preview with a summary, blade tables and a reading history appendix. **Copy full report** copies a text version.

## Run on the connected phone

On this machine Flutter 3.50.1, Dart 3.14.0, Android platform 37.0, build-tools 36.0.0 and Android Studio's JBR 25 are installed. Flutter Doctor reported accepted Android licenses. The user confirmed Android 16/API 36 in Flutter and a real reading in Bosch MeasureOn. Package and Gradle downloads require internet access during the first build.

From Windows Command Prompt:

```bat
cd /d "<project-directory>"
set "ANDROID_HOME=<android-sdk-directory>"
set "JAVA_HOME=<android-studio-jbr-directory>"
flutter pub get
flutter analyze
flutter test
flutter run -d <device-id>
```

Use the device ID shown by `flutter devices`. For a standalone debug APK use `flutter build apk --debug`. The default output is build/app/outputs/flutter-apk/app-debug.apk. For a signed release APK use `tool/build_release.ps1` (see Production signing). The code is organised as a shared app plus one folder per device family under `lib/devices/`; see [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Each saved reading records the id of the device driver that took it (`bosch-glm`); older readings have none.

## First bench test

1. Disconnect in MeasureOn. Keep the GLM powered on with Bluetooth enabled. Use a wall outside the vessel.
2. Open **Devices**, grant Nearby devices access and tap **Scan**. This build displays matching GLM 100-25 C names and Bosch-service candidates, retains names across advertisements and checks the model before enabling commands. A previously verified tool also has a reconnect shortcut.
3. Check for a Connected message, discovered services and Listening entries. Take one length measurement on the instrument. Copy the log and record the exact displayed number and unit.
4. Repeat at two different distances. Check which characteristic updates with each reading. Repeat one distance to distinguish independent readings from repeated transport frames. If silent, retain the discovery and subscription results.
5. Disconnect and reconnect, then repeat one reading. Remote triggering needs a verified operator-initiated command and a separate physical test.

## Hardware evidence

The supplied GLM 100-25 C capture shows the app subscribing to the Bosch indication characteristic, enabling readings and sending operator-initiated measure-key commands. The decoder reported 1.9094 m and 1.66495 m. The replay fixture checks a separate distance frame, heartbeat rejection and corruption rejection. Confirm the decoded values against the instrument display, then independently check the configured reference and mounting geometry.

## Remaining implementation sequence

1. Verify fresh installation, reconnect, persistence across process restart, and display agreement on the phone.
2. Add project and machine records, revision-aware session lifecycle, reference and offset provenance, and guided capture with a fixed target cell.
3. Add session comparison, configurable tolerance analysis, notes and photographs.
4. Verify Android PDF output on hardware, add Excel and CSV export, then test backup, restore and schema migration with real offline records.

## Reference material from initial protocol discovery

| Implementation | Evidence and decision |
|---|---|
| [Universal BLE](https://pub.dev/packages/universal_ble/versions/3.4.2) | Published Dart/Android plugin, BSD-3-Clause. Selected for scan, runtime permissions, GATT enumeration and subscriptions. Pin fixes the API used for the first test. Keep its license notices when redistributing. Compatibility still requires a local build. |
| [flutter_reactive_ble](https://pub.dev/packages/flutter_reactive_ble) | Published Signify Flutter plugin, BSD-3-Clause. Supports Android GATT and notifications. Alternative transport. |
| [matom-642/Bosch-GLM-BLE](https://github.com/matom-642/Bosch-GLM-BLE) | Python, BSD-3-Clause, 21 commits at review. GLM 50-27 CG tested on Windows. Trigger and button reception are comparison references for another model. |
| [piannucci/pymtprotocol](https://github.com/piannucci/pymtprotocol) | Legacy Python/macOS project, three commits. GLM 100 C remote control. No license identified in the listed files. Reference only. |
| [B4X MT Protocol library](https://www.b4x.com/android/forum/threads/bosch-glm100c-mt-protocol-to-read-devicemeasurent-from-bosch-rangefinder-using-bluetooth.160495/) | Android/B4A model table names GLM 100-25 C. A model label alone does not verify this unit's packet format. License and current maintenance unconfirmed. Reference only. |
| [ruok5/Bosch-GLM](https://github.com/ruok5/Bosch-GLM) | Python BLE reader tested with GLM165-27C6. Author describes deriving parts from MeasureOn. No code incorporated. Exact-model compatibility and reuse rights for extracted material unverified. |

Android runtime permission details come from [Android Developers](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions).
