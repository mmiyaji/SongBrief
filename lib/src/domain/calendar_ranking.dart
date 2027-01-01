import 'library_snapshot.dart';
import 'library_track.dart';
import 'supplemental_listening_history.dart';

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

/// Count observed changes between two endpoints within the selected calendar
/// period and independently confirmed playback dates as a conservative lower
/// bound. A boundary-crossing counter interval is deliberately unknown:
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
    this.datedEvidenceCount = 0,
  });

  final List<TrackCounterDelta> trackDeltas;
  final int validIntervals;
  final int excludedIntervals;
  final int partialIntervals;
  final DateTime? coverageStart;
  final DateTime? coverageEnd;
  final int observationCount;
  final int? totalPlayDelta;
  final int datedEvidenceCount;

  factory CalendarRankingResult.fromHistory(
    CalendarPeriod period,
    SnapshotHistory history, {
    String? activeFilterSignature,
    bool allowLegacyUnfiltered = false,
    List<LibraryTrack> nativeTracks = const [],
    List<SupplementalListeningEvent> datedEvents = const [],
    DateTime? now,
  }) {
    final limit = now ?? DateTime.now();
    final start = period.start;
    final end = period.endExclusive;
    bool contains(DateTime date) => !date.isBefore(start) && date.isBefore(end);
    final byDay = <String, DailyLibrarySnapshot>{};
    for (final observation in history.snapshots) {
      if (observation.capturedAt.isAfter(limit)) continue;
      final key = snapshotDateKey(observation.capturedAt);
      final earlier = byDay[key];
      if (earlier == null ||
          observation.capturedAt.isAfter(earlier.capturedAt)) {
        byDay[key] = observation;
      }
    }
    final snapshots = byDay.values.toList()
      ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
    var totals = <String, TrackCounterDelta>{};
    final counterDates = <String, DateTime>{};
    final aliases = _CalendarSongAliases();
    var valid = 0;
    var excluded = 0;
    var partial = 0;
    var total = 0;
    DateTime? first;
    DateTime? last;
    final expectedFilter = activeFilterSignature?.trim();
    bool matchesFilter(DailyLibrarySnapshot snapshot) =>
        expectedFilter == null ||
        (snapshot.filterSignature?.trim() ?? '') == expectedFilter ||
        (allowLegacyUnfiltered &&
            (snapshot.filterSignature?.trim() ?? '').isEmpty);
    for (var i = 1; i < snapshots.length; i++) {
      final previous = snapshots[i - 1];
      final current = snapshots[i];
      if (!previous.capturedAt.isBefore(end) ||
          current.capturedAt.isBefore(start)) {
        continue;
      }
      final inside =
          contains(previous.capturedAt) && contains(current.capturedAt);
      final compatible =
          previous.hasCompatibleFilterProfileWith(current) &&
          matchesFilter(current);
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
        final key = aliases.key(
          gain.id,
          gain.title,
          gain.artist,
          gain.albumTitle,
        );
        totals.update(key, (older) => gain.merge(older), ifAbsent: () => gain);
        counterDates[key] = current.capturedAt;
      }
    }
    // An exact last-play date establishes one play, never the cumulative
    // counter increase. Repeated snapshots and iCloud replicas may report
    // the same Apple Music date, so deduplicate by song and epoch second.
    // Compare independent sources by maximum per song, rather than summing
    // them: delayed counter sync can otherwise count one play twice.
    var exact = <String, Set<int>>{};
    var exactTracks = <String, (TrackCounterDelta, DateTime)>{};
    void addExact(
      String id,
      String title,
      String artist,
      String album,
      String? albumArtist,
      DateTime? at,
      DateTime observedAt,
    ) {
      if (id.trim().isEmpty) return;
      final key = aliases.key(id, title, artist, album);
      if (at == null ||
          !contains(at) ||
          at.isAfter(observedAt) ||
          at.isAfter(limit)) {
        return;
      }
      final seconds = at.millisecondsSinceEpoch ~/ 1000;
      if (!exact.putIfAbsent(key, () => <int>{}).add(seconds)) return;
      final previous = exactTracks[key];
      if (previous != null && previous.$2.isAfter(observedAt)) return;
      exactTracks[key] = (
        TrackCounterDelta(
          id: id,
          title: title,
          artist: artist,
          albumTitle: album,
          albumArtist: albumArtist,
          playDelta: 1,
          skipDelta: 0,
          listeningSecondsDelta: 0,
        ),
        observedAt,
      );
    }

    for (final snapshot in history.snapshots) {
      if (snapshot.capturedAt.isAfter(limit) || !matchesFilter(snapshot)) {
        continue;
      }
      for (final track in snapshot.tracks) {
        if (track.playCount < 0) continue;
        addExact(
          track.id,
          track.title,
          track.artist,
          track.albumTitle,
          track.albumArtist,
          track.lastPlayedAt,
          snapshot.capturedAt,
        );
      }
    }
    for (final track in nativeTracks) {
      if (track.playCount < 0 || track.lastPlayedAtIsObservation) continue;
      addExact(
        track.id,
        track.title,
        track.artist,
        track.albumTitle,
        track.albumArtist,
        track.lastPlayedAt,
        limit,
      );
    }
    for (final event in datedEvents) {
      if (event.isObservation) continue;
      final track = event.track;
      addExact(
        track.id,
        track.title,
        track.artist,
        track.albumTitle,
        track.albumArtist,
        event.playedAt,
        limit,
      );
    }
    // A later snapshot can link a renamed ID to another mirrored ID whose
    // counter was the representative earlier. Collapse all prior buckets only
    // after aliases are known, then compare counters with unique dates.
    if (aliases.hasMerged) {
      final mergedTotals = <String, TrackCounterDelta>{};
      final mergedDates = <String, DateTime>{};
      for (final entry in totals.entries) {
        final key = aliases.root(entry.key);
        final at = counterDates[entry.key]!;
        final previous = mergedTotals[key];
        if (previous == null || !at.isBefore(mergedDates[key]!)) {
          mergedTotals[key] = previous == null
              ? entry.value
              : entry.value.merge(previous);
          mergedDates[key] = at;
        } else {
          mergedTotals[key] = previous.merge(entry.value);
        }
      }
      totals = mergedTotals;
      final mergedExact = <String, Set<int>>{};
      final mergedTracks = <String, (TrackCounterDelta, DateTime)>{};
      for (final entry in exact.entries) {
        final key = aliases.root(entry.key);
        mergedExact.putIfAbsent(key, () => <int>{}).addAll(entry.value);
        final track = exactTracks[entry.key]!;
        final previous = mergedTracks[key];
        if (previous == null || !track.$2.isBefore(previous.$2)) {
          mergedTracks[key] = track;
        }
      }
      exact = mergedExact;
      exactTracks = mergedTracks;
    }
    var datedCount = 0;
    for (final entry in exact.entries) {
      final count = entry.value.length;
      datedCount += count;
      final prior = totals[entry.key];
      final growth = count - (prior?.playDelta ?? 0);
      if (growth <= 0) continue;
      final track = exactTracks[entry.key]!.$1;
      final additional = TrackCounterDelta(
        id: track.id,
        title: track.title,
        artist: track.artist,
        albumTitle: track.albumTitle,
        albumArtist: track.albumArtist,
        playDelta: growth,
        skipDelta: 0,
        listeningSecondsDelta: 0,
      );
      totals[entry.key] = prior == null ? additional : prior.merge(additional);
      total += growth;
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
      observationCount: snapshots.where((s) => contains(s.capturedAt)).length,
      totalPlayDelta: valid == 0 && datedCount == 0 ? null : total,
      datedEvidenceCount: datedCount,
    );
  }
}

bool isStableCalendarTrackId(String id) {
  final key = id.trim().toLowerCase();
  return key.isNotEmpty &&
      !isWeakNowPlayingHistoryId(key) &&
      !key.startsWith('synthetic:') &&
      !key.startsWith('unknown:') &&
      key != 'unknown' &&
      key != '0';
}

// Native persistent IDs are stable across metadata edits. Other devices may
// report different IDs for the same complete title/artist/album identity.
class _CalendarSongAliases {
  final _byId = <String, (String, String, String, String)>{};
  final _parent = <String, String>{};
  bool get hasMerged => _parent.isNotEmpty;

  String root(String key) {
    final parent = _parent[key];
    if (parent == null) return key;
    final canonical = root(parent);
    if (canonical != parent) _parent[key] = canonical;
    return canonical;
  }

  String key(String id, String title, String artist, String album) {
    // Synthetic now-playing IDs omit the release. Never use such an ID to
    // bind two different albums (or unknown identities) together.
    if (!isStableCalendarTrackId(id)) {
      return root(_songKey(title, artist, album));
    }
    final prior = _byId[id];
    // Most snapshots repeat identical metadata. Avoid normalization/allocation
    // on every row, but observe edits even when the play date did not change.
    if (prior != null &&
        prior.$1 == title &&
        prior.$2 == artist &&
        prior.$3 == album) {
      return root(prior.$4);
    }
    final metadata =
        title.trim().isEmpty || artist.trim().isEmpty || album.trim().isEmpty
        ? 'id:$id'
        : _songKey(title, artist, album);
    var canonical = root(metadata);
    if (prior != null) {
      final previous = root(prior.$4);
      if (previous != canonical) {
        _parent[canonical] = previous;
        canonical = previous;
      }
    }
    _byId[id] = (title, artist, album, canonical);
    return canonical;
  }
}

String _songKey(String title, String artist, String album) =>
    [title, artist, album]
        .map(
          (part) => part.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' '),
        )
        .join('\u{1f}');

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
