# Changelog
## [Unreleased]
### Added
- Fixed capture controls, separate device and manual readouts, marker status icons and previous-position navigation.
- Auto-advance after measurement (off by default, remembered on the phone).
- Readings record the device driver id (`bosch-glm`) in an optional `driver` field. Older readings are unchanged and backups stay at version 1.
- History filters for today, one date or an inclusive date range, with full-width daily selection and a right-aligned red delete action.
- Devices screen shows a short notice when Bluetooth is off and hides scanning until it is on.
- Contributor rules, git workflow, release process, protected areas and definition of done in docs/.
- Repository validators (secrets, device addresses, forbidden files, layer boundaries) and git hooks (commit message, protected branches).
- CI on every pull request; an automatic release-mode APK attached to a GitHub pre-release after a merge into main.


### Changed
- A new laser reading in the same cell clears the current manual reference. Earlier manual readings stay in the attempts and the report.
- Inspection offset has its own line, and the Devices scan bar has spacing, so neither overlaps other controls.
- Inspection positions stay selected until the operator moves. Measure shows only the current session's latest standalone reading. Saved readings remain in History.
- Lighter cards, filled form fields and more space around measurement values.
- Compact inspection, measurement, history, setup and report layouts. Interrupted requests leave late results unassigned in History.
- Release APKs are signed with a dedicated release key, never the debug key (tool/build_release.ps1; automatic build on main).
- The Bluetooth diagnostics button is shown only in debug builds.
- Bosch protocol code moved to lib/devices/bosch_glm behind a DeviceDriver contract (lib/devices/device_driver.dart). No behaviour change.
## 0.1.0 baseline candidate

Android length capture for the Bosch GLM 100-25 C, offset calculations, persistent measurement history, blade and position inspections, manual comparisons, reports and backup/restore.
