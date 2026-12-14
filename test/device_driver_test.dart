import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/devices/bosch_glm/bosch_glm_driver.dart';
import 'package:glm_measure/devices/bosch_glm/bosch_protocol.dart';
import 'package:glm_measure/devices/device_driver.dart';
import 'package:glm_measure/diagnostics.dart';
import 'package:universal_ble/universal_ble.dart';

Uint8List bytes(String hex) => Uint8List.fromList(
  hex.split(' ').map((s) => int.parse(s, radix: 16)).toList(),
);

/// A made-up second device, used only by this test. It shows that Diagnostics
/// asks the driver and never reads Bosch constants. Its frames are invented
/// here for the test and are not a real instrument protocol.
class FakeDriver extends DeviceDriver {
  const FakeDriver();

  @override
  String get id => 'fake';

  @override
  bool matchesName(String? name) => (name ?? '').startsWith('FAKE');

  @override
  String get serviceUuid => 'ffffffff-0000-4000-8000-000000000001';

  @override
  String get dataCharacteristicUuid => 'ffffffff-0000-4000-8000-000000000002';

  @override
  List<int> get enableReadingsCommand => const [1];

  @override
  List<int> get measureCommand => const [2];

  // Frame [0x10, n] is n centimetres. Frame [0x20] is "laser ready".
  @override
  double? decodeDistance(Uint8List frame) =>
      frame.length == 2 && frame[0] == 0x10 ? frame[1] / 100 : null;

  @override
  bool isLaserReady(Uint8List frame) => frame.length == 1 && frame[0] == 0x20;
}

BleDevice dev(String id, String? name, [List<String> services = const []]) =>
    BleDevice(deviceId: id, name: name, services: services);

void main() {
  group('Bosch driver maps onto the observed protocol', () {
    const driver = BoschGlmDriver();

    test('identifiers and commands are the captured ones', () {
      expect(driver.id, 'bosch-glm');
      expect(driver.serviceUuid, boschService);
      expect(driver.dataCharacteristicUuid, boschData);
      expect(driver.enableReadingsCommand, enableReadings);
      expect(driver.measureCommand, measureKey);
    });

    test('name hints match GLM models only', () {
      expect(driver.matchesName('GLM 100-25 C x6170'), isTrue);
      expect(driver.matchesName('Bosch GLM 100-25 C'), isTrue);
      expect(driver.matchesName('glm50'), isTrue);
      expect(driver.matchesName('GLM'), isFalse);
      expect(driver.matchesName('Headphones'), isFalse);
      expect(driver.matchesName(null), isFalse);
    });

    test('frames decode exactly as the protocol functions do', () {
      const reading =
          'c0 55 10 04 08 f0 01 40 82 c2 3f 00 00 00 00 00 00 00 00 10';
      const ready =
          'c0 55 10 00 09 ef 01 00 00 00 00 00 00 00 00 00 00 00 00 88';
      expect(driver.decodeDistance(bytes(reading)), closeTo(1.5196, 1e-6));
      expect(
        driver.decodeDistance(bytes(reading)),
        capturedDistance(bytes(reading)),
      );
      expect(driver.decodeDistance(bytes(ready)), isNull);
      expect(driver.isLaserReady(bytes(ready)), isTrue);
      expect(driver.isLaserReady(bytes(reading)), isFalse);
      expect(driver.decodeDistance(bytes('c0 11 00 3a')), isNull);
    });
  });

  group('Diagnostics works through a driver', () {
    test('defaults to the Bosch driver', () {
      final t = Diagnostics();
      expect(t.driver, isA<BoschGlmDriver>());
      t.dispose();
    });

    test('recognises tools only through its own driver', () {
      final bosch = Diagnostics();
      final fake = Diagnostics(driver: const FakeDriver());
      final fakeTool = dev('f1', 'FAKE-1');
      final boschTool = dev('b1', 'GLM 100-25 C', [boschService]);

      bosch.considerTool(fakeTool);
      bosch.considerTool(boschTool);
      fake.considerTool(fakeTool);
      fake.considerTool(boschTool);

      expect(bosch.devices.keys, ['b1']);
      expect(fake.devices.keys, ['f1']);
      bosch.dispose();
      fake.dispose();
    });

    test('decodes frames through the driver and ignores other formats', () {
      final t = Diagnostics(driver: const FakeDriver())
        ..device = dev('f1', 'FAKE-1')
        ..connected = true;

      t.receiveBoschFrame('f1', Uint8List.fromList([0x10, 150]));
      expect(t.lastMeters, 1.5);
      expect(t.readingRevision, 1);

      t.receiveBoschFrame('f1', Uint8List.fromList([0x20]));
      expect(t.laserReadyRevision, 1);

      // A Bosch frame means nothing to this driver.
      t.receiveBoschFrame(
        'f1',
        bytes('c0 55 10 04 08 f0 01 40 82 c2 3f 00 00 00 00 00 00 00 00 10'),
      );
      expect(t.readingRevision, 1);

      t.connected = false;
      t.dispose();
    });
  });
}
