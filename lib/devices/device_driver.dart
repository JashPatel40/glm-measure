import 'dart:typed_data';

/// Everything the app needs to know about one family of measuring tools.
///
/// A driver holds what is specific to the device: how to recognise it, which
/// Bluetooth channel it uses, the commands it understands and how its frames
/// decode. The rest of the app (Bluetooth session, storage, screens) talks only
/// to this contract, so a new device is a new folder under `lib/devices/`
/// instead of edits across shared code.
///
/// Rules, checked by `tool/validators/layer_boundaries.dart`:
/// - A driver is pure Dart: no Flutter, no Bluetooth plugin, no file access.
/// - It may only reach outside its own folder to import this file.
/// - Decode only frames seen in a capture, and send only commands taken from a
///   capture. Never invent either (docs/PROTECTED_AREAS.md).
abstract class DeviceDriver {
  const DeviceDriver();

  /// Stable id stored with every reading, for example `bosch-glm`.
  /// Never change it once released: saved records refer to it.
  String get id;

  /// True when an advertised name looks like this device family. A hint only:
  /// connecting still verifies the Bluetooth channel.
  bool matchesName(String? name);

  /// Lowercase UUID of the Bluetooth service that carries commands and frames.
  String get serviceUuid;

  /// Lowercase UUID of the characteristic that is written to and notifies.
  String get dataCharacteristicUuid;

  /// Written once after subscribing, so the tool starts sending readings.
  List<int> get enableReadingsCommand;

  /// One operator-initiated press of the tool's measure key.
  List<int> get measureCommand;

  /// Metres when [frame] is a complete, valid single-distance result,
  /// otherwise null.
  double? decodeDistance(Uint8List frame);

  /// Only report an error for a recognised, complete measurement result.
  String? distanceError(Uint8List frame) => null;
  String get noReadingMessage =>
      'No reading received. Check the target and try again.';
  Duration get captureTimeout => const Duration(seconds: 15);

  /// True when [frame] reports that the laser has just turned on, so a second
  /// press of the measure key takes the reading.
  bool isLaserReady(Uint8List frame);
}
