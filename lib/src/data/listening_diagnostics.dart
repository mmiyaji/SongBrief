import 'dart:convert';

import '../domain/library_snapshot.dart';
import '../domain/library_track.dart';
import '../domain/listening_activity.dart';
import '../domain/supplemental_listening_history.dart';

/// Sensitive, on-demand report. Includes song metadata and listening timestamps.
String buildListeningDiagnostics({
  required SnapshotHistory history,
  required List<SupplementalListeningEvent> rawEvents,
  required List<SupplementalListeningEvent> countedEvents,
  DateTime? generatedAt,
  bool includePrivateDetails = false,
  List<LibraryTrack> libraryTracks = const [],
  String? completeLedger,
}) {
  final snapshots = history.snapshots;
  final first = snapshots.length > 9 ? snapshots.length - 9 : 0;
  final window = snapshots.skip(first).toList(growable: false);
  final start = window.isEmpty
      ? null
      : window.first.capturedAt.subtract(const Duration(days: 2));
  Map<String, Object?> event(SupplementalListeningEvent value) => {
    'trackId': value.track.id,
    'title': value.track.title,
    'artist': value.track.artist,
    'album': value.track.albumTitle,
    if (value.track.appleMusicStoreId != null)
      'catalogId': value.track.appleMusicStoreId,
    'observedOrPlayedAt': value.playedAt.toIso8601String(),
    'isObservation': value.isObservation,
  };
  Iterable<SupplementalListeningEvent> relevant(
    List<SupplementalListeningEvent> events,
  ) => events.where(
    (value) =>
        includePrivateDetails ||
        start == null ||
        !value.playedAt.isBefore(start),
  );
  final projection = projectListeningEvents(
    history: history,
    events: countedEvents,
    dailyOnly: false,
  );
  final intervals = <Map<String, Object?>>[];
  for (var i = 1; i < window.length; i++) {
    final previous = window[i - 1];
    final current = window[i];
    final prior = {for (final track in previous.tracks) track.id: track};
    final after = {for (final track in current.tracks) track.id: track};
    final ids = {...prior.keys, ...after.keys}.toList()..sort();
    final changes = <Map<String, Object?>>[];
    for (final id in ids) {
      final before = prior[id];
      final now = after[id];
      if (before != null &&
          now != null &&
          before.playCount == now.playCount &&
          before.lastPlayedAt == now.lastPlayedAt) {
        continue;
      }
      final track = now ?? before!;
      changes.add({
        'trackId': id,
        'title': track.title,
        'artist': track.artist,
        'album': track.albumTitle,
        'previousPlayCount': before?.playCount,
        'currentPlayCount': now?.playCount,
        'previousLastPlayedAt': before?.lastPlayedAt?.toIso8601String(),
        'currentLastPlayedAt': now?.lastPlayedAt?.toIso8601String(),
      });
    }
    final delta = listeningActivityDelta(previous: previous, current: current);
    intervals.add({
      'previousDate': previous.dateKey,
      'previousCapturedAt': previous.capturedAt.toIso8601String(),
      if (includePrivateDetails) ...{
        'previousSource': previous.source,
        'previousCapturedAtEpochMillis':
            previous.capturedAt.millisecondsSinceEpoch,
      },
      'currentDate': current.dateKey,
      'currentCapturedAt': current.capturedAt.toIso8601String(),
      if (includePrivateDetails) ...{
        'currentSource': current.source,
        'currentCapturedAtEpochMillis':
            current.capturedAt.millisecondsSinceEpoch,
      },
      'compatibleFilterProfile': previous.hasCompatibleFilterProfileWith(
        current,
      ),
      'nativePlayDelta': delta?.totalPlayDelta,
      'previousTrackCount': previous.tracks.length,
      'currentTrackCount': current.tracks.length,
      'trackChanges': changes,
      if (includePrivateDetails)
        'shadowComparison': _shadowComparison(previous, current, delta),
    });
  }
  return const JsonEncoder.withIndent('  ').convert({
    'formatVersion': 1,
    'generatedAt': (generatedAt ?? DateTime.now()).toIso8601String(),
    'privacy': 'Contains song metadata, identifiers and listening timestamps.',
    'scope': includePrivateDetails
        ? 'last up to eight snapshot intervals; all retained supplemental events and library tracks'
        : 'last up to eight snapshot intervals; events from two days before baseline',
    'totalSnapshotCount': snapshots.length,
    if (includePrivateDetails)
      'nativeLibraryTracks': libraryTracks
          .map(
            (track) => {
              'trackId': track.id,
              'catalogId': track.appleMusicStoreId,
              'title': track.title,
              'artist': track.artist,
              'album': track.albumTitle,
              'durationMillis': track.duration.inMilliseconds,
              'playCount': track.playCount,
              'skipCount': track.skipCount,
              'lastPlayedAt': track.lastPlayedAt?.toIso8601String(),
            },
          )
          .toList(),
    if (includePrivateDetails && completeLedger != null)
      'completeSupplementalLedger': jsonDecode(completeLedger),
    'intervals': intervals,
    'rawEvents': relevant(rawEvents).map(event).toList(),
    'countedEvents': relevant(countedEvents).map(event).toList(),
    'uncoveredEvents': relevant(projection.uncoveredEvents).map(event).toList(),
    'relocations': projection.relocations
        .where(
          (r) =>
              includePrivateDetails ||
              start == null ||
              !r.event.playedAt.isBefore(start),
        )
        .map(
          (r) => {
            'event': event(r.event),
            'nativeCapturedAt': r.nativeCapturedAt.toIso8601String(),
            'nativeTrackId': r.nativeTrackId,
          },
        )
        .toList(),
  });
}

/// Experimental per-pair comparison, restricted to an explicit private export.
/// The mirror model is a hypothesis, not a corrected total or a bound: an
/// independent pair and a delayed shared counter can have identical snapshots.
/// It never affects the authoritative snapshots, events, or displayed counts.
Map<String, Object?> _shadowComparison(
  DailyLibrarySnapshot previous,
  DailyLibrarySnapshot current,
  SnapshotDelta? actualDelta,
) {
  final result = <String, Object?>{
    'modelVersion': 1,
    'meaning': 'hypothesis only; not a corrected count or guaranteed range',
    'snapshotSourceIsNotDeviceIdentity': true,
    'perTrackObservationTimeAvailable': false,
    'deviceProvenanceAvailable': false,
    'matchingRule': 'exact metadata pair with both IDs present in both snapshots; no event equivalence assumed',
    'strictDelayedCandidateCount':
        actualDelta?.possibleDelayedDuplicatePlayCount,
    'compatibleFilterProfile': previous.hasCompatibleFilterProfileWith(current),
    'nativePlayDelta': actualDelta?.totalPlayDelta,
    'pairs': <Map<String, Object?>>[],
  };
  if (actualDelta == null) return result;
  String? identity(TrackCounterSnapshot t) {
    if (t.id.isEmpty ||
        t.title.trim().isEmpty ||
        t.artist.trim().isEmpty ||
        t.albumTitle.trim().isEmpty) {
      return null;
    }
    return jsonEncode([
      t.title,
      t.artist,
      t.albumTitle,
      t.albumArtist,
      t.genre,
    ]);
  }

  // Unlike normal counting, don't resolve duplicated IDs by choosing a winner:
  // the hypothesis would then hide contradictory observations.
  final previousById = <String, TrackCounterSnapshot>{};
  final duplicatePreviousIds = <String>{};
  for (final t in previous.tracks) {
    if (t.id.isEmpty) continue;
    if (previousById.containsKey(t.id)) duplicatePreviousIds.add(t.id);
    previousById[t.id] = t;
  }
  final groups = <String, List<TrackCounterSnapshot>>{};
  final currentIds = <String>{};
  final duplicateCurrentIds = <String>{};
  for (final t in current.tracks) {
    if (!currentIds.add(t.id)) duplicateCurrentIds.add(t.id);
    final key = identity(t);
    if (key != null) groups.putIfAbsent(key, () => []).add(t);
  }
  Map<String, Object?> observation(TrackCounterSnapshot t) => {
    'trackId': t.id,
    'playCount': t.playCount,
    'skipCount': t.skipCount,
    'listeningSeconds': t.listeningSeconds,
    'lastPlayedAt': t.lastPlayedAt?.toIso8601String(),
    'lastPlayedAtEpochMillis': t.lastPlayedAt?.millisecondsSinceEpoch,
  };
  final pairs = result['pairs'] as List<Map<String, Object?>>;
  for (final group in groups.values) {
    if (group.length != 2 || group[0].id == group[1].id) continue;
    final a = group[0];
    final b = group[1];
    final pa = previousById[a.id];
    final pb = previousById[b.id];
    if (pa == null ||
        pb == null ||
        duplicatePreviousIds.contains(a.id) ||
        duplicatePreviousIds.contains(b.id) ||
        duplicateCurrentIds.contains(a.id) ||
        duplicateCurrentIds.contains(b.id) ||
        identity(pa) != identity(a) ||
        identity(pb) != identity(b) ||
        pa.playCount < 0 ||
        pb.playCount < 0 ||
        a.playCount < pa.playCount ||
        b.playCount < pb.playCount) {
      continue;
    }
    final changeA = a.playCount - pa.playCount;
    final changeB = b.playCount - pb.playCount;
    if (changeA == 0 && changeB == 0) continue;
    final beforeMax = pa.playCount > pb.playCount ? pa.playCount : pb.playCount;
    final afterMax = a.playCount > b.playCount ? a.playCount : b.playCount;
    pairs.add({
      'title': a.title,
      'artist': a.artist,
      'album': a.albumTitle,
      'before': [observation(pa), observation(pb)],
      'after': [observation(a), observation(b)],
      'independentCounterModelDelta': changeA + changeB,
      'sharedCounterModelDelta': afterMax - beforeMax,
      'status': 'ambiguous',
    });
  }
  pairs.sort((a, b) => (a['title'] as String).compareTo(b['title'] as String));
  return result;
}
