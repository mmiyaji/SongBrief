import 'library_snapshot.dart';

enum CalendarRankingUnit { month, year }

/// Wall-calendar boundaries, not elapsed 24-hour periods.
class CalendarPeriod {
  CalendarPeriod.month(DateTime date)
    : unit = CalendarRankingUnit.month,
      start = DateTime(date.toLocal().year, date.toLocal().month);
  CalendarPeriod.year(DateTime date)
    : unit = CalendarRankingUnit.year,
      start = DateTime(date.toLocal().year);

  final CalendarRankingUnit unit;
  final DateTime start;

  DateTime get endExclusive => shift(1).start;
  CalendarPeriod shift(int amount) => unit == CalendarRankingUnit.month
      ? CalendarPeriod.month(DateTime(start.year, start.month + amount))
      : CalendarPeriod.year(DateTime(start.year + amount));

  bool contains(DateTime time) =>
      !time.isBefore(start) && time.isBefore(endExclusive);
  bool isCurrent(DateTime now) => contains(now);

  @override
  bool operator ==(Object other) =>
      other is CalendarPeriod && unit == other.unit && start == other.start;

  @override
  int get hashCode => Object.hash(unit, start);
}

/// Add only observed changes between two endpoints within the selected
/// calendar period. A boundary-crossing interval is deliberately unknown:
/// a cumulative counter does not encode the date(s) of its increments.
class CalendarRankingResult {
  const CalendarRankingResult({
    required this.trackDeltas,
    required this.validIntervals,
    required this.excludedIntervals,
    required this.partialIntervals,
    required this.coverageStart,
    required this.coverageEnd,
    required this.observationCount,
    required this.totalPlayDelta,
  });

  final List<TrackCounterDelta> trackDeltas;
  final int validIntervals;
  final int excludedIntervals;
  final int partialIntervals;
  final DateTime? coverageStart;
  final DateTime? coverageEnd;
  final int observationCount;
  final int? totalPlayDelta;

  factory CalendarRankingResult.fromHistory(
    CalendarPeriod period,
    SnapshotHistory history, {
    String? activeFilterSignature,
    bool allowLegacyUnfiltered = false,
  }) {
    final byDay = <String, DailyLibrarySnapshot>{};
    for (final observation in history.snapshots) {
      final key = snapshotDateKey(observation.capturedAt);
      final earlier = byDay[key];
      if (earlier == null ||
          observation.capturedAt.isAfter(earlier.capturedAt)) {
        byDay[key] = observation;
      }
    }
    final snapshots = byDay.values.toList()
      ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    final totals = <String, TrackCounterDelta>{};
    var valid = 0;
    var excluded = 0;
    var partial = 0;
    var total = 0;
    DateTime? first;
    DateTime? last;
    final expectedFilter = activeFilterSignature?.trim();
    for (var i = 1; i < snapshots.length; i++) {
      final previous = snapshots[i - 1];
      final current = snapshots[i];
      if (!previous.capturedAt.isBefore(period.endExclusive) ||
          current.capturedAt.isBefore(period.start)) {
        continue;
      }
      final inside =
          period.contains(previous.capturedAt) &&
          period.contains(current.capturedAt);
      final compatible =
          previous.hasCompatibleFilterProfileWith(current) &&
          (expectedFilter == null ||
              (current.filterSignature?.trim() ?? '') == expectedFilter ||
              (allowLegacyUnfiltered &&
                  (current.filterSignature?.trim() ?? '').isEmpty));
      if (!inside || !compatible || _hasCounterReset(previous, current)) {
        excluded++;
        continue;
      }
      final membershipChanged = _membershipChanged(previous, current);
      final delta = SnapshotDelta.compare(previous: previous, current: current);
      if (delta == null || (membershipChanged && delta.totalPlayDelta == 0)) {
        excluded++;
        continue;
      }
      valid++;
      if (membershipChanged) partial++;
      total += delta.totalPlayDelta;
      first ??= previous.capturedAt;
      last = current.capturedAt;
      for (final gain in delta.trackDeltas) {
        if (gain.playDelta <= 0) continue;
        final key = [gain.title, gain.artist, gain.albumTitle]
            .map(
              (part) =>
                  part.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
            )
            .join('\u{1f}');
        totals.update(key, (older) => gain.merge(older), ifAbsent: () => gain);
      }
    }
    final gains = totals.values.toList()
      ..sort((a, b) {
        final plays = b.playDelta.compareTo(a.playDelta);
        return plays == 0 ? a.title.compareTo(b.title) : plays;
      });
    return CalendarRankingResult(
      trackDeltas: List.unmodifiable(gains),
      validIntervals: valid,
      excludedIntervals: excluded,
      partialIntervals: partial,
      coverageStart: first,
      coverageEnd: last,
      observationCount: snapshots
          .where((s) => period.contains(s.capturedAt))
          .length,
      totalPlayDelta: valid == 0 ? null : total,
    );
  }
}

// SnapshotDelta intentionally clamps decreases for lifetime trend views.
// Here a decrease is insufficient evidence for zero actual period plays.
bool _hasCounterReset(
  DailyLibrarySnapshot previous,
  DailyLibrarySnapshot current,
) {
  bool invalid(TrackCounterSnapshot track) =>
      track.id.trim().isEmpty || track.playCount < 0;
  if (previous.tracks.any(invalid) || current.tracks.any(invalid)) return true;
  final counters = <String, int>{
    for (final track in previous.tracks) track.id: track.playCount,
  };
  return current.tracks.any((track) {
    final old = counters[track.id];
    return old != null && track.playCount < old;
  });
}

bool _membershipChanged(
  DailyLibrarySnapshot previous,
  DailyLibrarySnapshot current,
) {
  final earlier = previous.tracks.map((track) => track.id).toSet();
  final later = current.tracks.map((track) => track.id).toSet();
  return earlier.length != later.length || !later.containsAll(earlier);
}

/// Includes the nearest neighbor on either side plus a two-day timezone
/// tolerance (native filenames were recorded in the source device calendar).
List<String> calendarPeriodDateKeys(
  Iterable<String> keys,
  CalendarPeriod period,
) {
  final start = snapshotDateKey(
    DateTime(period.start.year, period.start.month, period.start.day - 2),
  );
  final end = period.endExclusive;
  final endKey = snapshotDateKey(DateTime(end.year, end.month, end.day + 2));
  final sorted = keys.toSet().toList()..sort();
  final first = sorted.indexWhere((key) => key.compareTo(start) >= 0);
  final lo = first < 0 ? sorted.length : first;
  final next = sorted.indexWhere((key) => key.compareTo(endKey) >= 0);
  final hi = next < 0 ? sorted.length : next;
  return sorted.sublist(lo > 0 ? lo - 1 : lo, hi < sorted.length ? hi + 1 : hi);
}

SnapshotHistory calendarPeriodHistory(
  SnapshotHistory history,
  CalendarPeriod period,
) {
  final keys = calendarPeriodDateKeys(
    history.snapshots.map((s) => s.dateKey),
    period,
  ).toSet();
  return SnapshotHistory(
    snapshots: List.unmodifiable(
      history.snapshots.where((s) => keys.contains(s.dateKey)),
    ),
  );
}

/// Strict decoding for period evidence only. The legacy summary reader is
/// deliberately tolerant; a missing timestamp or counter cannot be treated
/// as today's observation or a zero for calendar ranking.
DailyLibrarySnapshot decodeCalendarPeriodSnapshot(Map<String, Object?> json) {
  final key = json['dateKey'];
  final time = json['capturedAtMillis'];
  final tracks = json['tracks'];
  bool unsignedInteger(Object? value) =>
      value is int && value >= 0 ||
      value is double &&
          value.isFinite &&
          value >= 0 &&
          value == value.truncateToDouble();
  if (key is! String ||
      !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(key) ||
      !unsignedInteger(time) ||
      (time as num) <= 0 ||
      tracks is! List) {
    throw const FormatException('Invalid calendar snapshot evidence');
  }
  final parts = key.split('-').map(int.parse).toList();
  final date = DateTime(parts[0], parts[1], parts[2]);
  if (snapshotDateKey(date) != key) {
    throw const FormatException('Invalid calendar snapshot date');
  }
  // Reject unsupported DateTime values instead of falling back to DateTime.now.
  try {
    final capturedAt = DateTime.fromMillisecondsSinceEpoch(time.toInt())
        .toLocal();
    final capturedDay = DateTime.utc(
      capturedAt.year,
      capturedAt.month,
      capturedAt.day,
    );
    final namedDay = DateTime.utc(date.year, date.month, date.day);
    // Allow the source device's calendar (dateline), but not an unrelated
    // timestamp hidden behind a syntactically valid date filename.
    if (capturedDay.difference(namedDay).inDays.abs() > 2) {
      throw const FormatException('Calendar snapshot date/timestamp mismatch');
    }
  } on Object {
    throw const FormatException('Invalid calendar snapshot timestamp');
  }
  for (final raw in tracks) {
    if (raw is! Map ||
        raw['id'] is! String ||
        (raw['id'] as String).trim().isEmpty ||
        !unsignedInteger(raw['playCount'])) {
      throw const FormatException('Invalid calendar snapshot track counter');
    }
  }
  return DailyLibrarySnapshot.fromJson(json);
}
