import 'library_snapshot.dart';
import 'library_track.dart';
import 'listening_activity.dart';
import 'supplemental_listening_history.dart';

class SongHistoryInterval {
  const SongHistoryInterval(
    this.start,
    this.end,
    this.undatedPlays,
    this.nativePlays,
  );
  final DateTime start;
  final DateTime end;
  final int undatedPlays;
  final int nativePlays;
}

class SongReplayHistory {
  const SongReplayHistory(
    this.exact,
    this.observed,
    this.intervals, {
    this.ambiguousIntervals = const [],
    this.ledgerExactDates = const {},
  });
  final List<SupplementalListeningEvent> exact;
  final List<SupplementalListeningEvent> observed;
  final List<SongHistoryInterval> intervals;
  final List<(DateTime, DateTime)> ambiguousIntervals;
  final Set<int> ledgerExactDates;

  /// Missing evidence is null, not zero. A zero requires uninterrupted
  /// native zero-count coverage across the entire bucket.
  int? countFor(DateTime start, DateTime end) {
    final count = exact
        .where(
          (event) =>
              !event.playedAt.isBefore(start) && event.playedAt.isBefore(end),
        )
        .length;
    if (count > 0) return count;
    var coveredThrough = start;
    for (final interval in intervals) {
      if (interval.nativePlays != 0 || interval.end.isBefore(coveredThrough)) {
        continue;
      }
      if (interval.start.isAfter(coveredThrough)) return null;
      if (interval.end.isAfter(coveredThrough)) coveredThrough = interval.end;
      if (!coveredThrough.isBefore(end)) return 0;
    }
    return null;
  }
}

bool matchesSongReplayIdentity(LibraryTrack track, LibraryTrack candidate) {
  final id = validAppleMusicCatalogId(track.appleMusicStoreId);
  final otherId = validAppleMusicCatalogId(candidate.appleMusicStoreId);
  if (id != null && otherId != null && id != otherId) return false;
  // Distinct copies in the library must not be folded into one timeline.
  return track.id == candidate.id || (id != null && id == otherId);
}

/// Supports an alias already resolved unambiguously by the playback counter.
bool matchesResolvedSongReplayIdentity(
  LibraryTrack track,
  LibraryTrack candidate,
  LibraryTrack? alias,
) {
  final store = validAppleMusicCatalogId(track.appleMusicStoreId);
  final knownAliasStore = validAppleMusicCatalogId(alias?.appleMusicStoreId);
  final otherStore = validAppleMusicCatalogId(candidate.appleMusicStoreId);
  final provenStore = store ?? knownAliasStore;
  if (provenStore != null && otherStore != null && provenStore != otherStore) {
    return false;
  }
  if (matchesSongReplayIdentity(track, candidate)) return true;
  return alias != null &&
      alias.id == candidate.id &&
      sameHistoryTrack(alias, candidate);
}

// Canonical snapshots are already sorted. Noncanonical snapshots are indexed
// once for point lookups; weak keys let the index go with the history.
final _replayUnsortedCounters =
    Expando<Map<String, List<TrackCounterSnapshot>>>(
      'replayUnsortedTrackCounters',
    );

/// Prepare legacy counters after the UI has painted. Canonically ordered
/// snapshots skip this completely. Shared weak indexes avoid repeating work.
Future<void> prepareLegacyReplayCounters(
  SnapshotHistory history, {
  required bool Function() isCurrent,
  required Future<void> Function() yieldWork,
}) async {
  final budget = Stopwatch()..start();
  for (final snapshot in history.snapshots) {
    if (!isCurrent()) return;
    if (snapshot.trackCountersSortedById ||
        _replayUnsortedCounters[snapshot] != null) {
      continue;
    }
    final index = <String, List<TrackCounterSnapshot>>{};
    var visited = 0;
    for (final counter in snapshot.tracks) {
      (index[counter.id] ??= []).add(counter);
      if ((++visited & 127) == 0 && budget.elapsedMicroseconds >= 4000) {
        await yieldWork();
        if (!isCurrent()) return;
        if (_replayUnsortedCounters[snapshot] != null) break;
        budget.reset();
      }
    }
    _replayUnsortedCounters[snapshot] ??= index;
    if (budget.elapsedMicroseconds >= 4000) {
      await yieldWork();
      budget.reset();
    }
  }
}

List<TrackCounterSnapshot> _replayCounters(
  DailyLibrarySnapshot snapshot,
  String id,
) {
  if (!snapshot.trackCountersSortedById) {
    final byId = _replayUnsortedCounters[snapshot] ??= () {
      final index = <String, List<TrackCounterSnapshot>>{};
      for (final counter in snapshot.tracks) {
        (index[counter.id] ??= []).add(counter);
      }
      return index;
    }();
    return byId[id] ?? const [];
  }
  final counters = snapshot.tracks;
  var low = 0;
  var high = counters.length;
  while (low < high) {
    final mid = low + ((high - low) >> 1);
    if (counters[mid].id.compareTo(id) < 0) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  final result = <TrackCounterSnapshot>[];
  while (low < counters.length) {
    final counter = counters[low++];
    if (counter.id != id) break;
    result.add(counter);
  }
  return result;
}

/// Safely carry only dates re-proven by the current selected ID, with a
/// small binary-search budget. Do not index a legacy list in a widget build.
Set<int> verifiedNativeReplayDates(
  LibraryTrack track,
  SnapshotHistory current,
  Set<int> wanted,
) {
  final found = <int>{};
  final latest = track.lastPlayedAt;
  if (!track.lastPlayedAtIsObservation &&
      latest != null &&
      wanted.contains(latest.microsecondsSinceEpoch)) {
    found.add(latest.microsecondsSinceEpoch);
  }
  var checked = 0;
  for (final snapshot in current.snapshots.reversed) {
    if (found.length >= wanted.length || ++checked > 90) break;
    if (!snapshot.trackCountersSortedById &&
        _replayUnsortedCounters[snapshot] == null) {
      continue;
    }
    for (final counter in _replayCounters(snapshot, track.id)) {
      final at = counter.lastPlayedAt;
      if (at != null &&
          !at.isAfter(snapshot.capturedAt) &&
          wanted.contains(at.microsecondsSinceEpoch)) {
        found.add(at.microsecondsSinceEpoch);
      }
    }
  }
  return found;
}

final _replayPeerKeys = Expando<Set<(String, String)>>(
  'possibleReplayPeerKeys',
);

typedef _ReplayPeerWindow = (
  DailyLibrarySnapshot,
  TrackCounterSnapshot,
  DailyLibrarySnapshot,
  TrackCounterSnapshot,
);

Iterable<_ReplayPeerWindow?> _candidateReplayWindows(
  SnapshotHistory history,
  String id,
  Map<DailyLibrarySnapshot, List<TrackCounterSnapshot>> ownCounters, {
  required bool Function() isCurrent,
}) sync* {
  List<TrackCounterSnapshot>? baseline;
  DailyLibrarySnapshot? previous;
  for (final (index, current) in history.snapshots.indexed) {
    if (!isCurrent()) return;
    if (index != 0 && (index & 63) == 0) yield null;
    final counters = ownCounters[current] ??= _replayCounters(current, id);
    if (previous != null &&
        baseline!.length == 1 &&
        counters.length == 1 &&
        previous.hasCompatibleFilterProfileWith(current) &&
        current.capturedAt.isAfter(previous.capturedAt) &&
        counters.single.playCount >= baseline.single.playCount) {
      yield (previous, baseline.single, current, counters.single);
    }
    previous = current;
    baseline = counters;
  }
}

/// Raw per-ID deltas are usable only when another matching ID cannot be a
/// replica. In particular, an unchanged selected row can lag a peer that
/// gained plays, so a raw zero is not proof in a window with duplicate IDs.
class ReplayNativePreparation {
  ReplayNativePreparation(this.ambiguous, this.ownCounters);
  final Set<DailyLibrarySnapshot> ambiguous;
  final Map<DailyLibrarySnapshot, List<TrackCounterSnapshot>> ownCounters;
}

Future<ReplayNativePreparation> prepareAmbiguousReplayWindows(
  SnapshotHistory history,
  String id, {
  required bool Function() isCurrent,
  required Future<void> Function() yieldWork,
}) async {
  final result = <DailyLibrarySnapshot>{};
  final ownCounters = <DailyLibrarySnapshot, List<TrackCounterSnapshot>>{};
  final budget = Stopwatch()..start();
  var visited = 0;
  Future<bool> hasPeer(
    DailyLibrarySnapshot source,
    TrackCounterSnapshot selected,
  ) async {
    final match = replayCounterRecordingKey(selected);
    if (match == null || source.tracks.length < 2) return false;
    var peers = _replayPeerKeys[source];
    if (peers == null) {
      final first = <(String, String), String>{};
      final duplicates = <(String, String)>{};
      for (final counter in source.tracks) {
        final key = replayCounterRecordingKey(counter);
        if (key != null &&
            first.putIfAbsent(key, () => counter.id) != counter.id) {
          duplicates.add(key);
        }
        if ((++visited & 127) == 0 && budget.elapsedMicroseconds >= 4000) {
          await yieldWork();
          if (!isCurrent()) return false;
          if (_replayPeerKeys[source] case final ready?) {
            return ready.contains(match);
          }
          budget.reset();
        }
      }
      peers = _replayPeerKeys[source] ??= duplicates;
    }
    return peers.contains(match);
  }

  var replicaWasSeen = false;
  for (final window in _candidateReplayWindows(
    history,
    id,
    ownCounters,
    isCurrent: isCurrent,
  )) {
    if (!isCurrent()) break;
    if (window == null) {
      if (budget.elapsedMicroseconds >= 4000) {
        await yieldWork();
        if (!isCurrent()) break;
        budget.reset();
      }
      continue;
    }
    final (before, left, after, right) = window;
    replicaWasSeen =
        replicaWasSeen ||
        await hasPeer(before, left) ||
        isCurrent() && await hasPeer(after, right);
    if (replicaWasSeen) result.add(after);
  }
  return ReplayNativePreparation(result, ownCounters);
}

SongReplayHistory projectSongReplayHistory({
  required LibraryTrack track,
  required SnapshotHistory history,
  required List<SupplementalListeningEvent> events,
  Set<String> inLibraryCopies = const {},
  ReplayNativePreparation? preparedNative,
  LibraryTrack? resolvedAlias,
}) {
  final exact = <int, SupplementalListeningEvent>{};
  final observed = <int, SupplementalListeningEvent>{};
  for (final event in events) {
    if (!matchesResolvedSongReplayIdentity(track, event.track, resolvedAlias)) {
      continue;
    }
    // Identical catalog IDs can refer to independent copies in the library.
    // Do not assign a catalog-only alias to either copy without a unique row.
    if (event.track.id != track.id && inLibraryCopies.length > 1) continue;
    (event.isObservation ? observed : exact).putIfAbsent(
      event.playedAt.microsecondsSinceEpoch,
      () => event,
    );
  }
  final ledgerExactDates = exact.keys.toSet();
  final lastPlayed = track.lastPlayedAt;
  if (lastPlayed != null &&
      !track.lastPlayedAtIsObservation &&
      !observed.containsKey(lastPlayed.microsecondsSinceEpoch)) {
    exact.putIfAbsent(
      lastPlayed.microsecondsSinceEpoch,
      () => SupplementalListeningEvent(track: track, playedAt: lastPlayed),
    );
  }
  final ownCounters =
      preparedNative?.ownCounters ??
      <DailyLibrarySnapshot, List<TrackCounterSnapshot>>{};
  final ambiguous =
      preparedNative?.ambiguous ??
      () {
        var replicaWasSeen = false;
        final marked = <DailyLibrarySnapshot>{};
        for (final window in _candidateReplayWindows(
          history,
          track.id,
          ownCounters,
          isCurrent: () => true,
        )) {
          if (window == null) continue;
          final (before, left, after, right) = window;
          replicaWasSeen =
              replicaWasSeen ||
              before.tracks.any(
                (counter) => isPossibleReplayCounterPeer(left, counter),
              ) ||
              after.tracks.any(
                (counter) => isPossibleReplayCounterPeer(right, counter),
              );
          if (replicaWasSeen) marked.add(after);
        }
        return marked;
      }();
  final nativeSnapshots = [
    for (final source in history.snapshots)
      DailyLibrarySnapshot(
        dateKey: source.dateKey,
        capturedAt: source.capturedAt,
        source: source.source,
        trackCount: source.trackCount,
        totalPlayCount: source.totalPlayCount,
        totalSkipCount: source.totalSkipCount,
        totalListeningSeconds: source.totalListeningSeconds,
        filterSignature: source.filterSignature,
        tracks: ownCounters[source] ?? _replayCounters(source, track.id),
      ),
  ];
  // Every retained native last-play timestamp is evidence of one play,
  // regardless of how many consecutive snapshots repeat it.
  for (final snapshot in nativeSnapshots) {
    for (final counter in snapshot.tracks) {
      final time = counter.lastPlayedAt;
      if (time == null || time.isAfter(snapshot.capturedAt)) continue;
      exact.putIfAbsent(
        time.microsecondsSinceEpoch,
        () => SupplementalListeningEvent(track: track, playedAt: time),
      );
    }
  }
  final exactEvents = exact.values.toList()
    ..sort((a, b) => a.playedAt.compareTo(b.playedAt));
  // The per-song projection only lets an exact date consume a count from
  // that exact library ID. Observation days remain a separate evidence row.
  final nativeEvents = exactEvents
      .map(
        (event) =>
            SupplementalListeningEvent(track: track, playedAt: event.playedAt),
      )
      .toList(growable: false);
  final nativeHistory = SnapshotHistory(snapshots: nativeSnapshots);
  final coverage = projectListeningEvents(
    history: nativeHistory,
    events: nativeEvents,
    dailyOnly: false,
  );
  final covered = <DateTime, int>{};
  for (final entry in coverage.coveredExactEvents) {
    if (entry.nativeTrackId != track.id) continue;
    covered.update(entry.nativeCapturedAt, (n) => n + 1, ifAbsent: () => 1);
  }
  final ranges = <SongHistoryInterval>[];
  final skipped = <(DateTime, DateTime)>[];
  for (var i = 1; i < nativeSnapshots.length; i++) {
    final previous = nativeSnapshots[i - 1];
    final current = nativeSnapshots[i];
    if (previous.tracks.length != 1 ||
        current.tracks.length != 1 ||
        !current.capturedAt.isAfter(previous.capturedAt)) {
      continue;
    }
    final delta = listeningActivityDelta(previous: previous, current: current);
    if (delta == null) continue;
    final change =
        current.tracks.single.playCount - previous.tracks.single.playCount;
    if (change < 0) continue; // A reset invalidates zero-count proof.
    if (ambiguous.contains(history.snapshots[i])) {
      skipped.add((previous.capturedAt, current.capturedAt));
      continue;
    }
    final remaining = (change - (covered[current.capturedAt] ?? 0)).clamp(
      0,
      change,
    );
    ranges.add(
      SongHistoryInterval(
        previous.capturedAt,
        current.capturedAt,
        remaining,
        change,
      ),
    );
  }
  final observations =
      observed.entries
          .where((entry) => !exact.containsKey(entry.key))
          .map((entry) => entry.value)
          .toList()
        ..sort((a, b) => a.playedAt.compareTo(b.playedAt));
  return SongReplayHistory(
    List.unmodifiable(exactEvents),
    List.unmodifiable(observations),
    List.unmodifiable(ranges),
    ambiguousIntervals: List.unmodifiable(skipped),
    ledgerExactDates: Set.unmodifiable(ledgerExactDates),
  );
}
