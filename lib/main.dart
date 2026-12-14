import 'package:universal_ble/universal_ble.dart' show UniversalBle, BleDevice;
import 'dart:async';
import 'dart:io';
import 'instrument_theme.dart';
import 'inspection_report.dart' show localStamp;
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
    theme: instrumentTheme(Brightness.light),
    darkTheme: instrumentTheme(Brightness.dark),
    home: const DiagnosticPage(watchBluetooth: true),
  ),
);

class DiagnosticPage extends StatefulWidget {
  const DiagnosticPage({
    super.key,
    this.history,
    this.watchBluetooth = false,
    this.tool,
    this.inspectionFile,
  });
  final Diagnostics? tool;
  final File? inspectionFile;
  final MeasurementHistory? history;
  // Off in tests: the plugin's state call leaves a pending timer.
  final bool watchBluetooth;
  @override
  State<DiagnosticPage> createState() => _DiagnosticPageState();
}

class _DiagnosticPageState extends State<DiagnosticPage> {
  late final session = widget.tool ?? Diagnostics();
  final inspectionKey = GlobalKey<InspectionPageState>();
  bool backingUp = false;
  late final history = widget.history ?? MeasurementHistory();
  List<SavedMeasurement> measurements = [];
  bool loadingHistory = true;
  bool savingHistory = false;
  bool historyError = false;
  final pending = <SavedMeasurement>[];
  Future<void> staging = Future<void>.value();
  final historyOverrides = <int, SavedMeasurement>{};
  final confirmations = <String, Completer<bool>>{};
  void finishConfirmation(String? id, bool saved) {
    confirmations.remove(id)?.complete(saved);
  }

  void failConfirmations() {
    for (final id in confirmations.keys.toList()) {
      finishConfirmation(id, false);
    }
  }

  void retryHistory() {
    setState(() => writeError = false);
    persistReadings();
  }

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
    failConfirmations();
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
      failConfirmations();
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
    if (session.lastDeviceId != session.device?.deviceId ||
        !session.connected ||
        session.bluetoothOff ||
        session.receivedAt == null)
      return;
    final mm = double.tryParse(offset.text.trim());
    final revision = observedRevision;
    final general = page == 0 && !session.assignmentPaused;
    final fallback = SavedMeasurement(
      id: newRecordId(),
      savedAt: session.receivedAt!,
      rawMeters: raw,
      deviceId: session.lastDeviceId,
      deviceName: session.device?.name,
      driver: session.driver.id,
      offsetMillimeters:
          general && offsetMode && mm != null && mm.isFinite && mm >= 0
          ? mm
          : null,
      unit: general ? unit : 'mm',
      source: session.assignmentPaused
          ? 'Unassigned · interrupted capture'
          : switch (page) {
              0 => 'Measure',
              3 => 'Inspect · Unassigned',
              1 => 'Devices',
              _ => 'History',
            },
    );
    // The inspection listener supplies the exact capture context in the same notification.
    staging = staging.then((_) async {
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
      if (historyError || writeError) finishConfirmation(reading.id, false);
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
        for (final reading in batch) {
          finishConfirmation(reading.id, true);
        }
        if (mounted) setState(() => measurements = updated);
      }
    } catch (_) {
      failConfirmations();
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
    onRetrySave: retryHistory,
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
            scrollable: true,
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
        final mergedInspections = mergeInspections(
          data.inspections,
          imported.inspections,
        );
        final mergedTemplates = mergeRows(data.templates, imported.templates);
        await history.save(merged);
        if (mounted)
          setState(() {
            measurements = merged;
            selectedHistory.clear();
          });
        await inspection.restoreRows(mergedInspections, mergedTemplates);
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

  Future<void> takeReading() async {
    if (session.busy || !session.canPressMeasure) return;
    FocusScope.of(context).unfocus();
    try {
      await session.requestMeasurement();
    } on MeasurementCancelled {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Capture cancelled')));
    } catch (e) {
      session.record('Capture failed: $e');
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Widget measure(BuildContext context) {
    final theme = Theme.of(context);
    final mm = double.tryParse(offset.text.trim());
    final valid = mm != null && mm.isFinite && mm >= 0;
    final latest = measurements.firstOrNull;
    final active = session.requestPending;
    final saving =
        savingHistory || pending.isNotEmpty || confirmations.isNotEmpty;
    final ready = session.canPressMeasure && !session.bluetoothOff;
    final status = historyError
        ? 'History unavailable'
        : writeError
        ? 'Reading waiting to save'
        : loadingHistory
        ? 'Loading history…'
        : saving
        ? 'Saving…'
        : latest == null
        ? 'Waiting for a fresh reading'
        : 'Saved · ${localStamp(latest.savedAt.toIso8601String())}';
    return Column(
      children: [
        Expanded(
          child: ListView(
            key: const PageStorageKey('measure'),
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                children: [
                  Text('Measurement', style: theme.textTheme.headlineMedium),
                  Wrap(
                    spacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<String>(
                        value: unit,
                        items: [
                          for (final u in inspectionUnits.keys)
                            DropdownMenuItem(value: u, child: Text(u)),
                        ],
                        onChanged: active
                            ? null
                            : (u) => setState(() => unit = u!),
                      ),
                      DropdownButton<int>(
                        value: decimalPlaces,
                        items: [
                          for (var i = 0; i <= 6; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text(i == 1 ? '1 decimal' : '$i decimals'),
                            ),
                        ],
                        onChanged: (i) =>
                            setState(() => decimalPlaces = i ?? decimalPlaces),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                style: const ButtonStyle(
                  minimumSize: WidgetStatePropertyAll(Size(48, 48)),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.all(Radius.circular(10)),
                    ),
                  ),
                ),
                showSelectedIcon: false,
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
                onSelectionChanged: active
                    ? null
                    : (v) => setState(() => offsetMode = v.first),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: instrumentInk,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: DefaultTextStyle(
                  style: theme.textTheme.bodySmall!.copyWith(
                    color: Colors.white,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        latest?.offsetMillimeters == null
                            ? 'LAST DISTANCE'
                            : 'LAST OFFSET RESULT',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: instrumentMint,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${value(latest?.resultMeters)} $unit',
                          style: numericStyle.copyWith(
                            fontSize: 44,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      if (latest == null &&
                          status != 'Waiting for a fresh reading')
                        const Text('Waiting for a fresh reading'),
                      if (latest != null) ...[
                        Text(latest.sourceLabel),
                        if (latest.offsetMillimeters != null ||
                            latest.correctedMm != null)
                          Text(
                            [
                              'Raw ${value(latest.rawMeters)} $unit',
                              if (latest.correctedMm != null)
                                'Corrected ${distanceText(latest.correctedMm, unit)}',
                              if (latest.offsetMillimeters != null)
                                'Offset ${distanceText(latest.offsetMillimeters, unit)}',
                            ].join('  ·  '),
                          ),
                        if (latest.resultMm < 0)
                          const Text(
                            'Negative result · check the offset and reference.',
                          ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        status,
                        style: TextStyle(
                          color: historyError || writeError
                              ? const Color(0xffffbbb5)
                              : instrumentMint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (offsetMode) ...[
                const SizedBox(height: 14),
                TextField(
                  controller: offset,
                  enabled: !active,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Offset for new readings',
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    hintText: 'Optional',
                    suffixText: 'mm',
                    helperText: 'Leave blank to save the raw distance.',
                    helperMaxLines: 4,
                    errorText: offset.text.isNotEmpty && !valid
                        ? 'Enter a finite, non-negative offset'
                        : null,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Recent measurements',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: active ? null : () => setState(() => page = 2),
                    child: const Text('View all'),
                  ),
                ],
              ),
              if (measurements.isEmpty && !loadingHistory && !historyError)
                const Text('New readings are saved automatically.'),
              for (final reading in measurements.take(5))
                Card(
                  child: ListTile(
                    title: Text(
                      '${formatReading(reading.resultMeters, reading.unit)} ${reading.unit}',
                      style: theme.textTheme.titleMedium,
                    ),
                    subtitle: Text(
                      '${reading.sourceLabel}\n${localStamp(reading.savedAt.toIso8601String())}',
                      style: theme.textTheme.bodySmall,
                    ),
                    trailing: ReadingMenu(
                      enabled: !savingHistory,
                      onSelected: (action) => changeHistory(reading, action),
                    ),
                  ),
                ),
            ],
          ),
        ),
        MeasureBar(
          ready: ready,
          busy: active,
          locked:
              session.busy ||
              offsetMode && offset.text.isNotEmpty && !valid && ready,
          measure: takeReading,
          connect: openToolPicker,
          cancel: active ? session.cancelMeasurement : null,
          retry: historyError
              ? loadHistory
              : writeError
              ? retryHistory
              : null,
          // History failures are retried in History, not as an inspection save.
          retryLabel: 'Retry',
          message: active
              ? 'Waiting for the instrument'
              : historyError
              ? 'History unavailable'
              : writeError
              ? 'Reading waiting to save in History'
              : saving
              ? 'Saving…'
              : ready
              ? 'Connected · ready to measure'
              : session.status,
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
                padding: const EdgeInsets.all(14),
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
      if (!session.connected && !session.bluetoothOff) ...[
        const Text(
          'Turn on Bluetooth on your tool and disconnect it from other measurement apps.',
        ),
        const SizedBox(height: 16),
      ],
      Row(
        children: [
          Icon(
            session.connected ? Icons.bluetooth_connected : Icons.bluetooth,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              session.device == null
                  ? 'Bosch-compatible tools'
                  : toolName(session.device!),
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      if (session.bluetoothOff)
        const Card(
          child: ListTile(
            leading: Icon(Icons.bluetooth_disabled),
            title: Text('Bluetooth is off'),
            subtitle: Text(Diagnostics.bluetoothOffMessage),
          ),
        )
      else
        Text(
          session.requestPending ? 'Measuring…' : session.status,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      const SizedBox(height: 16),
      if (!session.bluetoothOff)
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            if (!session.connected)
              FilledButton.icon(
                onPressed: session.busy
                    ? null
                    : () => session.run(
                        session.scanning ? session.stopScan : session.scan,
                      ),
                icon: Icon(session.scanning ? Icons.stop : Icons.search),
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
      const SizedBox(height: 12),
      if (!session.bluetoothOff &&
          session.remembered != null &&
          session.device == null &&
          !session.devices.containsKey(session.remembered!.deviceId))
        Card(
          child: ListTile(
            leading: const Icon(Icons.history),
            title: Text(toolName(session.remembered!)),
            subtitle: const Text('Previously connected · Tap to reconnect'),
            trailing: const Icon(Icons.chevron_right),
            onTap: session.busy
                ? null
                : () => session.run(() async {
                    await UniversalBle.requestPermissions(
                      withAndroidFineLocation: false,
                    );
                    await connectTool(session.remembered!);
                  }),
          ),
        ),
      if (session.scanning)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: LinearProgressIndicator(),
        ),
      const SizedBox(height: 8),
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
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compactLandscape = size.width >= 640 && size.height < 500;
    const destinations = [
      NavigationDestination(
        icon: Icon(Icons.assignment_outlined),
        label: 'Inspect',
      ),
      NavigationDestination(icon: Icon(Icons.straighten), label: 'Measure'),
      NavigationDestination(icon: Icon(Icons.bluetooth), label: 'Devices'),
      NavigationDestination(icon: Icon(Icons.history), label: 'History'),
    ];
    const pages = [3, 0, 1, 2];
    void navigate(int index) {
      if (session.requestPending || backingUp) return;
      FocusScope.of(context).unfocus();
      setState(() => page = pages[index]);
    }

    return Scaffold(
      appBar: AppBar(
        title: const FittedBox(
          fit: BoxFit.scaleDown,
          child: Text('SendMe Measure'),
        ),
        actions: [
          if (compactLandscape)
            for (final (index, item) in destinations.indexed)
              IconButton(
                tooltip: item.label,
                onPressed: () => navigate(index),
                style: IconButton.styleFrom(
                  backgroundColor: pages[index] == page
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                ),
                icon: item.icon,
              ),
          if (page == 3 || page == 0)
            ListenableBuilder(
              listenable: session,
              builder: (context, _) {
                final label = session.bluetoothOff
                    ? 'Bluetooth off'
                    : session.requestPending
                    ? 'Measuring'
                    : session.canPressMeasure
                    ? 'Ready'
                    : session.scanning
                    ? 'Scanning'
                    : session.connected
                    ? 'Connected'
                    : session.status == 'Connecting'
                    ? 'Connecting'
                    : 'Connect tool';
                final icon = Icon(
                  session.bluetoothOff
                      ? Icons.bluetooth_disabled
                      : session.canPressMeasure
                      ? Icons.bluetooth_connected
                      : Icons.bluetooth,
                );
                final connect = backingUp || session.busy
                    ? null
                    : openToolPicker;
                final space =
                    size.width -
                    (compactLandscape ? 192 : 0) -
                    (kDebugMode ? 48 : 0);
                if (space <
                    180 + MediaQuery.textScalerOf(context).scale(14) * 10) {
                  return IconButton(
                    tooltip: label,
                    onPressed: connect,
                    icon: icon,
                    color: Theme.of(context).colorScheme.primary,
                  );
                }
                return TextButton.icon(
                  onPressed: connect,
                  icon: icon,
                  label: Text(label),
                );
              },
            ),
          PopupMenuButton<bool>(
            icon: const Icon(Icons.folder_open_outlined),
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
                    else if (page == 1)
                      ListView(
                        key: const PageStorageKey('devices'),
                        padding: const EdgeInsets.all(14),
                        children: [devices(context)],
                      )
                    else if (page == 0)
                      measure(context)
                    else
                      const SizedBox.shrink(),
                    TickerMode(
                      enabled: page == 3,
                      child: InspectionPage(
                        key: inspectionKey,
                        storageFile: widget.inspectionFile,
                        tool: session,
                        active: page == 3,
                        onConnect: openToolPicker,
                        onHistoryReading: (reading) =>
                            historyOverrides[session.readingRevision] = reading,
                        historyConfirmation: (reading) =>
                            (confirmations[reading.id!] = Completer<bool>())
                                .future,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar:
          compactLandscape || MediaQuery.viewInsetsOf(context).bottom > 0
          ? null
          : NavigationBar(
              selectedIndex: pages.indexOf(page),
              onDestinationSelected: backingUp ? null : navigate,
              destinations: destinations,
            ),
    );
  }
}
