import 'dart:math' as math;

import 'library_snapshot.dart';

enum RecapCalendarPeriod { week, month, year }

/// Civil local dates represented at UTC midnight for calendar arithmetic.
/// The UTC representation is only an ordinal, NOT a real capture timestamp.
/// This avoids 23/25-hour DST days changing the number of dates in a range.
DateTime _civilDate(DateTime instant) {
  final local = instant.toLocal();
  return DateTime.utc(local.year, local.month, local.day);
}

class RecapCompletedWindow {
  const RecapCompletedWindow(this.start, this.endExclusive);

  final DateTime start;
  final DateTime endExclusive;

  int get dayCount => endExclusive.difference(start).inDays;
  DateTime get lastDate => endExclusive.subtract(const Duration(days: 1));

  bool contains(DateTime timestamp) {
    final date = _civilDate(timestamp);
    return !date.isBefore(start) && date.isBefore(endExclusive);
  }
}

class RecapCompletedWindows {
  const RecapCompletedWindows(this.current, this.previous);
  final RecapCompletedWindow current;
  final RecapCompletedWindow previous;
}

/// Equal prefixes of completed civil dates, excluding the current local date.
/// The shorter previous month (or year) caps both prefixes.
RecapCompletedWindows? recapCompletedWindows(
  RecapCalendarPeriod period,
  DateTime now,
) {
  final today = _civilDate(now);
  final start = switch (period) {
    RecapCalendarPeriod.week => today.subtract(
      Duration(days: today.weekday - DateTime.monday),
    ),
    RecapCalendarPeriod.month => DateTime.utc(today.year, today.month),
    RecapCalendarPeriod.year => DateTime.utc(today.year),
  };
  final previousStart = switch (period) {
    RecapCalendarPeriod.week => start.subtract(const Duration(days: 7)),
    RecapCalendarPeriod.month => DateTime.utc(start.year, start.month - 1),
    RecapCalendarPeriod.year => DateTime.utc(start.year - 1),
  };
  final days = math.min(
    today.difference(start).inDays,
    start.difference(previousStart).inDays,
  );
  if (days == 0) return null;
  final length = Duration(days: days);
  return RecapCompletedWindows(
    RecapCompletedWindow(start, start.add(length)),
    RecapCompletedWindow(previousStart, previousStart.add(length)),
  );
}

class RecapCompletedComparison {
  const RecapCompletedComparison({
    required this.windows,
    required this.currentPlays,
    required this.previousPlays,
  });

  final RecapCompletedWindows windows;
  final int currentPlays;
  final int previousPlays;
  int get difference => currentPlays - previousPlays;
}

typedef _Measurement = ({DailyLibrarySnapshot first, int plays});

/// A comparison needs measured endpoints on the first and last completed
/// local dates in *both* matching prefixes. It compares observed counter
/// increases, not actual playback dates or complete midnight-to-midnight
/// playback totals. A boundary-straddling interval is never attributed to the
/// current period. Missing details, changes of filter, missing track IDs or
/// decreases cannot establish an observed zero.
RecapCompletedComparison? completedRecapComparison({
  required SnapshotHistory history,
  required RecapCalendarPeriod period,
  required DateTime now,
}) {
  final windows = recapCompletedWindows(period, now);
  if (windows == null) return null;
  final current = _measure(history.snapshots, windows.current);
  final previous = _measure(history.snapshots, windows.previous);
  if (current == null ||
      previous == null ||
      !current.first.hasCompatibleFilterProfileWith(previous.first)) {
    return null;
  }
  return RecapCompletedComparison(
    windows: windows,
    currentPlays: current.plays,
    previousPlays: previous.plays,
  );
}

_Measurement? _measure(
  List<DailyLibrarySnapshot> snapshots,
  RecapCompletedWindow window,
) {
  final inside =
      snapshots
          .where((snapshot) => window.contains(snapshot.capturedAt))
          .toList()
        ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
  if (inside.length < 2 ||
      _civilDate(inside.first.capturedAt) != window.start ||
      _civilDate(inside.last.capturedAt) != window.lastDate) {
    return null;
  }
  final first = inside.first;
  final last = inside.last;
  if (!last.capturedAt.isAfter(first.capturedAt)) return null;

  // A counter reset can be hidden by a later increase. Inspect every
  // available intermediate observation, not just the two endpoint values.
  // Preserve SnapshotDelta's replica/duplicate policy for the actual total.
  Map<String, int>? previous;
  for (final snapshot in inside) {
    if (!first.hasCompatibleFilterProfileWith(snapshot)) return null;
    final counters = <String, int>{};
    for (final track in snapshot.tracks) {
      if (track.id.isEmpty || track.playCount < 0) return null;
      final old = counters[track.id];
      if (old == null || track.playCount > old) {
        counters[track.id] = track.playCount;
      }
    }
    if (counters.isEmpty) return null;
    if (previous != null &&
        (previous.length != counters.length ||
            previous.entries.any(
              (entry) =>
                  !counters.containsKey(entry.key) ||
                  counters[entry.key]! < entry.value,
            ))) {
      return null;
    }
    previous = counters;
  }

  final delta = SnapshotDelta.compare(
    previous: first,
    current: last,
    includeTrackDeltas: false,
  );
  return delta == null ? null : (first: first, plays: delta.totalPlayDelta);
}
