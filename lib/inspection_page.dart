import 'offset_editor.dart';
import 'dart:async';
import 'inspection_units.dart';
import 'inspection_setup.dart';
import 'diagnostics.dart';
import 'reading_editor.dart';
import 'inspection_report.dart';
import 'measurement_history.dart';
import 'json_storage.dart';
import 'dart:io';
import 'instrument_theme.dart';
import 'position_diagram.dart';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

class InspectionPage extends StatefulWidget {
  const InspectionPage({
    super.key,
    this.storageFile,
    this.active = true,
    required this.tool,
    required this.onConnect,
    this.onHistoryReading,
    this.historyConfirmation,
  });
  final File? storageFile;
  final Future<bool> Function(SavedMeasurement)? historyConfirmation;
  final bool active;
  final Diagnostics tool;
  final VoidCallback onConnect;
  final ValueChanged<SavedMeasurement>? onHistoryReading;
  @override
  State<InspectionPage> createState() => InspectionPageState();
}

class InspectionPageState extends State<InspectionPage> {
  List<Map<String, dynamic>>? sessions;
  late File file, templateFile;
  List<Setup> templates = [];
  bool loadFailed = false, writing = false;
  int? selected;
  int blade = 1, position = 1;
  bool capturing = false;
  bool editingOffset = false;
  int seenReading = 0;
  bool savingCapture = false;
  int attemptLimit = 20;

  String captureStatus = '';
  Map<String, dynamic>? pendingAttempt;
  int? pendingIndex;
  bool get controlsLocked => writing || capturing || pendingAttempt != null;
  bool get backupReady => sessions != null && !loadFailed && !controlsLocked;
  Future<void> restoreRows(
    List<Setup> rows,
    List<Setup> restoredTemplates,
  ) async {
    if (!backupReady) throw StateError('Inspections are busy');
    if (!await persist(rows, null))
      throw StateError('Could not restore inspections');
    await writeJsonRows(templateFile, restoredTemplates);
    if (mounted) setState(() => templates = restoredTemplates);
  }

  @override
  void initState() {
    super.initState();
    seenReading = widget.tool.readingRevision;
    widget.tool.addListener(onToolReading);
    load();
  }

  @override
  void dispose() {
    widget.tool.removeListener(onToolReading);
    if (capturing) widget.tool.cancelMeasurement();
    super.dispose();
  }

  bool autoAdvance = false;
  bool changingPreference = false;
  bool preferenceFailed = false;
  int? pendingConnection;
  Future<bool>? pendingHistory;
  final queuedCaptures =
      <({Setup attempt, int index, int connection, Future<bool>? history})>[];

  Future<void> setAutoAdvance(bool value) async {
    if (changingPreference || controlsLocked) return;
    setState(() => changingPreference = true);
    try {
      await writeJsonRows(preferenceFile, [
        {'autoAdvance': value},
      ]);
      if (mounted)
        setState(() {
          autoAdvance = value;
          preferenceFailed = false;
        });
    } catch (_) {
      if (mounted) setState(() => preferenceFailed = true);
    } finally {
      if (mounted) setState(() => changingPreference = false);
    }
  }

  File get preferenceFile => File('${file.path}.preferences.json');

  void selectCell(int b, int p) {
    if (controlsLocked) return;
    setState(() {
      blade = b;
      position = p;
      attemptLimit = 20;
      captureStatus = '';
    });
  }

  void enqueue(Setup attempt, int index, {Future<bool>? history}) {
    stageAttempt(sessions![index], attempt);
    final connection = widget.tool.connectionRevision;
    setState(() {
      if (pendingAttempt == null) {
        pendingAttempt = attempt;
        pendingIndex = index;
        pendingConnection = connection;
        pendingHistory = history;
      } else {
        queuedCaptures.add((
          attempt: attempt,
          index: index,
          connection: connection,
          history: history,
        ));
      }
    });
    saveCapture();
  }

  void onToolReading() {
    final tool = widget.tool;
    if (tool.readingRevision == seenReading) return;
    seenReading = tool.readingRevision;
    final index = selected;
    final raw = tool.lastMeters;
    final at = tool.receivedAt;
    if (!mounted ||
        index == null ||
        sessions == null ||
        raw == null ||
        at == null ||
        tool.lastDeviceId != tool.device?.deviceId ||
        !tool.canPressMeasure ||
        tool.assignmentPaused ||
        tool.bluetoothOff)
      return;
    // Only the initiating workflow may claim a phone request. Physical events
    // belong to the visible cell, never a covered route or a hidden tab.
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final visible =
        ModalRoute.of(context)?.isCurrent == true &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (!capturing &&
        (!widget.active ||
            (!editingOffset && (tool.requestPending || !visible)))) {
      return;
    }
    final s = sessions![index];
    final reading = SavedMeasurement(
      id: newRecordId(),
      savedAt: at,
      rawMeters: raw,
      inspectionId: inspectionId(s),
      deviceId: tool.lastDeviceId,
      deviceName: tool.device?.name,
      driver: tool.driver.id,
      offsetMillimeters: editingOffset
          ? null
          : (s['offsetMm'] as num?)?.toDouble(),
      unit: editingOffset ? offsetUnit(s) : inspectionUnit(s),
      source: editingOffset
          ? 'Inspect · ${s['name']} · Offset'
          : 'Inspect · ${s['name']} · Blade $blade · ${positionName(s, position)}',
    );
    widget.onHistoryReading?.call(reading);
    if (editingOffset) return;
    enqueue(
      {
        'id': reading.id,
        'blade': blade,
        'position': position,
        'deviceId': tool.lastDeviceId,
        'at': at.toUtc().toIso8601String(),
        'laser': reading.toJson(),
      },
      index,
      history: widget.historyConfirmation?.call(reading),
    );
  }

  void advanceAfterSave(int index, Setup attempt, int? connection) {
    if (!autoAdvance ||
        changingPreference ||
        !widget.active ||
        selected != index ||
        !widget.tool.canPressMeasure ||
        widget.tool.bluetoothOff ||
        widget.tool.connectionRevision != connection ||
        attempt['laser'] == null ||
        attempt['blade'] != blade ||
        attempt['position'] != position ||
        pendingAttempt != null ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final summary = summaryFor(sessions![index]);
    final cell = summary.cells[(blade, position)];
    if (cell == null ||
        cell.clearance == null ||
        cell.attempts.last['id'] != attempt['id']) {
      return;
    }
    final next = summary.nextPending(blade, position);
    if (next != null) {
      blade = next.$1;
      position = next.$2;
      attemptLimit = 20;
      captureStatus += ' · Advanced to B$blade / P$position';
    } else {
      captureStatus += summary.complete
          ? ' · All positions recorded'
          : ' · End of sequence';
    }
  }

  Future<void> saveCapture() async {
    if (writing || savingCapture || pendingAttempt == null) return;
    savingCapture = true;
    try {
      while (mounted && pendingAttempt != null) {
        final attempt = pendingAttempt!, index = pendingIndex!;
        final rows = [...sessions!], s = rows[index];
        rows[index] = {
          ...s,
          'attempts': [
            ...s['attempts'] as List,
            if (!(s['attempts'] as List).any((r) => r['id'] == attempt['id']))
              attempt,
          ],
        };
        final connection = pendingConnection;
        final confirmation = pendingHistory;
        final saved = await persist(rows, index);
        final historySaved =
            saved && (confirmation == null || await confirmation);
        if (!mounted) return;
        setState(() {
          if (saved) {
            if (queuedCaptures.isEmpty) {
              pendingAttempt = null;
              pendingIndex = null;
              pendingConnection = null;
              pendingHistory = null;
            } else {
              final next = queuedCaptures.removeAt(0);
              pendingAttempt = next.attempt;
              pendingIndex = next.index;
              pendingConnection = next.connection;
              pendingHistory = next.history;
            }
            captureStatus =
                'Saved to Blade ${attempt['blade']} / ${positionName(s, attempt['position'])}';
            if (!historySaved) {
              captureStatus =
                  'Inspection recorded · History copy pending. Retry in History.';
            }
          } else {
            captureStatus =
                'Reading received, but saving failed. Tap Retry save.';
          }
        });
        if (!saved) break;
        if (isNegative(attempt) &&
            widget.active &&
            selected == index &&
            ModalRoute.of(context)?.isCurrent == true) {
          await verifyNegative(attempt);
        }
        if (mounted && historySaved && autoAdvance) {
          setState(() => advanceAfterSave(index, attempt, connection));
        }
      }
    } finally {
      savingCapture = false;
    }
  }

  void stageAttempt(Setup s, Map<String, dynamic> attempt) {
    try {
      stageRecord(file, {...attempt, 'inspectionId': inspectionId(s)});
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not stage inspection reading. Retrying save.'),
          ),
        );
    }
  }

  Future<void> load() async {
    try {
      file =
          widget.storageFile ??
          File(
            '${(await getApplicationDocumentsDirectory()).path}/anfd-inspections-v1.json',
          );
      templateFile = File('${file.path}.templates.json');
      try {
        final settings = await readJsonRows(preferenceFile);
        autoAdvance =
            settings.isNotEmpty && settings.first['autoAdvance'] == true;
      } catch (_) {
        preferenceFailed = true;
      }
      final loadedTemplates = await readJsonRows(templateFile);
      final rows = await readJsonRows(file);
      final pending = pendingRecords(file);
      for (final attempt in pending) {
        final index = rows.indexWhere(
          (s) => inspectionId(s) == attempt['inspectionId'],
        );
        if (index < 0) continue;
        final attempts = rows[index]['attempts'] as List;
        if (!attempts.any((r) => r['id'] == attempt['id']))
          attempts.add({...attempt}..remove('inspectionId'));
      }
      if (pending.isNotEmpty) {
        await writeJsonRows(file, rows);
        clearPending(
          file,
          rows
              .expand((s) => s['attempts'] as List)
              .map((r) => r['id'])
              .whereType<String>()
              .toSet(),
        );
      }
      if (mounted)
        setState(() {
          sessions = rows;
          templates = loadedTemplates;
          loadFailed = false;
        });
    } catch (_) {
      if (mounted) setState(() => loadFailed = true);
    }
  }

  Future<bool> persist(List<Map<String, dynamic>> rows, int? index) async {
    setState(() => writing = true);
    try {
      await writeJsonRows(file, rows);
      clearPending(
        file,
        rows
            .expand((s) => s['attempts'] as List)
            .map((r) => r['id'])
            .whereType<String>()
            .toSet(),
      );
      if (mounted)
        setState(() {
          sessions = rows;
          selected = index;
        });
      return true;
    } catch (_) {
      if (mounted && (!savingCapture || pendingAttempt == null)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Please retry.')),
        );
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => writing = false);
        if (!savingCapture && pendingAttempt != null)
          scheduleMicrotask(saveCapture);
      }
    }
  }

  Future<void> updateSession(Map<String, dynamic> changes) async {
    final index = selected!, rows = [...sessions!];
    rows[index] = {...rows[index], ...changes};
    await persist(rows, index);
  }

  void report(Map<String, dynamic> s) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => InspectionReportPage(summary: InspectionSummary(s)),
      ),
    );
  }

  Future<void> renamePosition(Setup s, [int? number]) async {
    final result = await positionEditor(context, s, number ?? position);
    if (result != null && mounted) await updateSession(result);
  }

  Future<Setup?> saveTemplate(Setup source) async {
    final config = await Navigator.push<Setup>(
      context,
      MaterialPageRoute(builder: (_) => TemplateEditor(source: source)),
    );
    if (config == null || !mounted) return null;
    setState(() => writing = true);
    try {
      final rows = [config, ...templates];
      await writeJsonRows(templateFile, rows);
      if (mounted) {
        setState(() => templates = rows);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Template saved: ${config['name']}')),
        );
      }
      return config;
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save template. Try again.')),
        );
      return null;
    } finally {
      if (mounted) setState(() => writing = false);
    }
  }

  Future<Map<String, String>?> names(
    Setup s, {
    required bool editing,
  }) => showDialog<Map<String, String>>(
    context: context,
    builder: (_) => ReadingFields(
      title: editing ? 'Edit inspection details' : 'Name your inspection',
      textOnly: true,
      validateField: (field, value) =>
          field == 'Inspection name' &&
              duplicateInspectionName(
                sessions!,
                value,
                except: editing ? selected : null,
              )
          ? 'An inspection with this name already exists'
          : null,
      optional: const {'Project', 'Machine'},
      fields: {
        'Inspection name': editing ? s['name'] : '',
        'Project': s['project'] ?? '',
        'Machine': s['machine'] ?? '',
      },
      hint: editing
          ? null
          : '${s['blades']} blades · ${s['positions']} positions. Project and machine are optional.',
      submitLabel: editing ? 'Save changes' : 'Start inspection',
    ),
  );

  Future<void> setOffset(Map<String, dynamic> s) async {
    editingOffset = true;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => OffsetEditor(
        tool: widget.tool,
        setup: s,
        onConnect: widget.onConnect,
      ),
    );
    editingOffset = false;
    if (result != null && mounted) await updateSession(result);
  }

  bool isNegative(Map<String, dynamic> attempt) {
    if (attempt['laser'] == null) return false;
    final laser = SavedMeasurement.fromJson(attempt['laser']);
    return laser.offsetMillimeters != null && laser.resultMm < 0;
  }

  Future<void> verifyNegative(Map<String, dynamic> attempt) async {
    final index = selected!;
    final setup = sessions![index];
    final laser = SavedMeasurement.fromJson(attempt['laser']);
    final ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialog) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: const Text('Verify negative clearance'),
        content: Text(
          'Blade ${attempt['blade']} / ${positionName(setup, attempt['position'])}\n'
          '${distanceText(laser.resultMm, inspectionUnit(setup))}\n\n'
          'The applied offset exceeds the measured distance. Check the offset and measurement. '
          'Press OK to accept this signed reading for the inspection.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Review later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || selected != index) return;
    final rows = [...sessions![index]['attempts'] as List];
    final i = rows.indexOf(attempt);
    if (i < 0) return;
    rows[i] = {
      ...attempt,
      'negativeVerifiedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await updateSession({'attempts': rows});
  }

  Future<void> changeAttempt(Map<String, dynamic> r, String action) async {
    final s = sessions![selected!];
    final rows = [...s['attempts'] as List];
    final index = rows.indexOf(r);
    if (index < 0) return;
    if (action == 'delete') {
      if (!await confirmReadingDeletion(
        context,
        'Remove this attempt from Blade ${r['blade']} / ${positionName(s, r['position'])}? The report will update immediately.',
      ))
        return;
      rows.removeAt(index);
    } else {
      final changed = {
        ...r,
        'editedAt': DateTime.now().toUtc().toIso8601String(),
      };
      if (r['laser'] != null) {
        final v = await editLaser(
          context,
          SavedMeasurement.fromJson(r['laser']),
          displayUnit: inspectionUnit(s),
          appliedOffsetUnit: offsetUnit(s),
        );
        if (v == null) return;
        changed['laser'] = v.toJson();
        changed.remove('negativeVerifiedAt');
      } else {
        final v = await showDialog<Map<String, String>>(
          context: context,
          builder: (_) => ReadingFields(
            title: 'Edit manual reading',
            unit: inspectionUnit(s),
            fields: {
              'Manual clearance': fromMillimeters(
                r['manualMm'],
                inspectionUnit(s),
              ).toString(),
            },
          ),
        );
        if (v == null) return;
        changed['originalManualMm'] ??= r['manualMm'];
        changed['manualMm'] = toMillimeters(
          double.parse(v['Manual clearance']!),
          inspectionUnit(s),
        );
      }
      rows[index] = changed;
    }
    if (mounted) {
      captureStatus = '';
      await updateSession({'attempts': rows});
    }
  }

  // A saved edit replaces the session map. BLE status updates reuse it.
  final summaries = Expando<InspectionSummary>();
  InspectionSummary summaryFor(Setup s) =>
      summaries[s] ??= InspectionSummary(s);

  Widget inspectionCard(Map<String, dynamic> s, int index) {
    final summary = summaryFor(s);
    final status = summary.complete ? 'Complete' : 'In progress';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: controlsLocked
            ? null
            : () => setState(() {
                selected = index;
                captureStatus = '';
                blade = 1;
                position = 1;
              }),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 10, 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s['name']),
                subtitle: inspectionIdentity(s).isEmpty
                    ? null
                    : Text(inspectionIdentity(s)),
                trailing: IconButton(
                  tooltip: 'Delete inspection',
                  onPressed: controlsLocked
                      ? null
                      : () => deleteInspection(index),
                  icon: const Icon(Icons.delete_outline),
                ),
                onTap: controlsLocked
                    ? null
                    : () => setState(() {
                        selected = index;
                        captureStatus = '';
                        blade = 1;
                        position = 1;
                      }),
              ),
              LinearProgressIndicator(value: summary.measured / summary.total),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '$status · ${summary.measured}/${summary.total} clearances',
                  ),
                  TextButton.icon(
                    onPressed: () => report(s),
                    icon: const Icon(Icons.description_outlined),
                    label: const Text('View report'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> deleteInspection(int index) async {
    if (controlsLocked) return;
    final inspection = sessions![index];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete inspection?'),
        content: Text(
          'Delete "${inspection['name']}" and all its readings? This cannot be undone. Saved templates will remain.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete inspection'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || controlsLocked) return;
    final rows = [...sessions!]..removeAt(index);
    final next = selected == null || selected == index
        ? null
        : selected! > index
        ? selected! - 1
        : selected;
    if (await persist(rows, next) && mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Inspection deleted')));
    }
  }

  String laserLabel(SavedMeasurement r) =>
      distanceText(r.resultMeters * 1000, inspectionUnit(sessions![selected!]));

  String laserCalculation(SavedMeasurement r) {
    final u = inspectionUnit(sessions![selected!]);
    final raw = distanceText(r.distanceMm, u);
    final source = r.correctedMm == null ? 'raw' : 'corrected';
    if (r.offsetMillimeters == null) return 'Laser: $raw $source (no offset)';
    return '$raw $source - ${distanceText(r.offsetMillimeters, u)} offset = ${distanceText(r.resultMeters * 1000, u)}';
  }

  Future<void> create() async {
    var chosen = await Navigator.push<Setup>(
      context,
      MaterialPageRoute(
        builder: (_) => SetupChooser(templates: templates, sessions: sessions!),
      ),
    );
    if (chosen == null || !mounted) return;
    if (chosen['newTemplate'] == true)
      chosen = await saveTemplate(builtInSetups.first);
    if (chosen == null || !mounted) return;
    final config = configurationOf(chosen);
    final info = await names(config, editing: false);
    if (info == null || !mounted) return;
    blade = 1;
    position = 1;
    captureStatus = '';
    await persist([
      {
        ...config,
        'id': newRecordId(),
        'name': info['Inspection name'],
        'project': info['Project'],
        'machine': info['Machine'],
        'created': DateTime.now().toUtc().toIso8601String(),
        'attempts': [],
      },
      ...sessions!,
    ], 0);
  }

  Future<void> recordManual() async {
    final index = selected!, b = blade, p = position, s = sessions![index];
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => ReadingFields(
        title: 'Manual clearance · Blade $b / ${positionName(s, p)}',
        unit: inspectionUnit(s),
        fields: {'Manual clearance': ''},
        hint: 'Enter the measured clearance in ${inspectionUnit(s)}.',
        submitLabel: 'Save manual reading',
      ),
    );
    if (result == null || !mounted) return;
    final attempt = <String, dynamic>{
      'id': newRecordId(),
      'blade': b,
      'position': p,
      'manualMm': toMillimeters(
        double.parse(result['Manual clearance']!),
        inspectionUnit(s),
      ),
      'at': DateTime.now().toUtc().toIso8601String(),
    };
    enqueue(attempt, index);
  }

  Future<void> capture() async {
    if (controlsLocked || widget.tool.busy) return;
    if (!widget.tool.canPressMeasure) {
      widget.onConnect();
      return;
    }
    setState(() {
      capturing = true;
      captureStatus =
          'Measuring Blade $blade / ${positionName(sessions![selected!], position)}…';
    });
    try {
      // The revision listener stages the result, including synchronous replies.
      await widget.tool.requestMeasurement();
    } on MeasurementCancelled {
      if (mounted) setState(() => captureStatus = 'Capture cancelled.');
    } catch (e) {
      if (mounted) {
        setState(
          () => captureStatus = e
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('TimeoutException: ', ''),
        );
      }
      widget.tool.record('Capture failed: $e');
    } finally {
      if (mounted) setState(() => capturing = false);
    }
  }

  void cancelCapture() => widget.tool.cancelMeasurement();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (loadFailed)
      return ListTile(
        title: const Text('Could not open inspections'),
        trailing: TextButton(onPressed: load, child: const Text('Retry')),
      );
    if (sessions == null) return const LinearProgressIndicator();
    if (selected == null) {
      final list = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ANFD inspections', style: t.textTheme.headlineMedium),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: controlsLocked ? null : create,
            icon: const Icon(Icons.add),
            label: const Text('Start inspection'),
          ),
          const SizedBox(height: 10),
          if (sessions!.isEmpty)
            const Text(
              'Choose a setup to capture Bosch readings by blade and position.',
            ),
          for (var i = 0; i < sessions!.length; i++)
            inspectionCard(sessions![i], i),
        ],
      );
      return scrollBody(list);
    }
    final s = sessions![selected!],
        count = s['positions'] as int,
        blades = s['blades'] as int;
    final summary = summaryFor(s);
    final cell = summary.cells[(blade, position)];
    final current = cell?.attempts.reversed ?? const <Setup>[];
    final delta = cell?.difference;
    final laser = cell?.laser;
    final unit = inspectionUnit(s);
    final colors = t.colorScheme;
    final latestDevice = current.where((r) => r['laser'] != null).firstOrNull;
    final latestManual = current
        .where((r) => r['manualMm'] != null)
        .firstOrNull;
    Widget readingCard(Map<String, dynamic> r) => Card(
      color: isNegative(r) ? t.colorScheme.errorContainer : null,
      child: ListTile(
        trailing: ReadingMenu(
          enabled: !controlsLocked,
          onSelected: (action) => changeAttempt(r, action),
        ),
        title: Text(
          r['laser'] == null
              ? 'Manual · ${distanceText(r['manualMm'], inspectionUnit(s))}'
              : laserLabel(SavedMeasurement.fromJson(r['laser'])),
          style: t.textTheme.titleMedium,
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (identical(r, latestDevice) || identical(r, latestManual))
              Text(
                identical(r, latestDevice)
                    ? 'Current device result'
                    : 'Current manual reference',
                style: t.textTheme.labelMedium?.copyWith(color: colors.primary),
              ),
            if (r['laser'] != null) ...[
              Text(
                SavedMeasurement.fromJson(r['laser']).offsetMillimeters == null
                    ? 'Raw laser distance'
                    : SavedMeasurement.fromJson(r['laser']).resultMm < 0
                    ? (DateTime.tryParse(
                                r['negativeVerifiedAt']?.toString() ?? '',
                              ) !=
                              null
                          ? 'Verified negative clearance'
                          : 'Negative clearance — awaiting verification')
                    : 'Offset-adjusted reading',
              ),
              const SizedBox(height: 4),
              Text(laserCalculation(SavedMeasurement.fromJson(r['laser']))),
              if (isNegative(r) &&
                  DateTime.tryParse(
                        r['negativeVerifiedAt']?.toString() ?? '',
                      ) ==
                      null)
                TextButton.icon(
                  onPressed: controlsLocked ? null : () => verifyNegative(r),
                  icon: const Icon(Icons.warning_amber_rounded),
                  label: const Text('Review warning'),
                ),
            ],
            Text(
              '${localStamp(r['at'])}${r['editedAt'] == null ? '' : ' · edited'}',
            ),
          ],
        ),
      ),
    );
    final ordinal = (blade - 1) * count + position - 1;
    void move(int step) {
      final i = (ordinal + step) % summary.total;
      selectCell(i ~/ count + 1, i % count + 1);
    }

    final diagram = Column(
      children: [
        PositionDiagram(
          summary: summary,
          blade: blade,
          position: position,
          onSelect: controlsLocked ? null : (i) => selectCell(blade, i),
          onEdit: controlsLocked ? null : (i) => renamePosition(s, i),
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous cell',
              onPressed: controlsLocked || summary.total == 1
                  ? null
                  : () => move(-1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  isExpanded: true,
                  value: position,
                  items: [
                    for (var i = 1; i <= count; i++)
                      DropdownMenuItem(
                        value: i,
                        child: Text(
                          positionName(s, i),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: controlsLocked
                      ? null
                      : (i) => selectCell(blade, i!),
                ),
              ),
            ),
            TextButton(
              onPressed: controlsLocked || summary.total == 1
                  ? null
                  : () => move(1),
              child: const Text('Next cell'),
            ),
          ],
        ),
      ],
    );
    final manual = cell?.manual;
    final needsReview =
        laser != null && laser.resultMm < 0 && cell?.negativeVerified != true;
    Widget valuePanel(String label, double? mm, {bool editable = false}) =>
        Material(
          color: editable ? colors.surface : instrumentInk,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: editable ? colors.outlineVariant : instrumentInk,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: editable && !controlsLocked ? recordManual : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: t.textTheme.labelMedium?.copyWith(
                      color: editable ? colors.primary : instrumentMint,
                    ),
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      mm == null ? '—' : distanceText(mm, unit),
                      style: numericStyle.copyWith(
                        fontSize: 23,
                        color: editable ? colors.onSurface : Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
    final readings = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: valuePanel(
                laser?.offsetMillimeters == null
                    ? 'Device · raw'
                    : 'Device · clearance',
                laser?.resultMm,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: valuePanel('Enter manual reading', manual, editable: true),
            ),
          ],
        ),
        if (laser != null)
          Padding(
            padding: const EdgeInsets.only(top: 7),
            child: Text(
              [
                'Raw ${distanceText(laser.rawMeters * 1000, unit)}',
                if (laser.correctedMm != null)
                  'Corrected ${distanceText(laser.correctedMm, unit)}',
                if (laser.offsetMillimeters != null)
                  'Offset ${distanceText(laser.offsetMillimeters, unit)}'
                else
                  'No offset at capture',
              ].join('  ·  '),
              style: t.textTheme.bodySmall,
            ),
          ),
        if (delta != null)
          Text(
            'Device − manual   ${delta > 0 ? "+" : ""}${distanceText(delta, unit)}',
            style: t.textTheme.titleSmall,
          ),
        if (needsReview)
          Text(
            'Negative clearance · review before use',
            style: TextStyle(color: colors.error),
          ),
        if (cell?.negativeVerified == true)
          const Text('Verified negative clearance'),
        Row(
          children: [
            Expanded(
              child: Text(
                'Auto-advance after measurement',
                style: t.textTheme.bodyMedium,
              ),
            ),
            Switch(
              value: autoAdvance,
              onChanged: controlsLocked || changingPreference
                  ? null
                  : setAutoAdvance,
            ),
          ],
        ),
        if (preferenceFailed)
          Text(
            'Could not load or save auto-advance. Check the switch and try again.',
            style: TextStyle(color: colors.error),
          ),
      ],
    );
    final wide =
        MediaQuery.sizeOf(context).width >= 640 &&
        MediaQuery.sizeOf(context).height < 500;
    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            if (wide || MediaQuery.textScalerOf(context).scale(14) > 17)
              IconButton(
                tooltip: 'Inspections',
                onPressed: controlsLocked
                    ? null
                    : () => setState(() => selected = null),
                icon: const Icon(Icons.arrow_back),
              )
            else
              TextButton.icon(
                onPressed: controlsLocked
                    ? null
                    : () => setState(() => selected = null),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: const Text('Inspections'),
              ),
            if (wide)
              Expanded(child: Text(s['name'], style: t.textTheme.titleMedium))
            else
              const Spacer(),
            PopupMenuButton<String>(
              tooltip: 'Inspection settings',
              enabled: !controlsLocked,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit inspection details'),
                ),
                PopupMenuItem(
                  value: 'template',
                  child: Text('Save setup as template'),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete inspection'),
                ),
              ],
              onSelected: (v) async {
                if (v == 'delete') {
                  await deleteInspection(selected!);
                } else if (v == 'template') {
                  await saveTemplate(s);
                } else {
                  final result = await names(s, editing: true);
                  if (result != null && mounted)
                    await updateSession({
                      'name': result['Inspection name'],
                      'project': result['Project'],
                      'machine': result['Machine'],
                    });
                }
              },
            ),
            IconButton(
              onPressed: () => report(s),
              tooltip: 'View report',
              icon: const Icon(Icons.description_outlined),
            ),
          ],
        ),
        if (!wide) Text(s['name'], style: t.textTheme.headlineMedium),
        if (inspectionIdentity(s).isNotEmpty)
          Text(inspectionIdentity(s), style: t.textTheme.bodySmall),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: LinearProgressIndicator(
                value: summary.measured / summary.total,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              flex: 2,
              child: Text(
                '${summary.measured} of ${summary.total} cells recorded',
                style: t.textTheme.labelMedium,
                textAlign: TextAlign.end,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: DropdownButtonHideUnderline(
                child: DropdownButton<int>(
                  isExpanded: true,
                  value: blade,
                  selectedItemBuilder: (context) => [
                    for (var i = 1; i <= blades; i++)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Blade $i'),
                        ),
                      ),
                  ],
                  items: [
                    for (var i = 1; i <= blades; i++)
                      DropdownMenuItem(value: i, child: Text('Blade $i')),
                  ],
                  onChanged: controlsLocked
                      ? null
                      : (i) => selectCell(i!, position),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 100,
              child: DropdownButtonFormField<String>(
                key: ValueKey(unit),
                initialValue: unit,
                selectedItemBuilder: (context) => [
                  for (final u in inspectionUnits.keys)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FittedBox(fit: BoxFit.scaleDown, child: Text(u)),
                    ),
                ],
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Unit',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 12,
                  ),
                ),
                items: [
                  for (final u in inspectionUnits.keys)
                    DropdownMenuItem(value: u, child: Text(u)),
                ],
                onChanged: controlsLocked
                    ? null
                    : (u) async {
                        if (u != null) await updateSession({'unit': u});
                      },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: InkWell(
                onTap: controlsLocked ? null : () => setOffset(s),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        'Inspection offset',
                        style: t.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                      Text(
                        s['offsetMm'] == null
                            ? 'Raw distance · no offset'
                            : '${distanceText(s['offsetMm'], offsetUnit(s))} for new captures',
                        style: t.textTheme.bodySmall,
                        textAlign: TextAlign.end,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!wide) header,
        LayoutBuilder(
          builder: (_, box) => box.maxWidth >= 570
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: box.maxWidth * .44, child: diagram),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(children: [if (wide) header, readings]),
                    ),
                  ],
                )
              : Column(children: [if (wide) header, diagram, readings]),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Attempts: ${current.length}',
                style: t.textTheme.titleSmall,
              ),
            ),
            TextButton.icon(
              onPressed: controlsLocked ? null : () => renamePosition(s),
              icon: const Icon(Icons.edit_outlined, size: 17),
              label: const Text('Edit position'),
            ),
          ],
        ),
        if (current.isEmpty) const Text('Ready for your first reading'),
        for (final r in current.take(attemptLimit)) readingCard(r),
        if (current.length > attemptLimit)
          TextButton(
            onPressed: () => setState(() => attemptLimit += 20),
            child: const Text('Show more readings'),
          ),
        if (summary.complete)
          FilledButton.tonalIcon(
            onPressed: () => report(s),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Open completed report'),
          ),
      ],
    );
    final tool = widget.tool;
    final failed = pendingAttempt != null && !writing && !savingCapture;
    final message = failed
        ? 'Inspection save failed. Reading queued.'
        : tool.assignmentPaused
        ? 'Capture stopped · use the app or reconnect to resume assignment'
        : writing || pendingAttempt != null
        ? 'Saving…'
        : captureStatus.isNotEmpty
        ? captureStatus
        : tool.canPressMeasure
        ? 'Ready · Blade $blade / P$position'
        : tool.status;
    return scrollBody(
      body,
      bar: MeasureBar(
        ready: tool.canPressMeasure && !tool.bluetoothOff,
        busy: capturing,
        locked: controlsLocked || tool.busy || changingPreference,
        measure: capture,
        connect: widget.onConnect,
        message: message,
        cancel: capturing ? cancelCapture : null,
        retry: failed ? saveCapture : null,
      ),
    );
  }

  Widget scrollBody(Widget body, {Widget? bar}) => LayoutBuilder(
    builder: (context, box) {
      final content = Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
        child: body,
      );
      if (!box.hasBoundedHeight) return Column(children: [content, ?bar]);
      return Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              key: ValueKey(selected),
              child: content,
            ),
          ),
          ?bar,
        ],
      );
    },
  );
}
