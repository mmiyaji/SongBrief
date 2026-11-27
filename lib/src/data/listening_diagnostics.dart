import 'dart:convert';

import '../domain/library_snapshot.dart';
import '../domain/listening_activity.dart';
import '../domain/supplemental_listening_history.dart';

/// Sensitive, on-demand report. Includes song metadata and listening timestamps.
String buildListeningDiagnostics({
  required SnapshotHistory history,
  required List<SupplementalListeningEvent> rawEvents,
  required List<SupplementalListeningEvent> countedEvents,
  DateTime? generatedAt,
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
  ) =>
      events.where((value) => start == null || !value.playedAt.isBefore(start));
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
      'currentDate': current.dateKey,
      'currentCapturedAt': current.capturedAt.toIso8601String(),
      'compatibleFilterProfile': previous.hasCompatibleFilterProfileWith(
        current,
      ),
      'nativePlayDelta': delta?.totalPlayDelta,
      'previousTrackCount': previous.tracks.length,
      'currentTrackCount': current.tracks.length,
      'trackChanges': changes,
    });
  }
  return const JsonEncoder.withIndent('  ').convert({
    'formatVersion': 1,
    'generatedAt': (generatedAt ?? DateTime.now()).toIso8601String(),
    'privacy': 'Contains song metadata, identifiers and listening timestamps.',
    'scope': 'last up to eight snapshot intervals; events from two days before baseline',
    'totalSnapshotCount': snapshots.length,
    'intervals': intervals,
    'rawEvents': relevant(rawEvents).map(event).toList(),
    'countedEvents': relevant(countedEvents).map(event).toList(),
    'uncoveredEvents': relevant(projection.uncoveredEvents).map(event).toList(),
    'relocations': projection.relocations
        .where((r) => start == null || !r.event.playedAt.isBefore(start))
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
