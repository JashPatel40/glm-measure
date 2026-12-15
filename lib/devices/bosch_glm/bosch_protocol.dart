import 'dart:typed_data';

const boschService = '02a6c0d0-0451-4000-b000-fb3210111989';
const boschData = '02a6c0d1-0451-4000-b000-fb3210111989';
const enableReadings = [0xc0, 0x55, 2, 1, 0, 0x1a];
const measureKey = [0xc0, 0x56, 1, 0, 0x1e];

bool validBoschStatus(Uint8List frame) {
  if (frame.length != 20 ||
      frame[0] != 0xc0 ||
      frame[1] != 0x55 ||
      frame[2] != 16)
    return false;
  var checksum = 0x79;
  for (final byte in frame.take(19)) {
    checksum ^= byte;
    for (var bit = 0; bit < 8; bit++) {
      checksum = ((checksum << 1) ^ (checksum & 128 == 0 ? 0 : 0xa6)) & 255;
    }
  }
  return checksum == frame.last;
}

double? _singleLength(Uint8List frame) {
  // Match the single-length result independently of its reference bits.
  // In permanent laser mode the result retains the laser-on flag (09).
  if (!validBoschStatus(frame) ||
      (frame[3] >> 2) != 1 ||
      (frame[4] & 0xfe) != 8)
    return null;
  return ByteData.sublistView(frame).getFloat32(7, Endian.little);
}

// 0.080 m is encoded slightly below 0.08 in IEEE binary32.
const _minimumMeters = 0.079999998;

double? capturedDistance(Uint8List frame) {
  final meters = _singleLength(frame);
  return meters != null &&
          meters.isFinite &&
          meters >= _minimumMeters &&
          meters <= 100
      ? meters
      : null;
}

String? boschDistanceError(Uint8List frame) {
  final meters = _singleLength(frame);
  if (meters == null) return null;
  if (!meters.isFinite || meters <= 0) {
    return 'Invalid reading. Check the 80 mm minimum distance and try again.';
  }
  if (meters < _minimumMeters) {
    return 'Target too close. Increase the distance to at least 80 mm and retry.';
  }
  if (meters > 100) return 'Target beyond 100 m. Move closer and try again.';
  return null;
}

bool capturedLaserReady(Uint8List frame) =>
    validBoschStatus(frame) && (frame[3] >> 2) == 0 && frame[4] == 9;
