import 'dart:math' as math;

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
    this.trackCountersSortedById = false,
  });

  final String dateKey;
  final DateTime capturedAt;
  final String source;
  final int trackCount;
  final int totalPlayCount;
  final int totalSkipCount;
  final int totalListeningSeconds;
  final List<TrackCounterSnapshot> tracks;

  /// Canonical readers normalize counters by ID for efficient point lookup.
  /// Direct or external snapshots need not have this ordering.
  final bool trackCountersSortedById;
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
      trackCountersSortedById: true,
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
      trackCountersSortedById: true,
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

  /// Retained for callers that flag uncertain counts. The song-level
  /// comparison already excludes mirrored replica updates, so it stays 0.
  final int possibleDelayedDuplicatePlayCount;
  final DailyLibrarySnapshot previous;
  final DailyLibrarySnapshot current;
  final int observedDays;
  final int totalPlayDelta;
  final int totalSkipDelta;
  final int totalListeningSecondsDelta;
  final List<TrackCounterDelta> trackDeltas;

  /// How many comparisons have run in this process. Tests use it to check
  /// that a screen reads cached results instead of comparing on the UI thread.
  static int get comparisonCount => _comparisonCount;
  static int _comparisonCount = 0;

  static SnapshotDelta? compare({
    required DailyLibrarySnapshot previous,
    required DailyLibrarySnapshot current,
    bool includeTrackDeltas = true,
  }) {
    _comparisonCount++;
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
    if (!currentTracks.keys.any(previousTracks.containsKey)) return null;
    var totalPlayDelta = 0;
    var totalSkipDelta = 0;
    var totalListeningSecondsDelta = 0;
    final trackDeltasByIdentity = <String, TrackCounterDelta>{};
    final devices = math.max(
      _estimatedDeviceCount(previous),
      _estimatedDeviceCount(current),
    );
    for (final change in _counterChanges(
      previousTracks,
      currentTracks,
      previous.capturedAt,
      devices,
    )) {
      final track = change.track;
      final playDelta = change.playDelta;
      totalPlayDelta += playDelta;
      final skipDelta = change.skipDelta;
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
    );
  }
}

class _CounterChange {
  const _CounterChange(this.track, this.playDelta, this.skipDelta);

  final TrackCounterSnapshot track;
  final int playDelta;
  final int skipDelta;
}

// iCloud Music Library gives each device its own persistent ID for one song
// and syncs the song's counters to every ID, sometimes days later. Summing the
// per-ID increases therefore counts one play once per device. Treat the IDs of
// one song as replicas of a shared counter and count only the rise of their
// maximum. A lagging replica catching up cannot raise the maximum, so the sum
// of interval deltas never exceeds the song's real increase.
//
// Incomplete metadata keeps per-ID counting. A song with no more IDs than
// devices can be treated as replicas when we have no evidence of distinct
// entries. When the playback signatures link only a subset, or there are
// more IDs than devices, count those replica sets together and the other
// entries separately. The global device estimate is not a per-song bound.
Iterable<_CounterChange> _counterChanges(
  Map<String, TrackCounterSnapshot> previousTracks,
  Map<String, TrackCounterSnapshot> currentTracks,
  DateTime previousCapturedAt,
  int devices,
) sync* {
  // Only songs with a changed or newly visible counter can contribute. Find
  // them with cheap ID lookups first; normalizing every title in a large
  // library for every snapshot pair made opening the overview stall.
  final perId = <TrackCounterSnapshot>[];
  final touchedSongs = <String>{};
  final touchedTitles = <String>{};
  for (final track in currentTracks.values) {
    final baseline = previousTracks[track.id];
    final changed = baseline == null
        ? (track.lastPlayedAt?.isAfter(previousCapturedAt) ?? false)
        : track.playCount != baseline.playCount ||
              track.skipCount != baseline.skipCount;
    if (!changed) continue;
    final song = _songIdentity(track);
    if (song == null) {
      if (baseline != null) perId.add(track);
    } else {
      touchedSongs.add(song);
      touchedTitles.add(track.title);
    }
  }
  if (touchedSongs.isEmpty) {
    yield* _perIdChanges(perId, previousTracks);
    return;
  }
  // Group the other replicas of touched songs. iCloud copies a song's
  // metadata verbatim to every device, so an exact title match is a cheap
  // filter before the normalized identity is built.
  Map<String, List<TrackCounterSnapshot>> group(
    Iterable<TrackCounterSnapshot> tracks,
  ) {
    final bySong = <String, List<TrackCounterSnapshot>>{};
    for (final track in tracks) {
      if (!touchedTitles.contains(track.title)) continue;
      final song = _songIdentity(track);
      if (song != null && touchedSongs.contains(song)) {
        bySong.putIfAbsent(song, () => []).add(track);
      }
    }
    return bySong;
  }

  final previousBySong = group(previousTracks.values);
  final currentBySong = group(currentTracks.values);

  for (final MapEntry(key: song, value: group) in currentBySong.entries) {
    final baselines = <String, TrackCounterSnapshot>{
      for (final track in group) track.id: ?previousTracks[track.id],
      // An ID now filed under other metadata belongs to that other song.
      for (final track in previousBySong[song] ?? const [])
        if (currentTracks[track.id] case final now
            when now == null || _songIdentity(now) == song)
          track.id: track,
    };
    final ids = {...baselines.keys, for (final track in group) track.id};
    final replicaSets = ids.length <= 2 && ids.length <= devices
        ? const <Set<String>>[]
        : _replicaSets([...baselines.values, ...group]);
    final paired = {for (final set in replicaSets) ...set};
    if (ids.length <= devices &&
        (paired.isEmpty || paired.length == ids.length)) {
      final change = _sharedCounterChange(
        group,
        baselines,
        previousTracks,
        previousCapturedAt,
      );
      if (change != null) yield change;
      continue;
    }
    perId.addAll(group.where((track) => !paired.contains(track.id)));
    for (final set in replicaSets) {
      final change = _sharedCounterChange(
        [
          for (final track in group)
            if (set.contains(track.id)) track,
        ],
        {
          for (final MapEntry(:key, :value) in baselines.entries)
            if (set.contains(key)) key: value,
        },
        previousTracks,
        previousCapturedAt,
      );
      if (change != null) yield change;
    }
  }

  yield* _perIdChanges(perId, previousTracks);
}

/// The rise of the highest counter among [group], the replicas of one song.
_CounterChange? _sharedCounterChange(
  List<TrackCounterSnapshot> group,
  Map<String, TrackCounterSnapshot> baselines,
  Map<String, TrackCounterSnapshot> previousTracks,
  DateTime previousCapturedAt,
) {
  if (baselines.isEmpty) return null;
  // A replica missing from the previous snapshot only shows plays made in
  // this interval; older plays on it were counted by an earlier snapshot.
  final candidates = [
    for (final track in group)
      if (previousTracks.containsKey(track.id) ||
          (track.lastPlayedAt?.isAfter(previousCapturedAt) ?? false))
        track,
  ];
  if (candidates.isEmpty) return null;
  var basePlays = 0;
  int? baseSkips;
  for (final baseline in baselines.values) {
    if (baseline.playCount > basePlays) basePlays = baseline.playCount;
    if (baseSkips == null || baseline.skipCount > baseSkips) {
      baseSkips = baseline.skipCount;
    }
  }
  var lead = candidates.first;
  var skips = lead.skipCount;
  for (final track in candidates.skip(1)) {
    if (track.playCount > lead.playCount ||
        (track.playCount == lead.playCount &&
            track.skipCount > lead.skipCount)) {
      lead = track;
    }
    if (track.skipCount > skips) skips = track.skipCount;
  }
  return _CounterChange(
    lead,
    _positiveDelta(lead.playCount, basePlays),
    _positiveDelta(skips, baseSkips!),
  );
}

/// Groups IDs that recorded the same playback: an equal play count with a
/// last-played time in the same second. Replicas of one song converge to
/// that; distinct items in one library practically never share both. The
/// playing device keeps milliseconds while synced copies are whole seconds,
/// so a playback made on a device without SongBrief still links its copies.
List<Set<String>> _replicaSets(List<TrackCounterSnapshot> tracks) {
  final byPlayback = <(int, int), Set<String>>{};
  for (final track in tracks) {
    final time = track.lastPlayedAt;
    if (time == null || track.playCount <= 0) continue;
    final second =
        time.millisecondsSinceEpoch ~/ Duration.millisecondsPerSecond;
    byPlayback.putIfAbsent((track.playCount, second), () => {}).add(track.id);
  }
  final sets = <Set<String>>[];
  for (final ids in byPlayback.values) {
    if (ids.length < 2) continue;
    // Existing sets are disjoint, so absorbing every one that overlaps the
    // new IDs keeps them disjoint.
    final merged = {...ids};
    sets.removeWhere((set) {
      if (!set.any(merged.contains)) return false;
      merged.addAll(set);
      return true;
    });
    sets.add(merged);
  }
  return sets;
}

final Expando<int> _deviceCountCache = Expando('snapshotDeviceCount');

/// Approximate number of devices merged into [snapshot]. Each device records
/// its own ID for a song, so IDs per distinct song approaches the device count;
/// the few songs a library holds twice barely move the rounded ratio.
int _estimatedDeviceCount(DailyLibrarySnapshot snapshot) =>
    _deviceCountCache[snapshot] ??= () {
      final ids = <String>{};
      final songs = <(String, String, String)>{};
      for (final track in snapshot.tracks) {
        if (track.id.isEmpty) continue;
        ids.add(track.id);
        songs.add((track.title, track.artist, track.albumTitle));
      }
      if (songs.isEmpty) return 1;
      return math.max(1, (ids.length / songs.length).round());
    }();

Iterable<_CounterChange> _perIdChanges(
  List<TrackCounterSnapshot> tracks,
  Map<String, TrackCounterSnapshot> previousTracks,
) sync* {
  for (final track in tracks) {
    final baseline = previousTracks[track.id];
    if (baseline == null) continue;
    yield _CounterChange(
      track,
      _positiveDelta(
        track.playCount,
        baseline.playCount < 0 ? 0 : baseline.playCount,
      ),
      _positiveDelta(track.skipCount, baseline.skipCount),
    );
  }
}

/// A peer may be a synced counter or a separate copy of the recording.
/// Include the exact-title prefilter used by the canonical counter policy.
(String, String)? replayCounterRecordingKey(TrackCounterSnapshot selected) {
  final key = _songIdentity(selected);
  return key == null ? null : (selected.title, key);
}

bool isPossibleReplayCounterPeer(
  TrackCounterSnapshot selected,
  TrackCounterSnapshot peer,
) {
  if (selected.id == peer.id || selected.title != peer.title) return false;
  final key = replayCounterRecordingKey(selected);
  return key != null && key == replayCounterRecordingKey(peer);
}

String? _songIdentity(TrackCounterSnapshot track) {
  if (track.title.trim().isEmpty ||
      track.artist.trim().isEmpty ||
      track.albumTitle.trim().isEmpty) {
    return null;
  }
  return _trackCounterIdentity(track);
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
  final lower = value.trim().toLowerCase();
  // Most titles have single spaces only; skip the regex scan for them.
  return lower.contains('  ') ||
          lower.contains('\t') ||
          lower.contains('\n') ||
          lower.contains('\r') ||
          lower.contains('\u3000')
      ? lower.replaceAll(_trackCounterWhitespace, ' ')
      : lower;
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
