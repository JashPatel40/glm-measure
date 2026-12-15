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
      MaterialApp(home: DiagnosticPage(history: history)),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('100.000 mm').first);
    await tester.pumpAndSettle();
    expect(find.text('2 readings · 1 selected'), findsOneWidget);
    await tester.tap(find.text('100.000 mm').first);
    await tester.pumpAndSettle();
    expect(find.text('2 readings'), findsOneWidget);
    final tile = find.byType(CheckboxListTile).first;
    final edge = tester.getTopRight(tile) + const Offset(-10, 20);
    await tester.tapAt(edge);
    await tester.pumpAndSettle();
    expect(find.text('2 readings · 2 selected'), findsOneWidget);
    expect(
      tester.getTopRight(find.text('Delete selected')).dx,
      greaterThan(edge.dx - 50),
    );
    final delete = find.text('Delete selected');
    expect(
      tester
          .widget<RichText>(
            find.descendant(of: delete, matching: find.byType(RichText)),
          )
          .text
          .style
          ?.color,
      Theme.of(tester.element(delete)).colorScheme.error,
    );
    await tester.tapAt(edge);
    await tester.pumpAndSettle();
    expect(find.text('Delete selected'), findsNothing);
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
    await tester.tap(find.text('Delete readings'));
    await tester.pumpAndSettle();
    expect(history.rows, [older]);
  });
  testWidgets(
    'date filters include both endpoints and reset hidden selections',
    (tester) async {
      final day = DateUtils.dateOnly(DateTime.now());
      final data = TestHistory([
        for (final i in [0, 1, 2])
          SavedMeasurement(
            savedAt: DateTime(day.year, day.month, day.day - i, 23, 59).toUtc(),
            rawMeters: (i + 1) / 10,
            offsetMillimeters: null,
            unit: 'mm',
            source: 'Measure',
          ),
      ]);
      await tester.pumpWidget(MaterialApp(home: DiagnosticPage(history: data)));
      Future<void> press(String text) async {
        await tester.tap(find.text(text).first);
        await tester.pumpAndSettle();
      }

      await press('History');
      await press('Select all for this date');
      await tester.tap(find.byTooltip('Filter by date'));
      await tester.pumpAndSettle();
      await press('Today');
      expect(find.text('Delete selected'), findsNothing);
      expect(find.text('100.000 mm'), findsOneWidget);
      expect(find.text('1 reading'), findsOneWidget);
      await tester.tap(find.byTooltip('Filter by date'));
      await tester.pumpAndSettle();
      await press('Date range');
      final picker = tester.widget<DateRangePickerDialog>(
        find.byType(DateRangePickerDialog),
      );
      expect(picker.initialDateRange!.start, day);
      Navigator.pop(
        tester.element(find.byType(DateRangePickerDialog)),
        DateTimeRange(
          start: DateTime(day.year, day.month, day.day - 2),
          end: DateTime(day.year, day.month, day.day - 1),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('1 reading'), findsNWidgets(2));
      expect(find.text('100.000 mm'), findsNothing);
      expect(find.text('200.000 mm'), findsOneWidget);
      await tester.tap(find.byTooltip('Filter by date'));
      await tester.pumpAndSettle();
      await press('Single date');
      Navigator.pop(
        tester.element(find.byType(DatePickerDialog)),
        DateTime(day.year - 1, 1, 1),
      );
      await tester.pumpAndSettle();
      expect(find.text('No readings for these dates'), findsOneWidget);
      await tester.tap(find.byTooltip('Clear date filter'));
      await tester.pumpAndSettle();
      expect(find.text('1 reading'), findsNWidgets(3));
      expect(data.rows, hasLength(3));
    },
  );

  testWidgets('selecting a calendar day scopes deletion to that date', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final history = TestHistory([
      for (final day in [19, 18])
        SavedMeasurement(
          savedAt: DateTime(2024, 10, day, 12),
          rawMeters: day / 1000,
          offsetMillimeters: null,
          unit: 'mm',
          source: 'Measure',
        ),
    ]);
    await tester.pumpWidget(
      MaterialApp(home: DiagnosticPage(history: history)),
    );
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('History'));
    await tap(find.byTooltip('Filter by date'));
    await tap(find.text('Single date'));
    await tap(find.text('18'));
    await tap(find.text('Apply'));
    expect(find.text('18.000 mm'), findsOneWidget);
    expect(find.text('19.000 mm'), findsNothing);
    await tap(find.text('Select all for this date'));
    await tap(find.text('Delete selected'));
    await tap(find.text('Delete reading'));
    expect(history.rows.single.savedAt.day, 19);
    expect(find.text('No readings for these dates'), findsOneWidget);
    await tap(find.byTooltip('Clear date filter'));
    expect(find.text('19.000 mm'), findsOneWidget);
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
      MaterialApp(home: DiagnosticPage(history: history)),
    );
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect(find.text('10000 readings'), findsOneWidget);
    expect(find.text('100.000 mm').evaluate().length, lessThan(30));
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('100.000 mm').evaluate().length, lessThan(30));
  });
  testWidgets('Bluetooth off hides scanning and explains briefly', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: DiagnosticPage()));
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
    await tester.pumpWidget(const MaterialApp(home: DiagnosticPage()));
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
