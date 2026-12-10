# Bosch length protocol

The GLM service is `02a6c0d0-0451-4000-b000-fb3210111989`. Its data characteristic uses `02a6c0d1` with the same suffix. The application subscribes for status frames. The implemented enable-readings and operator measurement commands are defined in `lib/bosch_protocol.dart`.

The decoder validates the 20-byte status frame and checksum, checks the result and reference flags, and reads a little-endian 32-bit floating-point length at byte 7. A result may retain the laser-on flag in Permanent Laser mode. Replay the sanitized fixture with `dart run tool/check_bosch_fixture.dart`.
