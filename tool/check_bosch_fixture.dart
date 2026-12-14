import 'dart:typed_data';
import '../lib/devices/bosch_glm/bosch_protocol.dart';

void main() {
  final frame = Uint8List.fromList([
    0xc0, 0x55, 0x10, 6, 8, 0xdc, 1, 0x72, 0xf9, 0x47,
    0x3f, 0, 0, 0, 0, 0, 0, 0, 0, 0x32,
  ]);
  final meters = capturedDistance(frame);
  if (meters == null || (meters - 0.78115).abs() > 0.000001) {
    throw StateError('Captured distance fixture failed: $meters');
  }
  frame[7] ^= 1;
  if (capturedDistance(frame) != null ||
      capturedDistance(Uint8List.fromList([0xc0, 0x11, 0, 0x3a])) != null) {
    throw StateError('Invalid frame accepted');
  }
  print('Capture decoded to $meters m. Corrupted frame and heartbeat rejected.');
}
