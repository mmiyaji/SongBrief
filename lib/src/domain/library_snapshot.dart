import 'library_overview.dart';
import 'library_track.dart';

const librarySnapshotFallbackPreferencesKey =
    'songbrief_daily_snapshots_fallback_v1';
const legacyLibrarySnapshotPreferencesKeys = [
  'songbrief_daily_snapshots_v1',
  'songbrief_daily_snapshots_v2',
];
const detailedSnapshotHistoryEntries = 400;

class TrackCounterSnapshot {
  const TrackCounterSnapshot({
    required this.id,
    required this.title,
    required this.artist,
    required this.albumTitle,
    required this.playCount,
    required this.skipCount,
    required this.listeningSeconds,
    this.albumArtist,
    this.genre,
    this.lastPlayedAt,
  });

  final String id;
  final String title;
  final String artist;
  final String albumTitle;
  final String? albumArtist;
  final String? genre;
  final int playCount;
  final int skipCount;
  final int listeningSeconds;
  final DateTime? lastPlayedAt;

  factory TrackCounterSnapshot.fromTrack(LibraryTrack track) {
    return TrackCounterSnapshot(
      id: track.id,
      title: track.title,
      artist: track.artist,
      albumTitle: track.albumTitle,
      albumArtist: track.albumArtist,
      genre: track.genre,
      playCount: track.playCount,
      skipCount: track.skipCount,
      listeningSeconds: track.listeningSeconds,
      lastPlayedAt: track.lastPlayedAt,
    );
  }

  factory TrackCounterSnapshot.fromJson(Map<String, Object?> json) {
    return TrackCounterSnapshot(
      id: _readString(json, 'id'),
      title: _readString(json, 'title'),
      artist: _readString(json, 'artist'),
      albumTitle: _readString(json, 'albumTitle'),
      albumArtist: _readNullableString(json, 'albumArtist'),
      genre: _readNullableString(json, 'genre'),
      playCount: _readInt(json, 'playCount'),
      skipCount: _readInt(json, 'skipCount'),
      listeningSeconds: _readInt(json, 'listeningSeconds'),
      lastPlayedAt: _readDate(json, 'lastPlayedAtMillis'),
    );
  }

  Map<String, Object?> toJson() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'albumTitle': albumTitle,
      if (albumArtist != null) 'albumArtist': albumArtist,
      if (genre != null) 'genre': genre,
      'playCount': playCount,
      'skipCount': skipCount,
      'listeningSeconds': listeningSeconds,
      if (lastPlayedAt != null)
        'lastPlayedAtMillis': lastPlayedAt!.millisecondsSinceEpoch,
    };
  }
}

class DailyLibrarySnapshot {
  const DailyLibrarySnapshot({
    required this.dateKey,
    required this.capturedAt,
    required this.source,
    required this.trackCount,
    required this.totalPlayCount,
    required this.totalSkipCount,
    required this.totalListeningSeconds,
    required this.tracks,
    this.filterSignature,
  });

  final String dateKey;
  final DateTime capturedAt;
  final String source;
  final int trackCount;
  final int totalPlayCount;
  final int totalSkipCount;
  final int totalListeningSeconds;
  final List<TrackCounterSnapshot> tracks;
  final String? filterSignature;

  bool hasCompatibleFilterProfileWith(DailyLibrarySnapshot other) {
    return _normalizedFilterSignature(filterSignature) ==
        _normalizedFilterSignature(other.filterSignature);
  }

  factory DailyLibrarySnapshot.fromOverview(
    LibraryOverview overview, {
    DateTime? capturedAt,
    String source = 'foreground',
    String? filterSignature,
  }) {
    final now = capturedAt ?? DateTime.now();
    final tracks = _snapshotTrackCounters(overview);
    return DailyLibrarySnapshot(
      dateKey: snapshotDateKey(now),
      capturedAt: now,
      source: source,
      trackCount: overview.totalTracks,
      totalPlayCount: overview.totalPlayCount,
      totalSkipCount: overview.totalSkipCount,
      totalListeningSeconds: overview.totalListeningSeconds,
      tracks: List.unmodifiable(tracks),
      filterSignature: filterSignature,
    );
  }

  factory DailyLibrarySnapshot.fromJson(
    Map<String, Object?> json, {
    bool includeTracks = true,
  }) {
    final rawTracks = json['tracks'];
    return DailyLibrarySnapshot(
      dateKey: _readString(json, 'dateKey'),
      capturedAt: _readDate(json, 'capturedAtMillis') ?? DateTime.now(),
      source: _readString(json, 'source', fallback: 'foreground'),
      trackCount: _readInt(json, 'trackCount'),
      totalPlayCount: _readInt(json, 'totalPlayCount'),
      totalSkipCount: _readInt(json, 'totalSkipCount'),
      totalListeningSeconds: _readInt(json, 'totalListeningSeconds'),
      tracks: includeTracks && rawTracks is List
          ? List.unmodifiable(
              _compactTrackCounters(
                rawTracks.whereType<Map>().map(
                  (track) => TrackCounterSnapshot.fromJson(
                    track.cast<String, Object?>(),
                  ),
                ),
              ),
            )
          : const [],
      filterSignature: _readNullableString(json, 'filterSignature'),
    );
  }

  Map<String, Object?> toJson() {
    return {
      'dateKey': dateKey,
      'capturedAtMillis': capturedAt.millisecondsSinceEpoch,
      'source': source,
      'trackCount': trackCount,
      'totalPlayCount': totalPlayCount,
      'totalSkipCount': totalSkipCount,
      'totalListeningSeconds': totalListeningSeconds,
      'tracks': tracks.map((track) => track.toJson()).toList(growable: false),
      if (filterSignature != null) 'filterSignature': filterSignature,
    };
  }
}

class SnapshotHistory {
  const SnapshotHistory({required this.snapshots});

  static const empty = SnapshotHistory(snapshots: []);

  final List<DailyLibrarySnapshot> snapshots;

  DailyLibrarySnapshot? get latest => snapshots.isEmpty ? null : snapshots.last;

  DailyLibrarySnapshot? get previous =>
      snapshots.length < 2 ? null : snapshots[snapshots.length - 2];

  SnapshotDelta? get latestDelta {
    final current = latest;
    final baseline = previous;
    if (current == null || baseline == null) {
      return null;
    }
    return SnapshotDelta.compare(previous: baseline, current: current);
  }

  /// Compares the latest record with the last baseline before [period].
  ///
  /// Only the latest uninterrupted filter profile is considered. This keeps a
  /// filter change from being counted as listening activity, including when a
  /// profile changes and later changes back. Rolling calendar windows can set
  /// [includePeriodDate] to include a record captured on the boundary date.
  SnapshotDelta? latestDeltaSince(
    DateTime period, {
    bool includePeriodDate = false,
  }) {
    final current = latest;
    if (current == null || current.capturedAt.isBefore(period)) {
      return null;
    }

    var segmentStart = snapshots.length - 1;
    while (segmentStart > 0 &&
        snapshots[segmentStart - 1].hasCompatibleFilterProfileWith(current)) {
      segmentStart -= 1;
    }
    if (segmentStart == snapshots.length - 1) {
      return null;
    }

    DailyLibrarySnapshot? baseline;
    final periodDate = _dateOnly(period);
    for (var index = segmentStart; index < snapshots.length - 1; index += 1) {
      final snapshot = snapshots[index];
      if (snapshot.tracks.isEmpty) continue;
      final isBaseline = includePeriodDate
          ? !_dateOnly(snapshot.capturedAt).isAfter(periodDate)
          : snapshot.capturedAt.isBefore(period);
      if (isBaseline || baseline == null) {
        baseline = snapshot;
      }
    }
    return baseline == null
        ? null
        : SnapshotDelta.compare(previous: baseline, current: current);
  }

  int get snapshotCount => snapshots.length;

  int daysSinceLatest(DateTime now) {
    final current = latest;
    if (current == null) {
      return 0;
    }
    return _dateOnly(now).difference(_dateOnly(current.capturedAt)).inDays;
  }

  SnapshotHistory withSnapshot(DailyLibrarySnapshot snapshot) {
    final next = [
      for (final existing in snapshots)
        if (existing.dateKey != snapshot.dateKey) existing,
      snapshot,
    ]..sort((a, b) => a.dateKey.compareTo(b.dateKey));

    return SnapshotHistory(snapshots: List.unmodifiable(next));
  }

  factory SnapshotHistory.fromJson(Map<String, Object?> json) {
    final rawSnapshots = json['snapshots'];
    if (rawSnapshots is! List) {
      return SnapshotHistory.empty;
    }

    final snapshots =
        rawSnapshots
            .whereType<Map>()
            .map(
              (snapshot) => DailyLibrarySnapshot.fromJson(
                snapshot.cast<String, Object?>(),
              ),
            )
            .toList()
          ..sort((a, b) => a.dateKey.compareTo(b.dateKey));
    return SnapshotHistory(snapshots: List.unmodifiable(snapshots));
  }

  Map<String, Object?> toJson() {
    return {
      'version': 1,
      'updatedAtMillis': DateTime.now().millisecondsSinceEpoch,
      'snapshots': snapshots
          .map((snapshot) => snapshot.toJson())
          .toList(growable: false),
    };
  }
}

List<TrackCounterSnapshot> _snapshotTrackCounters(LibraryOverview overview) {
  final selected = <String, LibraryTrack>{};
  for (final track in overview.tracks) {
    selected.putIfAbsent(track.id, () => track);
  }

  final tracks =
      selected.values
          .map(TrackCounterSnapshot.fromTrack)
          .toList(growable: false)
        ..sort((a, b) => a.id.compareTo(b.id));
  return List.unmodifiable(tracks);
}

List<TrackCounterSnapshot> _compactTrackCounters(
  Iterable<TrackCounterSnapshot> tracks,
) {
  // Most snapshots are already sorted by ID. Keep that fast path linear and
  // switch to a map only when an older or external snapshot is out of order.
  final sorted = <TrackCounterSnapshot>[];
  Map<String, TrackCounterSnapshot>? byId;
  for (final track in tracks) {
    if (byId == null && sorted.isNotEmpty) {
      final comparison = track.id.compareTo(sorted.last.id);
      if (comparison == 0) {
        final previous = sorted.last;
        if (track.playCount > previous.playCount ||
            (track.playCount == previous.playCount &&
                track.skipCount > previous.skipCount)) {
          sorted[sorted.length - 1] = track;
        }
        continue;
      }
      if (comparison < 0) {
        byId = {for (final previous in sorted) previous.id: previous};
      }
    }
    if (byId == null) {
      sorted.add(track);
      continue;
    }
    final previous = byId[track.id];
    if (previous == null ||
        track.playCount > previous.playCount ||
        (track.playCount == previous.playCount &&
            track.skipCount > previous.skipCount)) {
      byId[track.id] = track;
    }
  }
  if (byId == null) return sorted;
  return byId.values.toList()..sort((a, b) => a.id.compareTo(b.id));
}

class SnapshotDelta {
  const SnapshotDelta({
    required this.previous,
    required this.current,
    required this.observedDays,
    required this.totalPlayDelta,
    required this.totalSkipDelta,
    required this.totalListeningSecondsDelta,
    required this.trackDeltas,
    this.possibleDelayedDuplicatePlayCount = 0,
  });

  /// Counts uncertain late counter updates; underlying observations are kept.
  final int possibleDelayedDuplicatePlayCount;
  final DailyLibrarySnapshot previous;
  final DailyLibrarySnapshot current;
  final int observedDays;
  final int totalPlayDelta;
  final int totalSkipDelta;
  final int totalListeningSecondsDelta;
  final List<TrackCounterDelta> trackDeltas;

  static SnapshotDelta? compare({
    required DailyLibrarySnapshot previous,
    required DailyLibrarySnapshot current,
    bool includeTrackDeltas = true,
  }) {
    // Aggregate-only records cannot distinguish listening from library changes.
    if (!previous.hasCompatibleFilterProfileWith(current) ||
        previous.tracks.isEmpty ||
        current.tracks.isEmpty) {
      return null;
    }
    // A snapshot can be constructed directly as well as loaded from JSON.
    // Apply the same per-ID compaction used by the JSON reader before taking
    // differences, so two copies of a single counter cannot both contribute.
    final previousTracks = _counterMap(previous.tracks);
    final currentTracks = _counterMap(current.tracks);
    var totalPlayDelta = 0;
    var hasSharedTrack = false;
    var totalSkipDelta = 0;
    var totalListeningSecondsDelta = 0;
    final trackDeltasByIdentity = <String, TrackCounterDelta>{};
    for (final track in currentTracks.values) {
      final baseline = previousTracks[track.id];
      if (baseline == null) {
        continue;
      }
      hasSharedTrack = true;
      final playDelta = _positiveDelta(
        track.playCount,
        baseline.playCount < 0 ? 0 : baseline.playCount,
      );
      totalPlayDelta += playDelta;
      final skipDelta = _positiveDelta(track.skipCount, baseline.skipCount);
      totalSkipDelta += skipDelta;
      // Stored seconds are duration times lifetime plays. Apply today's
      // duration only to the plays gained since the baseline.
      final listeningSecondsDelta =
          playDelta == 0 || track.listeningSeconds <= 0
          ? 0
          : (track.listeningSeconds ~/ track.playCount) * playDelta;
      totalListeningSecondsDelta += listeningSecondsDelta;
      if (!includeTrackDeltas || (playDelta == 0 && skipDelta == 0)) {
        continue;
      }
      final delta = TrackCounterDelta(
        id: track.id,
        title: track.title,
        artist: track.artist,
        albumTitle: track.albumTitle,
        albumArtist: track.albumArtist,
        playDelta: playDelta,
        skipDelta: skipDelta,
        listeningSecondsDelta: listeningSecondsDelta,
      );
      final identity = _trackCounterIdentity(track);
      final existing = trackDeltasByIdentity[identity];
      trackDeltasByIdentity[identity] = existing == null
          ? delta
          : existing.merge(delta);
    }
    if (!hasSharedTrack) return null;
    final trackDeltas = trackDeltasByIdentity.values.toList();
    trackDeltas.sort((a, b) {
      final byPlays = b.playDelta.compareTo(a.playDelta);
      if (byPlays != 0) {
        return byPlays;
      }
      final bySkips = b.skipDelta.compareTo(a.skipDelta);
      if (bySkips != 0) {
        return bySkips;
      }
      return a.title.compareTo(b.title);
    });

    return SnapshotDelta(
      previous: previous,
      current: current,
      observedDays: _dateOnly(current.capturedAt)
          .difference(_dateOnly(previous.capturedAt))
          .inDays
          .abs(),
      totalPlayDelta: totalPlayDelta,
      totalSkipDelta: totalSkipDelta,
      totalListeningSecondsDelta: totalListeningSecondsDelta,
      trackDeltas: List.unmodifiable(trackDeltas),
      possibleDelayedDuplicatePlayCount: _possibleDelayedDuplicatePlayCount(
        previousTracks,
        currentTracks.values,
        previous.capturedAt,
      ),
    );
  }
}

Map<String, TrackCounterSnapshot> _counterMap(
  Iterable<TrackCounterSnapshot> tracks,
) {
  final byId = <String, TrackCounterSnapshot>{};
  for (final track in tracks) {
    if (track.id.isEmpty) continue;
    final old = byId[track.id];
    if (old == null ||
        track.playCount > old.playCount ||
        (track.playCount == old.playCount && track.skipCount > old.skipCount)) {
      byId[track.id] = track;
    }
  }
  return byId;
}

// A late update can mirror a play already present under a different library ID.
// This is evidence of ambiguity, not proof: independent plays can also produce
// the same counters and timestamp. Never mutate or silently remove either one.
int _possibleDelayedDuplicatePlayCount(
  Map<String, TrackCounterSnapshot> previous,
  Iterable<TrackCounterSnapshot> current,
  DateTime previousCapturedAt,
) {
  String? identityOf(TrackCounterSnapshot track) {
    if (track.id.isEmpty ||
        track.title.trim().isEmpty ||
        track.artist.trim().isEmpty ||
        track.albumTitle.trim().isEmpty) {
      return null;
    }
    return [
      track.title,
      track.artist,
      track.albumTitle,
      track.albumArtist ?? '',
      track.genre ?? '',
    ].join('\u0000');
  }

  final candidates = <String>{};
  for (final track in current) {
    final baseline = previous[track.id];
    final time = track.lastPlayedAt;
    if (baseline == null ||
        track.playCount != baseline.playCount + 1 ||
        time == null ||
        time.isAfter(previousCapturedAt)) {
      continue;
    }
    final identity = identityOf(track);
    if (identity != null) candidates.add(identity);
  }
  if (candidates.isEmpty) return 0;
  final groups = <String, List<TrackCounterSnapshot>>{};
  for (final track in current) {
    final identity = identityOf(track);
    if (identity != null && candidates.contains(identity)) {
      groups.putIfAbsent(identity, () => []).add(track);
    }
  }
  var count = 0;
  for (final group in groups.values) {
    if (group.length != 2 || group[0].id == group[1].id) continue;
    for (var i = 0; i < 2; i++) {
      final late = group[i];
      final lead = group[1 - i];
      final beforeLate = previous[late.id];
      final beforeLead = previous[lead.id];
      if (beforeLate == null || beforeLead == null) continue;
      // Metadata must also match across the interval, excluding replacements.
      bool sameMetadata(TrackCounterSnapshot a, TrackCounterSnapshot b) =>
          a.title == b.title &&
          a.artist == b.artist &&
          a.albumTitle == b.albumTitle &&
          a.albumArtist == b.albumArtist &&
          a.genre == b.genre;
      if (!sameMetadata(late, beforeLate) || !sameMetadata(lead, beforeLead)) {
        continue;
      }
      if (late.playCount != beforeLate.playCount + 1 ||
          lead.playCount != beforeLead.playCount ||
          lead.playCount != late.playCount ||
          beforeLead.playCount != beforeLate.playCount + 1) {
        continue;
      }
      final lateTime = late.lastPlayedAt;
      final leadTime = lead.lastPlayedAt;
      final oldLeadTime = beforeLead.lastPlayedAt;
      if (lateTime == null ||
          leadTime == null ||
          oldLeadTime == null ||
          lateTime.isAfter(previousCapturedAt) ||
          lateTime.millisecondsSinceEpoch ~/ 1000 !=
              leadTime.millisecondsSinceEpoch ~/ 1000 ||
          leadTime.millisecondsSinceEpoch ~/ 1000 !=
              oldLeadTime.millisecondsSinceEpoch ~/ 1000) {
        continue;
      }
      if (late.playCount <= 0 ||
          lead.playCount <= 0 ||
          late.listeningSeconds ~/ late.playCount !=
              lead.listeningSeconds ~/ lead.playCount) {
        continue;
      }
      count++;
    }
  }
  return count;
}

String? _normalizedFilterSignature(String? value) {
  final normalized = value?.trim();
  return normalized == null || normalized.isEmpty ? null : normalized;
}

class TrackCounterDelta {
  const TrackCounterDelta({
    required this.id,
    required this.title,
    required this.artist,
    required this.albumTitle,
    this.albumArtist,
    required this.playDelta,
    required this.skipDelta,
    required this.listeningSecondsDelta,
  });

  final String id;
  final String title;
  final String artist;
  final String albumTitle;
  final String? albumArtist;
  final int playDelta;
  final int skipDelta;
  final int listeningSecondsDelta;

  TrackCounterDelta merge(TrackCounterDelta other) {
    return TrackCounterDelta(
      id: id,
      title: title,
      artist: artist,
      albumTitle: albumTitle,
      albumArtist: albumArtist ?? other.albumArtist,
      playDelta: playDelta + other.playDelta,
      skipDelta: skipDelta + other.skipDelta,
      listeningSecondsDelta:
          listeningSecondsDelta + other.listeningSecondsDelta,
    );
  }
}

String _trackCounterIdentity(TrackCounterSnapshot track) {
  return [
    track.title,
    track.artist,
    track.albumTitle,
  ].map(_normalizeTrackCounterIdentityPart).join('\u{1f}');
}

final _trackCounterWhitespace = RegExp(r'\s+');

String _normalizeTrackCounterIdentityPart(String value) {
  return value.trim().toLowerCase().replaceAll(_trackCounterWhitespace, ' ');
}

String snapshotDateKey(DateTime date) {
  final local = date.toLocal();
  return [
    local.year.toString().padLeft(4, '0'),
    local.month.toString().padLeft(2, '0'),
    local.day.toString().padLeft(2, '0'),
  ].join('-');
}

int _positiveDelta(int current, int previous) {
  final delta = current - previous;
  return delta < 0 ? 0 : delta;
}

DateTime _dateOnly(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

String _readString(
  Map<String, Object?> json,
  String key, {
  String fallback = '',
}) {
  final value = json[key];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return fallback;
}

String? _readNullableString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String && value.trim().isNotEmpty) {
    return value.trim();
  }
  return null;
}

int _readInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) {
    return value;
  }
  if (value is double) {
    return value.round();
  }
  return 0;
}

DateTime? _readDate(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int && value > 0) {
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is double && value > 0) {
    return DateTime.fromMillisecondsSinceEpoch(value.round());
  }
  return null;
}
