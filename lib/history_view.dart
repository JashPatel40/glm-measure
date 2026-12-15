import 'package:flutter/material.dart';
import 'measurement_history.dart';
import 'inspection_units.dart';
import 'reading_editor.dart';

class HistoryView extends StatefulWidget {
  const HistoryView({
    super.key,
    required this.measurements,
    required this.dates,
    required this.onDatesChanged,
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
  final DateTimeRange? dates;
  final ValueChanged<DateTimeRange?> onDatesChanged;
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
  bool isExpanded(DateTime date, DateTime firstVisible) =>
      expandedDates[date] ?? date == firstVisible;

  Future<void> chooseDates(String choice) async {
    final today = DateUtils.dateOnly(DateTime.now());
    final current = widget.dates;
    final dates = groupedHistory.keys;
    final earliest = dates.isEmpty ? today : dates.last;
    final latest = dates.isEmpty ? today : dates.first;
    final first = [
      DateTime(today.year - 100),
      earliest,
      ?current?.start,
    ].reduce((a, b) => a.isBefore(b) ? a : b);
    final last = [
      today,
      latest,
      ?current?.end,
    ].reduce((a, b) => a.isAfter(b) ? a : b);
    DateTimeRange? result;
    if (choice == 'range') {
      result = await showDateRangePicker(
        context: context,
        firstDate: first,
        lastDate: last,
        initialDateRange: current,
        saveText: 'Apply',
      );
    } else {
      final day = choice == 'today'
          ? today
          : await showDatePicker(
              context: context,
              firstDate: first,
              lastDate: last,
              initialDate: current?.start ?? latest,
              confirmText: 'Apply',
            );
      if (day != null) result = DateTimeRange(start: day, end: day);
    }
    if (mounted && result != null && result != widget.dates) {
      widget.onDatesChanged(result);
    }
  }

  Widget toolbar(BuildContext context) {
    final theme = Theme.of(context);
    final dates = widget.dates;
    final format = MaterialLocalizations.of(context).formatShortDate;
    final label = dates == null
        ? 'Filter by date'
        : dates.start == dates.end
        ? format(dates.start)
        : '${format(dates.start)} – ${format(dates.end)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Text('History', style: theme.textTheme.headlineMedium),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: PopupMenuButton<String>(
                  tooltip: 'Filter by date',
                  onSelected: chooseDates,
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'today', child: Text('Today')),
                    PopupMenuItem(value: 'day', child: Text('Single date')),
                    PopupMenuItem(value: 'range', child: Text('Date range')),
                  ],
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.calendar_month_outlined,
                          size: 20,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            label,
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (dates != null)
                IconButton(
                  tooltip: 'Clear date filter',
                  onPressed: () => widget.onDatesChanged(null),
                  icon: const Icon(Icons.close, size: 20),
                ),
            ],
          ),
        ],
      ),
    );
  }

  List<({DateTime date, SavedMeasurement? reading})>? cachedRows;
  List<({DateTime date, SavedMeasurement? reading})> buildRows() {
    final rows = <({DateTime date, SavedMeasurement? reading})>[];
    for (final group in groupedHistory.entries) {
      final dates = widget.dates;
      if (dates != null &&
          (group.key.isBefore(dates.start) || group.key.isAfter(dates.end))) {
        continue;
      }
      rows.add((date: group.key, reading: null));
      if (isExpanded(group.key, rows.first.date)) {
        for (final reading in group.value) {
          rows.add((date: group.key, reading: reading));
        }
      }
    }
    return rows;
  }

  List<SavedMeasurement>? groupedHistorySource;
  DateTimeRange? activeDates;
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
    final dates = widget.dates;
    if (!identical(groupedHistorySource, measurements)) {
      groupedHistorySource = measurements;
      groupedHistory = historyByDate(measurements);
      cachedRows = null;
    }
    if (activeDates != dates) {
      expandedDates.clear();
      activeDates = dates;
      cachedRows = null;
    }
    final rows = cachedRows ??= buildRows();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toolbar(context),
        Expanded(
          child: ListView.builder(
            key: PageStorageKey(('history', dates)),
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            itemCount: loadingHistory || historyError ? 1 : rows.length + 1,
            itemBuilder: (context, index) {
              if (index == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                    else if (dates != null && rows.isEmpty)
                      const ListTile(
                        leading: Icon(Icons.event_busy_outlined),
                        title: Text('No readings for these dates'),
                        subtitle: Text(
                          'Choose another date or clear the filter.',
                        ),
                      )
                    else if (measurements.isEmpty)
                      const ListTile(
                        leading: Icon(Icons.history),
                        title: Text('No saved readings'),
                        subtitle: Text(
                          'New laser readings are saved automatically.',
                        ),
                      ),
                  ],
                );
              }
              final row = rows[index - 1];
              final reading = row.reading;
              if (reading == null) {
                final group = groupedHistory[row.date]!;
                final expanded = isExpanded(row.date, rows.first.date);
                final count = group.where(selectedHistory.contains).length;
                return Card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ListTile(
                        title: Text(
                          localizations.formatFullDate(row.date),
                          style: theme.textTheme.titleMedium,
                        ),
                        subtitle: Text(
                          '${group.length} ${group.length == 1 ? "reading" : "readings"}${count > 0 ? ' · $count selected' : ''}',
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
                        CheckboxListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.only(
                            left: 4,
                            right: 12,
                          ),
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
                        if (count > 0)
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: theme.colorScheme.error,
                                ),
                                onPressed: savingHistory
                                    ? null
                                    : () =>
                                          widget.onDeleteDate(row.date, group),
                                icon: const Icon(Icons.delete_outline),
                                label: const Text('Delete selected'),
                              ),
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
                color: selected ? theme.colorScheme.primaryContainer : null,
                child: ListTile(
                  selected: selected,
                  contentPadding: const EdgeInsets.only(right: 4),
                  horizontalTitleGap: 6,
                  onTap: savingHistory ? null : () => toggleHistory(reading),
                  leading: Checkbox(
                    value: selected,
                    onChanged: savingHistory
                        ? null
                        : (_) => toggleHistory(reading),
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
          ),
        ),
      ],
    );
  }
}
