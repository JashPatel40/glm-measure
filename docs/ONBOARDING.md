# Onboarding

From a fresh Windows machine to a verified change.

## 1. Tools
- Git for Windows
- Flutter 3.50.1 (stable) with Dart 3.14; `flutter doctor` must show the Android toolchain as ready
- Android Studio with SDK platform 36 and its bundled JDK 17 or newer
- A USB cable and an Android phone with Developer options and USB debugging on
- Optional but needed for Bluetooth work: a Bosch GLM 100-25 C

## 2. Get the code
```text
git clone https://github.com/JashPatel40/glm-measure.git
cd glm-measure
git checkout develop
flutter pub get
```

## 3. Install the guard rails (once per clone)
```text
powershell -ExecutionPolicy Bypass -File tool/install_hooks.ps1
```
On macOS or Linux: `git config core.hooksPath .githooks`.

This turns on three hooks: validators before each commit, a commit-message check, and analyze plus tests before each push.

## 4. Check your setup works
```text
dart run tool/validate_all.dart --self-test
dart run tool/validate_all.dart
flutter analyze --no-fatal-infos
flutter test
flutter build apk --debug
```
If these pass on an unmodified `develop`, you are ready. If not, fix your environment before changing code.

## 5. Run on a phone
```text
flutter devices
flutter run -d <device-id>
```
Disconnect the tool from the Bosch MeasureOn app first; only one app can hold the connection.

## 6. Your first change
1. `git checkout -b fix/short-name`
2. Make the smallest change that works.
3. Run the checks above.
4. Commit with a Conventional Commit message.
5. Push the branch and open a pull request into `develop`; fill in the template.

## What stays on your machine
Keys, passwords, Bluetooth device addresses, raw captures, bug reports, APKs, assistant instruction files, prompts and session logs. The validators block most of these; do not rely on them alone.

## Where things are
| Need | Read |
|---|---|
| How the code is organised | [ARCHITECTURE.md](ARCHITECTURE.md) |
| What the tool sends and receives | [BOSCH_PROTOCOL.md](BOSCH_PROTOCOL.md) |
| How data is stored | [DATABASE.md](DATABASE.md) |
| How to test with hardware | [HARDWARE_TESTING.md](HARDWARE_TESTING.md) |
| Known problems | [KNOWN_ISSUES.md](KNOWN_ISSUES.md) |
| Why decisions were made | [DECISIONS.md](DECISIONS.md) and [adr/](adr/0000-template.md) |
