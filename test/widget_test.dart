import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:glm_measure/main.dart';
import 'package:glm_measure/diagnostics.dart';
import 'package:glm_measure/measurement_history.dart';
import 'package:universal_ble/universal_ble.dart' show AvailabilityState;

class TestHistory extends MeasurementHistory {
  TestHistory(this.rows);
  List<SavedMeasurement> rows;
  @override
  Future<void> stage(SavedMeasurement entry) async {}
  @override
  Future<List<SavedMeasurement>> load() async => rows;
  @override
  Future<void> save(List<SavedMeasurement> entries) async => rows = entries;
}

void main() {
  testWidgets('date selection deletes only confirmed date readings', (
    tester,
  ) async {
    SavedMeasurement row(int day, int hour) => SavedMeasurement(
      savedAt: DateTime(2026, 12, day, hour),
      rawMeters: .1,
      offsetMillimeters: null,
      unit: 'mm',
      source: 'Measure',
    );
    final older = row(8, 10), newer = row(9, 10), newest = row(9, 11);
    final history = TestHistory([newest, newer, older]);
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticPage(history: history, watchBluetooth: false),
      ),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100.000 mm').first);
    await tester.pumpAndSettle();
    expect(find.text('2 readings · 1 selected'), findsOneWidget);
    await tester.tap(find.text('100.000 mm').first);
    await tester.pumpAndSettle();
    expect(find.text('2 readings · 0 selected'), findsOneWidget);
    await tester.tap(find.text('Select all for this date').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete selected').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Delete 2 selected readings'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(history.rows.length, 3);
    await tester.tap(find.text('Delete selected').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete reading'));
    await tester.pumpAndSettle();
    expect(history.rows, [older]);
  });
  testWidgets('large date history builds only visible rows', (tester) async {
    final history = TestHistory(
      List.generate(
        10000,
        (i) => SavedMeasurement(
          savedAt: DateTime(2026, 12, 9, 0, 0, i),
          rawMeters: .1,
          offsetMillimeters: null,
          unit: 'mm',
          source: 'Measure',
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DiagnosticPage(history: history, watchBluetooth: false),
      ),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('10000 readings · 0 selected'), findsOneWidget);
    expect(find.text('100.000 mm').evaluate().length, lessThan(30));
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('100.000 mm').evaluate().length, lessThan(30));
  });
  testWidgets('Bluetooth off hides scanning and explains briefly', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: DiagnosticPage(watchBluetooth: false)),
    );
    final session =
        (tester.state(find.byType(DiagnosticPage)) as dynamic).session
            as Diagnostics;
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsOneWidget);
    session.setBluetooth(AvailabilityState.poweredOff);
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsNothing);
    expect(find.text('Bluetooth is off'), findsOneWidget);
    session.setBluetooth(AvailabilityState.poweredOn);
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Bluetooth is off'), findsNothing);
  });
  test('scan with Bluetooth off fails with one short message', () async {
    final tool = Diagnostics()..scanning = true;
    tool.setBluetooth(AvailabilityState.poweredOff);
    expect(tool.scanning, isFalse);
    await tool.run(tool.scan);
    expect(tool.status, 'Bluetooth is off');
    expect(
      tool.scan(),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          Diagnostics.bluetoothOffMessage,
        ),
      ),
    );
    tool.dispose();
  });
  test('hex preserves each byte including leading zeros', () {
    expect(hexPacket([0, 1, 15, 16, 255]), '00 01 0f 10 ff');
    expect(hexPacket([]), '');
  });
  testWidgets('initial screen requires operator to start scanning', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: DiagnosticPage(watchBluetooth: false)),
    );
    final navigation = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      navigation.destinations
          .cast<NavigationDestination>()
          .map((d) => d.label)
          .toList(),
      ['Inspect', 'Measure', 'Devices', 'History'],
    );
    expect(navigation.selectedIndex, 0);
    expect(find.text('Connect tool'), findsOneWidget);
    await tester.tap(find.text('Measure'));
    await tester.pumpAndSettle();
    expect(find.text('Measurement'), findsOneWidget);
    expect(find.text('Waiting for a fresh reading'), findsOneWidget);
    await tester.tap(find.text('Devices'));
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Reconnect'), findsNothing);
  });
}
