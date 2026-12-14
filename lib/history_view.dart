import 'package:flutter/material.dart';
import 'measurement_history.dart';
import 'inspection_units.dart';
import 'reading_editor.dart';

class HistoryView extends StatefulWidget {
  const HistoryView({
    super.key,
    required this.measurements,
    required this.selectedHistory,
    required this.loadingHistory,
    required this.savingHistory,
    required this.historyError,
    required this.writeError,
    required this.pendingCount,
    required this.onRetrySave,
    required this.onRetryLoad,
    required this.onDeleteDate,
    required this.onChange,
  });
  final List<SavedMeasurement> measurements;
  final Set<SavedMeasurement> selectedHistory;
  final bool loadingHistory, savingHistory, historyError, writeError;
  final int pendingCount;
  final VoidCallback onRetrySave, onRetryLoad;
  final void Function(DateTime, List<SavedMeasurement>) onDeleteDate;
  final void Function(SavedMeasurement, String) onChange;
  @override
  State<HistoryView> createState() => _HistoryViewState();
}

class _HistoryViewState extends State<HistoryView> {
  List<SavedMeasurement> get measurements => widget.measurements;
  Set<SavedMeasurement> get selectedHistory => widget.selectedHistory;
  bool get loadingHistory => widget.loadingHistory;
  bool get savingHistory => widget.savingHistory;
  bool get historyError => widget.historyError;
  bool get writeError => widget.writeError;
  String formatReading(double meters, String unit) =>
      distanceNumber(meters * 1000, unit);
  List<({DateTime date, SavedMeasurement? reading})>? cachedRows;
  List<({DateTime date, SavedMeasurement? reading})> buildRows() {
    final rows = <({DateTime date, SavedMeasurement? reading})>[];
    for (final group in groupedHistory.entries) {
      rows.add((date: group.key, reading: null));
      if (expandedDates[group.key] ?? group.key == groupedHistory.keys.first) {
        for (final reading in group.value) {
          rows.add((date: group.key, reading: reading));
        }
      }
    }
    return rows;
  }

  List<SavedMeasurement>? groupedHistorySource;
  Map<DateTime, List<SavedMeasurement>> groupedHistory = {};
  final expandedDates = <DateTime, bool>{};

  void toggleHistory(SavedMeasurement reading) {
    if (savingHistory) return;
    setState(() {
      if (!selectedHistory.add(reading)) selectedHistory.remove(reading);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localizations = MaterialLocalizations.of(context);
    if (!identical(groupedHistorySource, measurements)) {
      groupedHistorySource = measurements;
      groupedHistory = historyByDate(measurements);
      cachedRows = null;
    }
    final rows = cachedRows ??= buildRows();
    return ListView.builder(
      key: const PageStorageKey('history'),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
      itemCount: loadingHistory || historyError ? 1 : rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('History', style: theme.textTheme.headlineMedium),
              const SizedBox(height: 10),
              if (writeError)
                ListTile(
                  title: Text(
                    '${widget.pendingCount} ${widget.pendingCount == 1 ? "reading" : "readings"} waiting to save',
                  ),
                  trailing: TextButton(
                    onPressed: () {
                      widget.onRetrySave();
                    },
                    child: const Text('Retry'),
                  ),
                ),
              if (loadingHistory)
                const LinearProgressIndicator()
              else if (historyError)
                ListTile(
                  title: const Text('History could not be loaded'),
                  trailing: TextButton(
                    onPressed: widget.onRetryLoad,
                    child: const Text('Retry'),
                  ),
                )
              else if (measurements.isEmpty)
                const ListTile(
                  leading: Icon(Icons.history),
                  title: Text('No saved readings'),
                  subtitle: Text('New laser readings are saved automatically.'),
                ),
            ],
          );
        }
        final row = rows[index - 1];
        final reading = row.reading;
        if (reading == null) {
          final group = groupedHistory[row.date]!;
          final expanded =
              expandedDates[row.date] ?? row.date == groupedHistory.keys.first;
          final count = group.where(selectedHistory.contains).length;
          return Card(
            child: Column(
              children: [
                ListTile(
                  title: Text(localizations.formatFullDate(row.date)),
                  subtitle: Text(
                    '${group.length} ${group.length == 1 ? "reading" : "readings"} · $count selected',
                  ),
                  trailing: Icon(
                    expanded ? Icons.expand_less : Icons.expand_more,
                  ),
                  onTap: () => setState(() {
                    expandedDates[row.date] = !expanded;
                    cachedRows = null;
                  }),
                ),
                if (expanded) ...[
                  const Divider(height: 1),
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: count == 0 ? double.infinity : 210,
                          child: CheckboxListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(right: 8),
                            controlAffinity: ListTileControlAffinity.leading,
                            title: const Text('Select all for this date'),
                            value: count == group.length
                                ? true
                                : count == 0
                                ? false
                                : null,
                            tristate: true,
                            onChanged: savingHistory
                                ? null
                                : (_) => setState(() {
                                    if (count == group.length) {
                                      selectedHistory.removeAll(group);
                                    } else {
                                      selectedHistory.addAll(group);
                                    }
                                  }),
                          ),
                        ),
                        if (count > 0)
                          TextButton.icon(
                            onPressed: savingHistory
                                ? null
                                : () => widget.onDeleteDate(row.date, group),
                            icon: const Icon(Icons.delete_outline),
                            label: const Text('Delete selected'),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        }
        final selected = selectedHistory.contains(reading);
        return Card(
          key: ObjectKey(reading),
          color: selected ? theme.colorScheme.secondaryContainer : null,
          child: ListTile(
            selected: selected,
            contentPadding: const EdgeInsets.only(right: 4),
            horizontalTitleGap: 6,
            onTap: savingHistory ? null : () => toggleHistory(reading),
            leading: Checkbox(
              value: selected,
              onChanged: savingHistory ? null : (_) => toggleHistory(reading),
            ),
            trailing: ReadingMenu(
              enabled: !savingHistory,
              onSelected: (action) => widget.onChange(reading, action),
            ),
            title: Text(
              '${formatReading(reading.resultMeters, reading.unit)} ${reading.unit}',
              style: theme.textTheme.titleMedium,
            ),
            subtitle: Text(
              [
                reading.sourceLabel,
                localizations.formatTimeOfDay(
                  TimeOfDay.fromDateTime(reading.savedAt.toLocal()),
                ),
                if (reading.correctedMm != null)
                  'Corrected distance ${decimalNumber(reading.distanceMm)} mm · captured ${decimalNumber(reading.rawMeters * 1000)} mm',
                if (reading.offsetMillimeters case final offsetMm?)
                  'Laser ${formatReading(reading.distanceMm / 1000, reading.unit)} ${reading.unit} · Offset ${formatReading(offsetMm / 1000, 'mm')} mm',
              ].join('\n'),
              style: theme.textTheme.bodySmall,
            ),
          ),
        );
      },
    );
  }
}
