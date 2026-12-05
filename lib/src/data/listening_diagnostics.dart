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
  // This device's library IDs. Other IDs in a merged snapshot come from other
  // devices, so marking them lets an export be read without the other device.
  final thisDeviceIds = includePrivateDetails
      ? {for (final track in libraryTracks) track.id}
      : const <String>{};
  int thisDeviceCount(DailyLibrarySnapshot snapshot) =>
      snapshot.tracks.where((t) => thisDeviceIds.contains(t.id)).length;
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
        if (thisDeviceIds.isNotEmpty)
          'onThisDevice': thisDeviceIds.contains(id),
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
      // The former per-ID sum, kept to compare the counting models.
      if (delta != null) 'perIdPlayDelta': _perIdPlayDelta(previous, current),
      'previousTrackCount': previous.tracks.length,
      'currentTrackCount': current.tracks.length,
      if (thisDeviceIds.isNotEmpty) ...{
        'previousThisDeviceTrackCount': thisDeviceCount(previous),
        'currentThisDeviceTrackCount': thisDeviceCount(current),
      },
      'trackChanges': changes,
      if (includePrivateDetails)
        'shadowComparison': _shadowComparison(
          previous,
          current,
          delta,
          deviceProvenanceAvailable: thisDeviceIds.isNotEmpty,
        ),
    });
  }
  final generated = generatedAt ?? DateTime.now();
  return const JsonEncoder.withIndent('  ').convert({
    'formatVersion': 2,
    'generatedAt': generated.toIso8601String(),
    // Snapshot times are local without an offset; event times may be UTC.
    'timeZoneOffsetMinutes': generated.timeZoneOffset.inMinutes,
    'countingModel':
        'nativePlayDelta counts the rise of the maximum counter per song '
        '(title, artist, album); perIdPlayDelta is the former per-ID sum',
    if (thisDeviceIds.isNotEmpty)
      'thisDevice': {
        'libraryTrackCount': thisDeviceIds.length,
        // Distinguishes exports from different devices without identifying
        // the device itself.
        'libraryFingerprint': _fingerprint(thisDeviceIds),
      },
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

int _perIdPlayDelta(
  DailyLibrarySnapshot previous,
  DailyLibrarySnapshot current,
) {
  Map<String, int> plays(DailyLibrarySnapshot snapshot) {
    final byId = <String, int>{};
    for (final track in snapshot.tracks) {
      if (track.id.isEmpty) continue;
      final old = byId[track.id];
      if (old == null || track.playCount > old) {
        byId[track.id] = track.playCount;
      }
    }
    return byId;
  }

  final before = plays(previous);
  var total = 0;
  for (final MapEntry(key: id, value: count) in plays(current).entries) {
    final baseline = before[id];
    if (baseline == null) continue;
    final delta = count - (baseline < 0 ? 0 : baseline);
    if (delta > 0) total += delta;
  }
  return total;
}

// 64-bit FNV-1a over the sorted IDs, truncated for readability.
String _fingerprint(Set<String> ids) {
  var hash = BigInt.parse('cbf29ce484222325', radix: 16);
  final prime = BigInt.parse('100000001b3', radix: 16);
  final mask = (BigInt.one << 64) - BigInt.one;
  for (final unit in utf8.encode((ids.toList()..sort()).join('\n'))) {
    hash = ((hash ^ BigInt.from(unit)) * prime) & mask;
  }
  return hash.toRadixString(16).padLeft(16, '0').substring(0, 12);
}

/// Per-pair audit of the two counting models, restricted to an explicit
/// private export. It never affects the snapshots, events, or displayed counts.
Map<String, Object?> _shadowComparison(
  DailyLibrarySnapshot previous,
  DailyLibrarySnapshot current,
  SnapshotDelta? actualDelta, {
  required bool deviceProvenanceAvailable,
}) {
  final result = <String, Object?>{
    'modelVersion': 2,
    'meaning': 'audit of both counting models; nativePlayDelta follows the shared model',
    'snapshotSourceIsNotDeviceIdentity': true,
    'perTrackObservationTimeAvailable': false,
    'deviceProvenanceAvailable': deviceProvenanceAvailable,
    'matchingRule': 'exact metadata pair with both IDs present in both snapshots; no event equivalence assumed',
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
