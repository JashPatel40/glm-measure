# Changelog
## [Unreleased]
### Added
- Fixed capture controls, independent device and manual results, marker status icons and previous-position navigation.
- Optional on-device auto-advance after a valid device clearance is saved to the inspection and History.
- Devices screen shows a short notice when Bluetooth is off and hides scanning until it is on.
- Contributor rules, git workflow, release process, protected areas and definition of done in docs/.
- Repository validators (secrets, device addresses, forbidden files, layer boundaries) and git hooks (commit message, protected branches).
- CI on every pull request; an automatic release-mode APK attached to a GitHub pre-release after a merge into main.


### Changed
- Compact inspection, measurement, history, setup and report layouts. Interrupted requests leave late results unassigned in History.
- Release APKs are signed with a dedicated release key, never the debug key (tool/build_release.ps1; automatic build on main).
- The Bluetooth diagnostics button is shown only in debug builds.
- Bosch protocol code moved to lib/devices/bosch_glm behind a DeviceDriver contract (lib/devices/device_driver.dart). No behaviour change.
## 0.1.0 baseline candidate

Android length capture for the Bosch GLM 100-25 C, offset calculations, persistent measurement history, blade and position inspections, manual comparisons, reports and backup/restore.
