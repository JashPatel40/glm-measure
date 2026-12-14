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
import 'dart:math' as math;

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
  });
  final File? storageFile;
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
  final queuedCaptures = <({Map<String, dynamic> attempt, int index})>[];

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

  void onToolReading() {
    final tool = widget.tool;
    if (tool.readingRevision == seenReading) return;
    seenReading = tool.readingRevision;
    if (mounted &&
        selected != null &&
        sessions != null &&
        (widget.active || capturing) &&
        tool.lastMeters != null &&
        tool.receivedAt != null &&
        tool.lastDeviceId == tool.device?.deviceId &&
        (capturing ||
            editingOffset ||
            ModalRoute.of(context)?.isCurrent == true)) {
      final s = sessions![selected!];
      widget.onHistoryReading?.call(
        SavedMeasurement(
          savedAt: tool.receivedAt!,
          id: newRecordId(),
          inspectionId: inspectionId(s),
          rawMeters: tool.lastMeters!,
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
        ),
      );
    }
    // Consume every revision, but assign only fresh readings while this inspection
    // is visible. Phone-triggered captures already have their own completion path.
    if (!mounted ||
        !widget.active ||
        capturing ||
        selected == null ||
        sessions == null ||
        ModalRoute.of(context)?.isCurrent == false ||
        (WidgetsBinding.instance.lifecycleState != null &&
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) ||
        !tool.canPressMeasure ||
        tool.lastMeters == null ||
        tool.receivedAt == null ||
        tool.lastDeviceId != tool.device?.deviceId)
      return;
    final index = selected!, s = sessions![index];
    final attempt = <String, dynamic>{
      'id': newRecordId(),
      'blade': blade,
      'position': position,
      'deviceId': tool.lastDeviceId,
      'at': tool.receivedAt!.toUtc().toIso8601String(),
      'laser': SavedMeasurement(
        savedAt: tool.receivedAt!,
        rawMeters: tool.lastMeters!,
        deviceId: tool.lastDeviceId,
        deviceName: tool.device?.name,
        driver: tool.driver.id,
        offsetMillimeters: (s['offsetMm'] as num?)?.toDouble(),
        unit: inspectionUnit(s),
      ).toJson(),
    };
    stageAttempt(s, attempt);
    setState(() {
      if (pendingAttempt == null) {
        pendingAttempt = attempt;
        pendingIndex = index;
      } else {
        queuedCaptures.add((attempt: attempt, index: index));
      }
    });
    saveCapture();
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
        final saved = await persist(rows, index);
        if (!mounted) return;
        setState(() {
          if (saved) {
            if (queuedCaptures.isEmpty) {
              pendingAttempt = null;
              pendingIndex = null;
            } else {
              final next = queuedCaptures.removeAt(0);
              pendingAttempt = next.attempt;
              pendingIndex = next.index;
            }
            captureStatus =
                'Saved to Blade ${attempt['blade']} / ${positionName(s, attempt['position'])}';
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
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save. Please retry.')),
        );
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
    if (mounted) await updateSession({'attempts': rows});
  }

  Widget inspectionCard(Map<String, dynamic> s, int index) {
    final summary = InspectionSummary(s);
    final status = summary.complete ? 'Complete' : 'In progress';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: controlsLocked
            ? null
            : () => setState(() {
                selected = index;
                blade = 1;
                position = 1;
              }),
        child: Padding(
          padding: const EdgeInsets.all(14),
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
    final original = sessions![index];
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
    stageAttempt(original, attempt);
    setState(() {
      pendingAttempt = attempt;
      pendingIndex = index;
    });
    await saveCapture();
  }

  Future<void> capture() async {
    if (controlsLocked) return;
    if (!widget.tool.canPressMeasure) {
      widget.onConnect();
      return;
    }
    final index = selected!, b = blade, p = position;
    final offset = (sessions![index]['offsetMm'] as num?)?.toDouble();
    setState(() {
      capturing = true;
      captureStatus =
          'Measuring Blade $b / ${positionName(sessions![index], p)}…';
    });
    try {
      final r = await widget.tool.requestMeasurement();
      if (!mounted) return;
      setState(() {
        capturing = false;
        pendingIndex = index;
        pendingAttempt = {
          'id': newRecordId(),
          'blade': b,
          'position': p,
          'deviceId': r.deviceId,
          'at': r.at.toUtc().toIso8601String(),
          'laser': SavedMeasurement(
            savedAt: r.at,
            rawMeters: r.meters,
            deviceId: r.deviceId,
            deviceName: widget.tool.device?.name,
            driver: widget.tool.driver.id,
            offsetMillimeters: offset,
            unit: inspectionUnit(sessions![index]),
          ).toJson(),
        };
        captureStatus =
            'Received ${decimalNumber(r.meters * 1000)} mm. Saving…';
      });
      stageAttempt(sessions![index], pendingAttempt!);
      await saveCapture();
    } on MeasurementCancelled {
      if (mounted) setState(() => captureStatus = 'Capture cancelled.');
    } catch (e) {
      if (mounted)
        setState(
          () => captureStatus = e
              .toString()
              .replaceFirst('Bad state: ', '')
              .replaceFirst('TimeoutException: ', ''),
        );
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
    if (selected == null)
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('ANFD inspections', style: t.textTheme.headlineMedium),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: controlsLocked ? null : create,
            icon: const Icon(Icons.add),
            label: const Text('Start inspection'),
          ),
          const SizedBox(height: 16),
          if (sessions!.isEmpty)
            const Text(
              'Choose a setup to capture Bosch readings by blade and position.',
            ),
          for (var i = 0; i < sessions!.length; i++)
            inspectionCard(sessions![i], i),
        ],
      );
    final s = sessions![selected!],
        count = s['positions'] as int,
        blades = s['blades'] as int;
    final attempts = s['attempts'] as List;
    final summary = InspectionSummary(s);
    final cells = summary.cells.entries
        .where((e) => e.value.measured)
        .map((e) => e.key)
        .toSet();
    final current = attempts
        .where((r) => r['blade'] == blade && r['position'] == position)
        .toList()
        .reversed;
    final delta = summary.cells[(blade, position)]?.difference;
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
          style: t.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (r['laser'] != null) ...[
              Text(
                SavedMeasurement.fromJson(r['laser']).offsetMillimeters == null
                    ? 'Raw laser distance'
                    : SavedMeasurement.fromJson(r['laser']).resultMm < 0
                    ? (r['negativeVerifiedAt'] is String
                          ? 'Verified negative clearance'
                          : 'Negative clearance — awaiting verification')
                    : 'Offset-adjusted reading',
              ),
              const SizedBox(height: 4),
              Text(laserCalculation(SavedMeasurement.fromJson(r['laser']))),
              if (isNegative(r) && r['negativeVerifiedAt'] == null)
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: controlsLocked
                ? null
                : () => setState(() => selected = null),
            icon: const Icon(Icons.arrow_back),
            label: const Text('Inspections'),
          ),
        ),
        Row(
          children: [
            Expanded(child: Text(s['name'], style: t.textTheme.headlineMedium)),
            PopupMenuButton<String>(
              tooltip: 'Inspection settings',
              enabled: !controlsLocked,
              itemBuilder: (_) => const [
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Delete inspection'),
                ),
                PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit inspection details'),
                ),
                PopupMenuItem(
                  value: 'template',
                  child: Text('Save setup as template'),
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
        if (inspectionIdentity(s).isNotEmpty) Text(inspectionIdentity(s)),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: cells.length / (blades * count)),
        Text('${cells.length} of ${blades * count} cells recorded'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: inspectionUnit(s),
          decoration: const InputDecoration(
            labelText: 'Inspection unit',
            border: OutlineInputBorder(),
            isDense: true,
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
        Card(
          child: ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Inspection offset'),
            subtitle: Text(
              s['offsetMm'] == null
                  ? 'Raw distance · no offset'
                  : '${distanceText(s['offsetMm'], offsetUnit(s))} for new captures',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: controlsLocked ? null : () => setOffset(s),
          ),
        ),
        DropdownButton<int>(
          value: blade,
          items: [
            for (var i = 1; i <= blades; i++)
              DropdownMenuItem(value: i, child: Text('Blade $i')),
          ],
          onChanged: controlsLocked ? null : (i) => setState(() => blade = i!),
        ),
        if (count <= 12)
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 280),
              child: AspectRatio(
                aspectRatio: 1,
                child: LayoutBuilder(
                  builder: (_, c) {
                    final side = c.maxWidth, r = side / 2 - 26;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Container(
                          width: r * 2,
                          height: r * 2,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: t.colorScheme.outline),
                          ),
                        ),
                        Icon(
                          Icons.adjust,
                          size: 38,
                          color: t.colorScheme.outline,
                        ),
                        for (var i = 1; i <= count; i++)
                          Positioned(
                            left:
                                side / 2 +
                                r * math.sin(2 * math.pi * (i - 1) / count) -
                                24,
                            top:
                                side / 2 -
                                r * math.cos(2 * math.pi * (i - 1) / count) -
                                24,
                            child: SizedBox(
                              width: 48,
                              height: 48,
                              child: Semantics(
                                selected: i == position,
                                label:
                                    '${positionName(s, i)}, ${cells.contains((blade, i)) ? "recorded" : "pending"}',
                                child: Material(
                                  shape: const CircleBorder(),
                                  color: i == position
                                      ? t.colorScheme.primary
                                      : t.colorScheme.secondaryContainer,
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: controlsLocked
                                        ? null
                                        : () {
                                            if (position == i) {
                                              renamePosition(s, i);
                                            } else {
                                              setState(() => position = i);
                                            }
                                          },
                                    onLongPress: controlsLocked
                                        ? null
                                        : () => renamePosition(s, i),
                                    child: Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(3),
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                diagramLabel(s, i),
                                                style: TextStyle(
                                                  color: i == position
                                                      ? t.colorScheme.onPrimary
                                                      : t
                                                            .colorScheme
                                                            .onSecondaryContainer,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              if (cells.contains((blade, i)))
                                                Icon(
                                                  Icons.check,
                                                  size: 12,
                                                  color: i == position
                                                      ? t.colorScheme.onPrimary
                                                      : t
                                                            .colorScheme
                                                            .onSecondaryContainer,
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        if (count > 12)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var i = 1; i <= count; i++)
                ChoiceChip(
                  label: Text(diagramLabel(s, i)),
                  selected: i == position,
                  onSelected: controlsLocked
                      ? null
                      : (_) {
                          if (i == position) {
                            renamePosition(s, i);
                          } else {
                            setState(() => position = i);
                          }
                        },
                ),
            ],
          ),
        DropdownButton<int>(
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
              : (i) => setState(() => position = i!),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            TextButton.icon(
              onPressed: controlsLocked ? null : () => renamePosition(s),
              icon: const Icon(Icons.drive_file_rename_outline),
              label: const Text('Edit position'),
            ),
            if (blades * count > 1)
              TextButton.icon(
                onPressed: controlsLocked
                    ? null
                    : () {
                        final i =
                            ((blade - 1) * count + position) % (blades * count);
                        setState(() {
                          blade = i ~/ count + 1;
                          position = i % count + 1;
                        });
                      },
                icon: const Icon(Icons.arrow_forward),
                label: const Text('Next cell'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text('Attempts: ${current.length}', style: t.textTheme.titleSmall),
        if (current.isNotEmpty)
          readingCard(current.first as Map<String, dynamic>)
        else
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
              'Ready for your first reading',
              textAlign: TextAlign.center,
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: controlsLocked || capturing ? null : capture,
          icon: Icon(
            widget.tool.canPressMeasure ? Icons.straighten : Icons.bluetooth,
          ),
          label: Text(
            widget.tool.canPressMeasure
                ? 'Capture new reading'
                : 'Connect laser measure',
          ),
        ),
        if (capturing)
          Card(
            child: ListTile(
              leading: const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              title: Text(captureStatus),
              trailing: TextButton(
                onPressed: cancelCapture,
                child: const Text('Cancel'),
              ),
            ),
          ),
        if (!capturing &&
            captureStatus.isNotEmpty &&
            !captureStatus.startsWith('Saved to'))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(captureStatus),
          ),
        if (pendingAttempt != null)
          TextButton.icon(
            onPressed: writing ? null : saveCapture,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Retry save'),
          ),
        TextButton.icon(
          onPressed: controlsLocked ? null : recordManual,
          icon: const Icon(Icons.edit_note),
          label: const Text('Enter manual reading'),
        ),
        const SizedBox(height: 16),
        if (current.length > 1)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Past readings (${current.length - 1})',
              style: t.textTheme.titleMedium,
            ),
          ),
        if (delta != null)
          ListTile(
            title: Text(
              '${delta > 0 ? "+" : ""}${distanceText(delta, inspectionUnit(s))}',
            ),
            subtitle: const Text('Latest laser minus manual reference'),
          ),
        for (final r in current.skip(1).take(attemptLimit))
          readingCard(r as Map<String, dynamic>),
        if (current.length > attemptLimit + 1)
          TextButton(
            onPressed: () => setState(() => attemptLimit += 20),
            child: const Text('Show more readings'),
          ),
        if (InspectionSummary(s).complete)
          FilledButton.tonalIcon(
            onPressed: () => report(s),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Open completed report'),
          ),
      ],
    );
  }
}
