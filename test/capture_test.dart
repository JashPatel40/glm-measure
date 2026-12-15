import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/diagnostics.dart';
import 'package:glm_measure/devices/bosch_glm/bosch_protocol.dart';
import 'inspection_test.dart' show TestTool;

Uint8List packet(String hex) => Uint8List.fromList(
  hex.split(' ').map((s) => int.parse(s, radix: 16)).toList(),
);
const ready = 'c0 55 10 00 09 ef 01 00 00 00 00 00 00 00 00 00 00 00 00 88';
const readings = [
  'c0 55 10 04 08 f0 01 40 82 c2 3f 00 00 00 00 00 00 00 00 10',
  'c0 55 10 04 08 f1 01 72 8a c2 3f 00 00 00 00 00 00 00 00 04',
  'c0 55 10 04 08 f2 01 b8 8d c2 3f 00 00 00 00 00 00 00 00 34',
  'c0 55 10 04 08 f3 01 19 73 c3 3f 00 00 00 00 00 00 00 00 50',
];

// Boundary test only. Substitute a length in an observed result layout.
Uint8List resultWithLength(double meters) {
  final bytes = packet(readings.first);
  ByteData.sublistView(bytes).setFloat32(7, meters, Endian.little);
  for (var crc = 0; crc <= 255; crc++) {
    bytes.last = crc;
    if (validBoschStatus(bytes)) return bytes;
  }
  throw StateError('Invalid test frame');
}

class ReplayTool extends TestTool {
  int writes = 0;
  bool respond = true;
  bool laserOff = true;
  @override
  Future<void> writeMeasureKey() async {
    writes++;
    if (!respond) return;
    receiveBoschFrame(
      'glm',
      packet(laserOff && writes == 1 ? ready : readings.first),
    );
  }
}

void main() {
  test(
    'short distance ends request immediately without overwriting the last result',
    () async {
      final tool = ReplayTool()..respond = false;
      tool.emitDistance(.5);
      final request = tool.requestMeasurement();
      final short = resultWithLength(.079);
      tool.receiveBoschFrame('glm', packet('c0 11 00 3a'));
      tool.receiveBoschFrame('glm', Uint8List.fromList(short)..[7] ^= 1);
      expect(tool.captureIssue, isNull);
      expect(tool.requestPending, isTrue);
      tool.receiveBoschFrame('glm', short);
      await expectLater(request, throwsA(isA<MeasurementRejected>()));
      expect(tool.captureIssue, contains('80 mm'));
      expect(tool.lastMeters, .5);
      expect(tool.readingRevision, 1);
      expect(tool.busy, isFalse);
      expect(tool.assignmentPaused, isFalse);
      final retry = tool.requestMeasurement();
      tool.receiveBoschFrame('glm', resultWithLength(.080));
      expect((await retry).meters, closeTo(.080, 1e-7));
      expect(tool.captureIssue, isNull);
      tool.dispose();
    },
  );

  test(
    'permanent laser physical and remote results are both fresh; laser-off status cannot replay them',
    () {
      final tool = ReplayTool();
      for (final hex in [
        'c0 55 10 04 09 0e 04 1f 63 ba 3f 00 00 00 00 00 00 00 00 a2',
        'c0 55 10 04 09 0f 04 1f 63 ba 3f 00 00 00 00 00 00 00 00 ce',
      ]) {
        tool.receiveBoschFrame('glm', packet(hex));
        expect(tool.lastMeters, closeTo(1.456, 0.0005));
      }
      tool.receiveBoschFrame(
        'glm',
        packet('c0 55 10 00 08 0f 04 1f 63 ba 3f 00 00 00 00 00 00 00 00 92'),
      );
      expect(tool.readingRevision, 2);
      tool.dispose();
    },
  );
  test(
    'exact December log distances decode; status and corrupt frames do not',
    () {
      final expected = [1.5196, 1.51985, 1.51995, 1.52695];
      for (var i = 0; i < readings.length; i++) {
        expect(
          capturedDistance(packet(readings[i])),
          closeTo(expected[i], 0.000001),
        );
      }
      expect(capturedLaserReady(packet(ready)), isTrue);
      expect(capturedDistance(packet(ready)), isNull);
      final corrupt = packet(readings.first)..[7] = 0;
      expect(capturedDistance(corrupt), isNull);
      expect(capturedDistance(packet('c0 11 00 3a')), isNull);
    },
  );
  test(
    'one request sends second key after ready and returns fresh distance',
    () async {
      final t = ReplayTool()..emitDistance(9);
      final r = await t.requestMeasurement();
      expect(r.meters, closeTo(1.5196, 0.000001));
      expect(t.writes, 2);
      expect(t.busy, isFalse);
      t.dispose();
    },
  );
  test('already active laser needs only one command', () async {
    final t = ReplayTool()..laserOff = false;
    await t.requestMeasurement();
    expect(t.writes, 1);
    t.dispose();
  });
  test('missing response times out and releases capture', () async {
    final t = ReplayTool()..respond = false;
    await expectLater(
      t.requestMeasurement(timeout: Duration(milliseconds: 10)),
      throwsA(isA<TimeoutException>()),
    );
    expect(t.busy, isFalse);
    t.dispose();
  });
  test(
    'disconnect aborts pending capture without accepting stale readings',
    () async {
      final t = ReplayTool()..respond = false;
      final result = t.requestMeasurement();
      final assertion = expectLater(result, throwsStateError);
      t.connected = false;
      t.update();
      await assertion;
      expect(t.busy, isFalse);
      t.dispose();
    },
  );
}
