import 'package:universal_ble/universal_ble.dart' show UniversalBle, BleDevice;
import 'reading_editor.dart';
import 'inspection_page.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'diagnostics.dart';
import 'measurement_history.dart';
import 'inspection_units.dart';
import 'json_storage.dart';
import 'history_view.dart';
import 'backup.dart';

void main() => runApp(
  MaterialApp(
    title: 'SendMe Measure',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorSchemeSeed: const Color(0xff007f78),
    ),
    darkTheme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorSchemeSeed: const Color(0xff007f78),
    ),
    home: const DiagnosticPage(watchBluetooth: true),
  ),
);

class DiagnosticPage extends StatefulWidget {
  const DiagnosticPage({super.key, this.history, this.watchBluetooth = false});
  final MeasurementHistory? history;
  // Off in tests: the plugin's state call leaves a pending timer.
  final bool watchBluetooth;
  @override
  State<DiagnosticPage> createState() => _DiagnosticPageState();
}

class _DiagnosticPageState extends State<DiagnosticPage> {
  final session = Diagnostics();
  final inspectionKey = GlobalKey<InspectionPageState>();
  bool backingUp = false;
  late final history = widget.history ?? MeasurementHistory();
  List<SavedMeasurement> measurements = [];
  bool loadingHistory = true;
  bool savingHistory = false;
  bool historyError = false;
  final pending = <SavedMeasurement>[];
  final historyOverrides = <int, SavedMeasurement>{};
  final selectedHistory = <SavedMeasurement>{};
  int observedRevision = 0;
  bool writeError = false;
  final offset = TextEditingController();
  bool offsetMode = false;
  int page = 3;
  String unit = 'mm';
  String value(double? meters) =>
      meters == null ? '—' : formatReading(meters, unit);

  String formatReading(double meters, String displayUnit) =>
      distanceNumber(meters * 1000, displayUnit);
  @override
  void dispose() {
    session.removeListener(onReading);
    session.dispose();
    offset.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    session.addListener(onReading);
    session.restoreTool();
    if (widget.watchBluetooth) session.watchBluetooth();
    loadHistory();
  }

  Future<void> loadHistory() async {
    setState(() {
      loadingHistory = true;
      historyError = false;
    });
    try {
      final entries = await history.load();
      if (mounted) setState(() => measurements = entries);
    } catch (_) {
      if (mounted) setState(() => historyError = true);
    } finally {
      if (mounted) {
        setState(() => loadingHistory = false);
        persistReadings();
      }
    }
  }

  void onReading() {
    final raw = session.lastMeters;
    if (raw == null || observedRevision == session.readingRevision) return;
    observedRevision = session.readingRevision;
    final mm = double.tryParse(offset.text.trim());
    final revision = observedRevision;
    final fallback = SavedMeasurement(
      id: newRecordId(),
      savedAt: session.receivedAt ?? DateTime.now(),
      rawMeters: raw,
      deviceId: session.lastDeviceId,
      deviceName: session.device?.name,
      driver: session.driver.id,
      offsetMillimeters:
          page == 0 && offsetMode && mm != null && mm.isFinite && mm >= 0
          ? mm
          : null,
      unit: page == 0 ? unit : 'mm',
      source: switch (page) {
        0 => 'Measure',
        3 => 'Inspect · Unassigned',
        1 => 'Devices',
        _ => 'History',
      },
    );
    // The inspection listener supplies the exact capture context in the same notification.
    Future.microtask(() async {
      if (!mounted) return;
      final reading = historyOverrides.remove(revision) ?? fallback;
      try {
        await history.stage(reading);
      } catch (_) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Could not stage reading. Retrying history save.'),
            ),
          );
      }
      if (!mounted) return;
      pending.add(reading);
      persistReadings();
    });
  }

  Future<void> persistReadings() async {
    if (loadingHistory ||
        historyError ||
        savingHistory ||
        writeError ||
        pending.isEmpty)
      return;
    setState(() => savingHistory = true);
    try {
      while (mounted && pending.isNotEmpty) {
        final batch = pending.toList();
        final updated = await history.saveBatch(measurements, batch);
        pending.removeRange(0, batch.length);
        if (mounted) setState(() => measurements = updated);
      }
    } catch (_) {
      if (mounted) setState(() => writeError = true);
    } finally {
      if (mounted) setState(() => savingHistory = false);
    }
  }

  Future<void> changeHistory(SavedMeasurement reading, String action) async {
    SavedMeasurement? replacement;
    if (action == 'edit') {
      replacement = await editLaser(context, reading);
      if (replacement == null) return;
    } else if (!await confirmReadingDeletion(
      context,
      'Remove this reading from History? Inspections keep their assigned copies.',
    )) {
      return;
    }
    if (!mounted) return;
    while (savingHistory) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (!mounted) return;
    }
    final index = measurements.indexOf(reading);
    if (index < 0) return;
    final updated = [...measurements];
    if (replacement == null) {
      updated.removeAt(index);
    } else {
      updated[index] = replacement;
    }
    await saveHistoryUpdate(updated);
  }

  Future<void> saveHistoryUpdate(List<SavedMeasurement> updated) async {
    setState(() => savingHistory = true);
    try {
      await history.save(updated);
      if (mounted)
        setState(() {
          measurements = updated;
          selectedHistory.retainAll(updated);
        });
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not update history. Try again.')),
        );
    } finally {
      if (mounted) {
        setState(() => savingHistory = false);
        persistReadings();
      }
    }
  }

  Future<void> deleteDateSelection(
    DateTime date,
    List<SavedMeasurement> rows,
  ) async {
    final chosen = rows.where(selectedHistory.contains).toSet();
    if (chosen.isEmpty || savingHistory) return;
    final label = MaterialLocalizations.of(context).formatFullDate(date);
    if (!await confirmReadingDeletion(
      context,
      'Delete ${chosen.length} selected readings from $label? Other dates and inspection reports are unchanged.',
    ))
      return;
    if (!mounted) return;
    while (savingHistory) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      if (!mounted) return;
    }
    await saveHistoryUpdate(
      measurements.where((r) => !chosen.contains(r)).toList(),
    );
  }

  Widget historyPage(BuildContext context) => HistoryView(
    measurements: measurements,
    selectedHistory: selectedHistory,
    loadingHistory: loadingHistory,
    savingHistory: savingHistory,
    historyError: historyError,
    writeError: writeError,
    pendingCount: pending.length,
    onRetrySave: () {
      setState(() => writeError = false);
      persistReadings();
    },
    onRetryLoad: loadHistory,
    onDeleteDate: deleteDateSelection,
    onChange: changeHistory,
  );

  Future<void> backup(bool restore) async {
    final inspection = inspectionKey.currentState;
    if (backingUp ||
        session.connected ||
        session.busy ||
        loadingHistory ||
        historyError ||
        savingHistory ||
        pending.isNotEmpty ||
        inspection?.backupReady != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Disconnect the tool and finish saving before backup or restore.',
          ),
        ),
      );
      return;
    }
    setState(() => backingUp = true);
    try {
      final data = BackupData(
        measurements.map((r) => r.toJson()).toList(),
        inspection!.sessions!,
        inspection.templates,
      );
      if (restore) {
        final imported = await BackupData.importBackup();
        if (imported == null || !mounted) return;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Restore backup?'),
            content: Text(
              'Merge ${imported.history.length} readings and ${imported.inspections.length} inspections into this phone? Existing records are kept.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Merge'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        final merged =
            mergeRows(
                data.history,
                imported.history,
              ).map(SavedMeasurement.fromJson).toList()
              ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
        await history.save(merged);
        if (mounted)
          setState(() {
            measurements = merged;
            selectedHistory.clear();
          });
        await inspection.restoreRows(
          mergeInspections(data.inspections, imported.inspections),
          mergeRows(data.templates, imported.templates),
        );
      } else if (!await data.export()) {
        return;
      }
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(restore ? 'Backup merged' : 'Backup exported'),
          ),
        );
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Backup operation incomplete: $e. Existing records are retained; retry if needed.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => backingUp = false);
    }
  }

  Future<void> diagnostics() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: Column(
        children: [
          ListTile(
            title: const Text('Bluetooth diagnostics'),
            trailing: TextButton(
              onPressed: () async {
                await Clipboard.setData(
                  ClipboardData(text: session.log.join('\n')),
                );
                if (context.mounted)
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(const SnackBar(content: Text('Log copied')));
              },
              child: const Text('Copy log'),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: session,
              builder: (_, _) => SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: SelectableText(
                  session.log.reversed.take(60).join('\n\n'),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget measure(BuildContext context) {
    final raw = session.lastMeters;
    final mm = double.tryParse(offset.text.trim());
    final valid = mm != null && mm.isFinite && mm >= 0;
    final result = offsetMode
        ? (raw != null && valid ? raw - mm / 1000 : null)
        : raw;
    const panelInk = Color(0xff0e2534);
    const panelAccent = Color(0xff9ce8dc);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Measurement',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            DropdownButton<String>(
              borderRadius: BorderRadius.circular(16),
              value: unit,
              items: inspectionUnits.keys
                  .map((u) => DropdownMenuItem(value: u, child: Text(u)))
                  .toList(),
              onChanged: (u) => setState(() => unit = u!),
            ),
            DropdownButton<int>(
              value: decimalPlaces,
              items: [
                for (var n = 0; n <= 6; n++)
                  DropdownMenuItem(value: n, child: Text('$n decimals')),
              ],
              onChanged: (n) =>
                  setState(() => decimalPlaces = n ?? decimalPlaces),
            ),
          ],
        ),
        const SizedBox(height: 24),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(
              value: false,
              label: Text('Normal'),
              icon: Icon(Icons.straighten),
            ),
            ButtonSegment(
              value: true,
              label: Text('Offset'),
              icon: Icon(Icons.tune),
            ),
          ],
          selected: {offsetMode},
          onSelectionChanged: (s) => setState(() => offsetMode = s.first),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 36),
          decoration: BoxDecoration(
            color: panelInk,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            children: [
              Text(
                offsetMode ? 'CALCULATED CLEARANCE' : 'LAST LASER READING',
                style: TextStyle(letterSpacing: 1.4, color: panelAccent),
              ),
              const SizedBox(height: 20),
              SizedBox(
                height: 88,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value(result),
                    style: TextStyle(
                      fontSize: 64,
                      fontWeight: FontWeight.w600,
                      color: panelAccent,
                    ),
                  ),
                ),
              ),
              Text(
                unit,
                style: const TextStyle(fontSize: 22, color: panelAccent),
              ),
              const SizedBox(height: 12),
              Text(
                raw == null
                    ? 'Waiting for a fresh reading'
                    : 'Compare with the instrument display',
                style: const TextStyle(color: Color(0xffc5d6dd)),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        if (offsetMode) ...[
          TextField(
            controller: offset,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Offset',
              suffixText: 'mm',
              border: const OutlineInputBorder(),
              helperText:
                  'Match the instrument reference and mounting position',
              helperMaxLines: 2,
              errorText: offset.text.isNotEmpty && !valid
                  ? 'Enter a finite, non-negative offset'
                  : null,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          Text('Raw laser reading    ${value(raw)} $unit'),
          Text('Applied offset    ${value(valid ? mm / 1000 : null)} $unit'),
          const SizedBox(height: 12),
          Text(
            result != null && result < 0
                ? 'Offset exceeds the laser reading. Check the offset and reference.'
                : 'Calculated clearance requires validation of the mounting geometry.',
          ),
          const SizedBox(height: 24),
        ],
        SizedBox(
          height: 58,
          child: FilledButton.icon(
            onPressed: session.busy || !session.canPressMeasure
                ? null
                : () async {
                    try {
                      await session.requestMeasurement();
                    } catch (e) {
                      session.record('Capture failed: $e');
                      if (context.mounted)
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(e.toString())));
                    }
                  },
            icon: const Icon(Icons.my_location),
            label: Text(session.busy ? 'Working…' : 'Capture new reading'),
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Each tap sends one key press. The first press can turn on the laser. Press again to take the reading.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                'Recent measurements',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (savingHistory)
              const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (measurements.isEmpty)
          const Card(
            child: ListTile(
              leading: Icon(Icons.history),
              title: Text('No measurements yet'),
              subtitle: Text('New readings will be saved automatically.'),
            ),
          )
        else
          ...measurements
              .take(5)
              .map(
                (reading) => Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    leading: const Icon(Icons.check_circle_outline),
                    title: Text(
                      '${formatReading(reading.resultMeters, reading.unit)} ${reading.unit}',
                    ),
                    subtitle: Text(
                      '${reading.sourceLabel}\n${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(reading.savedAt.toLocal()))} · Automatically saved',
                    ),
                    trailing: ReadingMenu(
                      enabled: !savingHistory,
                      onSelected: (action) => changeHistory(reading, action),
                    ),
                  ),
                ),
              ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: Icon(
              session.connected ? Icons.bluetooth_connected : Icons.bluetooth,
            ),
            title: Text(session.device?.name ?? 'Connect your laser measure'),
            subtitle: Text(session.status),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => page = 1),
          ),
        ),
      ],
    );
  }

  BuildContext? pickerContext;
  Future<void> openToolPicker() async {
    if (pickerContext != null) return;
    final sheet = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        pickerContext = ctx;
        return SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(ctx).height * .72,
            child: ListenableBuilder(
              listenable: session,
              builder: (ctx, _) => ListView(
                padding: const EdgeInsets.all(20),
                children: [devices(ctx)],
              ),
            ),
          ),
        );
      },
    );
    if (!session.busy &&
        !session.scanning &&
        !session.connected &&
        !session.bluetoothOff) {
      session.run(session.scan);
    }
    await sheet;
    pickerContext = null;
    if (session.scanning && !session.busy) await session.run(session.stopScan);
  }

  Future<void> connectTool(BleDevice target) async {
    await session.connect(target);
    final picker = pickerContext;
    if (picker != null && picker.mounted && session.canPressMeasure) {
      Navigator.pop(picker);
    }
  }

  Widget devices(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Devices', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 12),
      const Text(
        'Turn on tool Bluetooth and disconnect other measurement apps. Matching tools are checked when connecting.',
      ),
      const SizedBox(height: 20),
      Text(
        session.device == null
            ? 'Bosch-compatible tools'
            : toolName(session.device!),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (session.bluetoothOff)
        const Card(
          child: ListTile(
            leading: Icon(Icons.bluetooth_disabled),
            title: Text('Bluetooth is off'),
            subtitle: Text(Diagnostics.bluetoothOffMessage),
          ),
        )
      else
        Text(session.status),
      const SizedBox(height: 16),
      if (!session.bluetoothOff)
        Wrap(
          spacing: 12,
          children: [
            FilledButton.icon(
              onPressed: session.busy || session.connected
                  ? null
                  : () => session.run(
                      session.scanning ? session.stopScan : session.scan,
                    ),
              icon: const Icon(Icons.search),
              label: Text(session.scanning ? 'Stop scan' : 'Scan'),
            ),
            if (session.device != null)
              OutlinedButton(
                onPressed: session.busy
                    ? null
                    : () => session.run(
                        session.connected
                            ? session.disconnect
                            : () => connectTool(session.device!),
                      ),
                child: Text(session.connected ? 'Disconnect' : 'Reconnect'),
              ),
          ],
        ),
      if (!session.bluetoothOff &&
          session.remembered != null &&
          session.device == null &&
          !session.devices.containsKey(session.remembered!.deviceId))
        Card(
          child: ListTile(
            leading: const Icon(Icons.history),
            title: Text(toolName(session.remembered!)),
            subtitle: const Text('Previously connected'),
            trailing: TextButton(
              onPressed: session.busy
                  ? null
                  : () => session.run(() async {
                      await UniversalBle.requestPermissions(
                        withAndroidFineLocation: false,
                      );
                      await connectTool(session.remembered!);
                    }),
              child: const Text('Reconnect'),
            ),
          ),
        ),
      if (session.scanning) const LinearProgressIndicator(),
      const SizedBox(height: 16),
      if (!session.bluetoothOff &&
          session.scannedOnce &&
          !session.scanning &&
          !session.connected &&
          session.devices.isEmpty)
        const Card(
          child: ListTile(
            leading: Icon(Icons.bluetooth_searching),
            title: Text('No matching tools found'),
            subtitle: Text(
              'Wake the laser measure, check its Bluetooth symbol and Android Nearby devices permission, then scan again.',
            ),
          ),
        ),
      if (!session.connected && !session.bluetoothOff)
        ...session.devices.values.map(
          (d) => Card(
            child: ListTile(
              leading: const Icon(Icons.bluetooth),
              title: Text(toolName(d)),
              subtitle: Text(d.deviceId),
              trailing: const Icon(Icons.chevron_right),
              onTap: session.busy
                  ? null
                  : () => session.run(() => connectTool(d)),
            ),
          ),
        ),
    ],
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('SendMe Measure'),
      actions: [
        PopupMenuButton<bool>(
          enabled: !backingUp,
          tooltip: 'Backup and restore',
          onSelected: backup,
          itemBuilder: (_) => const [
            PopupMenuItem(value: false, child: Text('Export backup')),
            PopupMenuItem(value: true, child: Text('Restore backup')),
          ],
        ),
        // Testing aid: only in debug builds. Release APKs do not include it.
        if (kDebugMode)
          IconButton(
            onPressed: backingUp ? null : diagnostics,
            tooltip: 'Bluetooth diagnostics',
            icon: const Icon(Icons.bug_report_outlined),
          ),
      ],
    ),
    body: SafeArea(
      child: AbsorbPointer(
        absorbing: backingUp,
        child: ListenableBuilder(
          listenable: session,
          child: page == 2 ? historyPage(context) : null,
          builder: (context, historyView) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: IndexedStack(
                index: page == 3 ? 1 : 0,
                children: [
                  if (page == 2)
                    historyView!
                  else
                    ListView(
                      key: ValueKey(page),
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                      children: [
                        switch (page) {
                          1 => devices(context),
                          _ => measure(context),
                        },
                      ],
                    ),
                  TickerMode(
                    enabled: page == 3,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
                      children: [
                        InspectionPage(
                          key: inspectionKey,
                          tool: session,
                          active: page == 3,
                          onConnect: openToolPicker,
                          onHistoryReading: (reading) =>
                              historyOverrides[session.readingRevision] =
                                  reading,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    floatingActionButton: ListenableBuilder(
      listenable: session,
      builder: (context, _) =>
          !backingUp && (page == 3 || page == 0) && !session.canPressMeasure
          ? FloatingActionButton.extended(
              onPressed: openToolPicker,
              icon: const Icon(Icons.bluetooth_connected),
              label: const Text('Connect tool'),
            )
          : const SizedBox.shrink(),
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: const [3, 0, 1, 2].indexOf(page),
      onDestinationSelected: backingUp
          ? null
          : (p) => setState(() {
              page = const [3, 0, 1, 2][p];
            }),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.assignment_outlined),
          label: 'Inspect',
        ),
        NavigationDestination(icon: Icon(Icons.straighten), label: 'Measure'),
        NavigationDestination(icon: Icon(Icons.bluetooth), label: 'Devices'),
        NavigationDestination(icon: Icon(Icons.history), label: 'History'),
      ],
    ),
  );
}
