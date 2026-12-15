# Hardware validation

Record the app version, instrument model, measurement reference, offset and displayed unit. Connect the GLM 100-25 C, capture two known lengths and repeat one length. Compare each capture with the display. Repeat with operator-triggered capture and Permanent Laser enabled, then disconnect and reconnect. Confirm each intended measurement creates one reading, including after process restart. Check a negative clearance, its verification state and the exported report. Keep raw diagnostic captures and identifiers local.

The README describes historical frame observations. A physical baseline sign-off is pending.

### Short-distance retry, 15 December 2026

Automated checks passed for a simulated 79 mm result, a valid 80 mm retry, a five-second missing response and the recorded Bosch success frames. The boundary examples use modified copies of the known single-length frame. No error-specific Bluetooth status code has been verified.

Physical validation remains pending. With the same reference, repeat a failed close-range measurement and then a known valid distance in Inspect, Measure and the offset editor. Record the on-screen message, elapsed time to retry and whether the meter transmitted a length, another status or no result. Check that failure creates no attempt or History entry, the selected position stays fixed and the valid retry saves once. Repeat with Permanent Laser on and off.

The Bluetooth diagnostics button (bug icon) exists only in debug builds. A release APK has no log screen, so to capture a log use a debug build.
