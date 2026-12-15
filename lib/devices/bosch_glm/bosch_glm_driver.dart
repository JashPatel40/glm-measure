import 'dart:typed_data';

import '../device_driver.dart';
import 'bosch_protocol.dart';

/// Bosch GLM laser distance meters (verified on the GLM 100-25 C).
///
/// A thin mapping onto `bosch_protocol.dart`, which holds the observed
/// commands and frame layout. Permanent Laser handling stays in the protocol:
/// `decodeDistance` accepts a result that keeps the laser-on flag, and
/// `isLaserReady` recognises the laser-on status of the two-step sequence.
class BoschGlmDriver extends DeviceDriver {
  const BoschGlmDriver();

  @override
  String get id => 'bosch-glm';

  static final _name = RegExp(r'\bGLM\s*\d', caseSensitive: false);

  @override
  bool matchesName(String? name) => _name.hasMatch(name ?? '');

  @override
  String get serviceUuid => boschService;

  @override
  String get dataCharacteristicUuid => boschData;

  @override
  List<int> get enableReadingsCommand => enableReadings;

  @override
  List<int> get measureCommand => measureKey;

  @override
  double? decodeDistance(Uint8List frame) => capturedDistance(frame);

  @override
  String? distanceError(Uint8List frame) => boschDistanceError(frame);

  // Bosch specifies up to four seconds. Allow another second for Bluetooth.
  @override
  Duration get captureTimeout => const Duration(seconds: 5);

  @override
  String get noReadingMessage =>
      'No reading received. Check the 80 mm minimum distance and retry in the app.';

  @override
  bool isLaserReady(Uint8List frame) => capturedLaserReady(frame);
}
