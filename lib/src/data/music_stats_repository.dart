import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/library_load_progress.dart';
import '../domain/library_overview.dart';
import '../domain/library_snapshot.dart';
import '../domain/calendar_ranking.dart';
import '../domain/library_track.dart';
import '../domain/music_library_authorization.dart';
import '../domain/music_stats_state.dart';
import '../settings/demo_library_preferences.dart';
import '../settings/library_filter_preferences.dart';
import '../settings/snapshot_preferences.dart';
import 'library_snapshot_repository.dart';
import 'music_library_channel.dart';

const _largeDemoTrackCount = int.fromEnvironment('SONGBRIEF_DEMO_TRACK_COUNT');
const _overviewBuildIsolateTrackThreshold = 700;
const _demoArtworkAssets = [
  'assets/demo_art/skyline_echo.png',
  'assets/demo_art/glass_harbor.png',
  'assets/demo_art/tableau.png',
  'assets/demo_art/subway_light.png',
  'assets/demo_art/late_bloom.png',
  'assets/demo_art/north_line.png',
  'assets/demo_art/signal_blue.png',
  'assets/demo_art/midnight_arcade.png',
];

final musicLibraryClientProvider = Provider<MusicLibraryClient>(
  (ref) => const PlatformMusicLibraryClient(),
);

// Survives repository rebuilds when filter preferences change.
final libraryTrackCatalogProvider = Provider((ref) => LibraryTrackCatalog());

class LibraryTrackCatalog {
  Map<String, LibraryTrack> _byId = const {};
  Map<String, LibraryTrack> _byAppleMusicStoreId = const {};
  Map<String, List<LibraryTrack>> _byDescription = const {};

  void replace(List<LibraryTrack> tracks) {
    _byId = {for (final track in tracks) track.id: track};
    final byStoreId = <String, LibraryTrack>{};
    final grouped = <String, List<LibraryTrack>>{};
    for (final track in tracks) {
      final storeId = _validStoreId(track.appleMusicStoreId);
      if (storeId != null) byStoreId.putIfAbsent(storeId, () => track);
      (grouped[_description(track)] ??= []).add(track);
    }
    _byAppleMusicStoreId = byStoreId;
    _byDescription = grouped;
  }

  LibraryTrack? match(LibraryTrack track) =>
      _byId[track.id] ??
      _byAppleMusicStoreId[_validStoreId(track.appleMusicStoreId)] ??
      _byDescription[_description(track)]
          ?.where((candidate) => sameHistoryTrack(candidate, track))
          .firstOrNull;

  /// Conservative identity resolution for the current player item. A supplied
  /// catalog ID is authoritative; metadata fallback requires a known, unique
  /// same-album row.
  LibraryTrack? matchPlaybackTrack(
    LibraryTrack track, {
    bool nativeId = false,
  }) {
    if (nativeId) return _byId[track.id];
    final storeId = _validStoreId(track.appleMusicStoreId);
    if (storeId != null) return _byAppleMusicStoreId[storeId];
    final byId = _byId[track.id];
    if (byId != null) return byId;
    final album = _normalizedAlbum(track.albumTitle);
    if (album.isEmpty) return null;
    final matches =
        (_byDescription[_description(track)] ?? const <LibraryTrack>[])
            .where(
              (candidate) => _normalizedAlbum(candidate.albumTitle) == album,
            )
            .toList(growable: false);
    return matches.length == 1 ? matches.single : null;
  }

  /// A synthetic now-playing id omits the album; it is not a ledger key
  /// that can identify a release by itself.
  LibraryTrack? matchSupplementalHistoryTrack(LibraryTrack track) {
    final store = _validStoreId(track.appleMusicStoreId);
    if (store != null) return _byAppleMusicStoreId[store];
    if (!isWeakNowPlayingHistoryId(track.id)) {
      final idMatch = _byId[track.id];
      if (idMatch != null) return idMatch;
    }
    final album = _normalizedAlbum(track.albumTitle);
    if (album.isEmpty) return null;
    return _byDescription[_description(track)]
        ?.where((candidate) => _normalizedAlbum(candidate.albumTitle) == album)
        .singleOrNull;
  }

  static String _normalizedAlbum(String value) {
    final album = value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return album == 'unknown album' ? '' : album;
  }

  static String? _validStoreId(String? value) {
    return validAppleMusicCatalogId(value);
  }

  static String _description(LibraryTrack track) {
    String normalized(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return '${normalized(track.artist)}\u0000${normalized(track.title)}';
  }
}

final musicStatsRepositoryProvider = Provider<MusicStatsRepository>((ref) {
  return MusicStatsRepository(
    ref.watch(musicLibraryClientProvider),
    ref.watch(librarySnapshotRepositoryProvider),
    snapshotRecordingEnabled: ref.watch(snapshotRecordingProvider),
    cloudSyncEnabled: ref.watch(snapshotCloudSyncProvider),
    temporaryDemoLibraryEnabled: ref.watch(temporaryDemoLibraryProvider),
    libraryFilters: ref.watch(libraryFilterPreferencesProvider),
    libraryCatalog: ref.watch(libraryTrackCatalogProvider),
  );
});

class MusicStatsRepository {
  const MusicStatsRepository(
    this._client,
    this._snapshotRepository, {
    this.snapshotRecordingEnabled = true,
    this.cloudSyncEnabled = true,
    this.temporaryDemoLibraryEnabled = false,
    this.libraryFilters,
    this.libraryCatalog,
  });

  final MusicLibraryClient _client;
  final LibrarySnapshotRepository _snapshotRepository;
  final bool snapshotRecordingEnabled;
  final bool cloudSyncEnabled;
  final bool temporaryDemoLibraryEnabled;
  final LibraryFilterPreferences? libraryFilters;
  final LibraryTrackCatalog? libraryCatalog;

  LibraryTrack? libraryTrackMatching(LibraryTrack track) =>
      libraryCatalog?.match(track);

  LibraryTrack? playbackTrackMatching(
    LibraryTrack track, {
    bool nativeId = false,
  }) => libraryCatalog?.matchPlaybackTrack(track, nativeId: nativeId);

  Future<List<LibraryTrack>> fetchRecentlyPlayedTracks() async {
    final client = _client;
    if (!_isIosMusicRuntime || client is! RecentlyPlayedMusicLibraryClient) {
      return const [];
    }
    return (await (client as RecentlyPlayedMusicLibraryClient)
            .fetchRecentlyPlayedTracks())
        .map((track) => track.copyWith(playCount: 0, skipCount: 0))
        .toList(growable: false);
  }

  Future<void> ensureSnapshotRefreshScheduled() async {
    if (!_isIosMusicRuntime) {
      return;
    }
    await _client.scheduleSnapshotRefresh();
  }

  Future<void> rescheduleSnapshotRefresh() async {
    if (!_isIosMusicRuntime) {
      return;
    }
    await _client.rescheduleSnapshotRefresh();
  }

  Future<SnapshotRefreshDiagnostics> snapshotRefreshDiagnostics() async {
    if (!_isIosMusicRuntime) {
      return const SnapshotRefreshDiagnostics.unsupported();
    }
    return _client.snapshotRefreshDiagnostics();
  }

  Future<String?> exportSnapshotRefreshLogs() async {
    if (!_isIosMusicRuntime) {
      return null;
    }
    return _client.exportSnapshotRefreshLogs();
  }

  Future<MusicStatsState> load({
    bool requestAccess = false,
    LibraryLoadProgressCallback? onProgress,
    void Function(MusicStatsState state)? onOverviewReady,
  }) async {
    if (!_isIosMusicRuntime) {
      return _buildDemoState(MusicLibraryAuthorizationStatus.unsupported);
    }

    var stages = <LibraryLoadStage>[];
    int? trackCount;
    void report(LibraryLoadStage stage) {
      onProgress?.call(
        LibraryLoadProgress(
          stage: stage,
          step: stages.isEmpty ? 1 : stages.indexOf(stage) + 1,
          totalSteps: stages.length,
          trackCount: trackCount,
        ),
      );
    }

    report(LibraryLoadStage.checkingAccess);
    final status = requestAccess
        ? await _client.requestAuthorization()
        : await _client.authorizationStatus();

    if (!status.canReadLibrary) {
      if (temporaryDemoLibraryEnabled) {
        stages = [
          LibraryLoadStage.checkingAccess,
          LibraryLoadStage.buildingOverview,
        ];
        report(LibraryLoadStage.buildingOverview);
        return _buildDemoState(status);
      }
      stages = [
        LibraryLoadStage.checkingAccess,
        LibraryLoadStage.loadingHistory,
      ];
      report(LibraryLoadStage.loadingHistory);
      return MusicStatsState(
        authorizationStatus: status,
        overview: LibraryOverview.empty(isDemo: false),
        snapshotHistory: await _snapshotRepository.loadHistory(),
        snapshotRecordingEnabled: snapshotRecordingEnabled,
        lastDataRefreshAt: DateTime.now(),
      );
    }

    stages = [
      LibraryLoadStage.checkingAccess,
      LibraryLoadStage.fetchingTracks,
      LibraryLoadStage.buildingOverview,
      if (snapshotRecordingEnabled) LibraryLoadStage.savingSnapshot,
      LibraryLoadStage.loadingHistory,
    ];
    report(LibraryLoadStage.fetchingTracks);
    final allTracks = await _client.fetchTracks();
    libraryCatalog?.replace(allTracks);
    final tracks = _filteredTracks(allTracks);
    if (tracks.isEmpty && temporaryDemoLibraryEnabled) {
      stages = [
        LibraryLoadStage.checkingAccess,
        LibraryLoadStage.fetchingTracks,
        LibraryLoadStage.buildingOverview,
      ];
      report(LibraryLoadStage.buildingOverview);
      return _buildDemoState(status);
    }

    if (tracks.isEmpty) stages.remove(LibraryLoadStage.savingSnapshot);
    if (snapshotRecordingEnabled) {
      await _client.scheduleSnapshotRefresh();
    }
    trackCount = tracks.length;
    report(LibraryLoadStage.buildingOverview);
    final overview = await _buildLibraryOverview(tracks, isDemo: false);
    onOverviewReady?.call(
      MusicStatsState(
        authorizationStatus: status,
        overview: overview,
        snapshotHistory: SnapshotHistory.empty,
        snapshotRecordingEnabled: snapshotRecordingEnabled,
        lastDataRefreshAt: DateTime.now(),
      ),
    );
    final SnapshotHistory snapshotHistory;
    if (snapshotRecordingEnabled && tracks.isNotEmpty) {
      report(LibraryLoadStage.savingSnapshot);
      snapshotHistory = await _snapshotRepository.recordSnapshot(
        overview,
        filterSignature: libraryFilters?.snapshotSignature,
        onHistoryLoadStarted: () => report(LibraryLoadStage.loadingHistory),
      );
    } else {
      report(LibraryLoadStage.loadingHistory);
      snapshotHistory = await _snapshotRepository.loadHistory();
    }
    return MusicStatsState(
      authorizationStatus: status,
      overview: overview,
      snapshotHistory: snapshotHistory,
      snapshotRecordingEnabled: snapshotRecordingEnabled,
      lastDataRefreshAt: DateTime.now(),
    );
  }

  Future<MusicStatsState> _buildDemoState(
    MusicLibraryAuthorizationStatus authorizationStatus,
  ) async {
    final tracks = _largeDemoTrackCount > 0
        ? _largeSampleTracks(_largeDemoTrackCount)
        : _sampleTracks();
    final filteredTracks = _filteredTracks(tracks);
    final overview = await _buildLibraryOverview(filteredTracks, isDemo: true);
    return MusicStatsState(
      authorizationStatus: authorizationStatus,
      overview: overview,
      snapshotHistory: snapshotRecordingEnabled
          ? _sampleSnapshotHistory(overview)
          : SnapshotHistory.empty,
      snapshotRecordingEnabled: snapshotRecordingEnabled,
      lastDataRefreshAt: DateTime.now(),
    );
  }

  Future<Uint8List?> fetchArtwork(String trackId, {int size = 640}) {
    if (!_isIosMusicRuntime) {
      return Future<Uint8List?>.value();
    }
    return _client.fetchArtwork(trackId, size: size);
  }

  Future<String?> fetchLyrics(String trackId) {
    if (!_isIosMusicRuntime) {
      return Future<String?>.value();
    }
    return _client.fetchLyrics(trackId);
  }

  Future<bool> openAppSettings() {
    if (!_isIosMusicRuntime) {
      return Future.value(false);
    }
    return _client.openAppSettings();
  }

  Future<MusicPlaybackSnapshot?> currentPlayback() {
    if (!_isIosMusicRuntime) {
      return Future<MusicPlaybackSnapshot?>.value();
    }
    return _client.currentPlayback();
  }

  Stream<MusicPlaybackSnapshot> playbackEvents() {
    if (!_isIosMusicRuntime) {
      return const Stream<MusicPlaybackSnapshot>.empty();
    }
    return _client.playbackEvents();
  }

  Future<void> playTrack(String trackId) {
    if (!_isIosMusicRuntime) {
      return Future.value();
    }
    return _client.playTrack(trackId);
  }

  Future<void> play() {
    if (!_isIosMusicRuntime) {
      return Future.value();
    }
    return _client.play();
  }

  Future<void> pause() {
    if (!_isIosMusicRuntime) {
      return Future.value();
    }
    return _client.pause();
  }

  Future<void> skipToNext() {
    if (!_isIosMusicRuntime) {
      return Future.value();
    }
    return _client.skipToNext();
  }

  Future<void> skipToPrevious() {
    if (!_isIosMusicRuntime) {
      return Future.value();
    }
    return _client.skipToPrevious();
  }

  Future<SnapshotHistory> recordSnapshot(LibraryOverview overview) {
    if (!snapshotRecordingEnabled) {
      return _snapshotRepository.loadHistory();
    }
    if (!_isIosMusicRuntime || overview.isDemo) {
      return Future.value(SnapshotHistory.empty);
    }
    return _snapshotRepository.recordSnapshot(
      overview,
      filterSignature: libraryFilters?.snapshotSignature,
    );
  }

  Future<SnapshotHistory> deleteSnapshotsOlderThan(DateTime cutoff) async {
    await _propagateCloudDeletion(olderThanDateKey: snapshotDateKey(cutoff));
    if (_isIosMusicRuntime) {
      return _snapshotRepository.loadHistory();
    }
    final history = await _snapshotRepository.deleteSnapshotsOlderThan(cutoff);
    return history;
  }

  Future<SnapshotHistory> clearSnapshotHistory() async {
    await _propagateCloudDeletion();
    // Native deletion applies its cutoff atomically. A later background capture
    // must survive even if it completes before this platform call returns.
    if (_isIosMusicRuntime) {
      return _snapshotRepository.loadHistory();
    }
    final history = await _snapshotRepository.clearHistory();
    return history;
  }

  bool get canSyncCloudSnapshots =>
      _isIosMusicRuntime && snapshotRecordingEnabled && cloudSyncEnabled;

  /// Merges local and iCloud snapshot histories. Returns null when cloud
  /// sync does not apply to this runtime or configuration.
  Future<SnapshotSyncResult?> syncCloudSnapshots() async {
    if (!canSyncCloudSnapshots) {
      return null;
    }
    try {
      return await _client.syncSnapshotHistory();
    } on Object {
      return const SnapshotSyncResult(status: SnapshotSyncStatus.error);
    }
  }

  Future<SnapshotHistory> loadCalendarPeriodHistory(
    CalendarPeriod period, {
    required SnapshotHistory displayedHistory,
    required bool isDemo,
  }) {
    // Non-iOS demo / injected widget fixtures have no native persistent store.
    if (isDemo || !_isIosMusicRuntime) {
      return Future.value(calendarPeriodHistory(displayedHistory, period));
    }
    return _snapshotRepository.loadPeriodHistory(period);
  }

  Future<SnapshotHistory> loadSnapshotHistory() {
    return _snapshotRepository.loadHistory();
  }

  Future<void> _propagateCloudDeletion({String? olderThanDateKey}) async {
    if (!_isIosMusicRuntime) {
      return;
    }
    // Finish legacy migration before native code establishes the deletion
    // cutoff, so a later load cannot restore records from old preferences.
    await _snapshotRepository.loadHistory();
    final result = await _client.deleteCloudSnapshots(
      olderThanDateKey: olderThanDateKey,
    );
    // Local deletion must not depend on iCloud: native code applies it first
    // and defers the cloud push when the account is unavailable.
    if (!result.localDeletionCompleted) {
      throw SnapshotCloudDeletionException(result.status);
    }
  }

  List<LibraryTrack> _filteredTracks(List<LibraryTrack> tracks) {
    return libraryFilters?.apply(tracks) ?? tracks;
  }

  List<LibraryTrack> _sampleTracks() {
    final now = DateTime.now();
    return [
      LibraryTrack(
        id: 'demo-1',
        title: 'Skyline Echo',
        artist: 'Nami Arata',
        albumTitle: 'Night Transit',
        genre: 'Electronic',
        artworkAsset: 'assets/demo_art/skyline_echo.png',
        releaseDate: DateTime(2021, 5, 14),
        duration: const Duration(minutes: 4, seconds: 12),
        playCount: 184,
        skipCount: 3,
        lastPlayedAt: now.subtract(const Duration(hours: 3)),
        lyrics:
            'City lights are waking slow\n'
            'Footsteps keep the meter low\n'
            'Every window hums along\n'
            'To the skyline echo song',
        playlistNames: const ['Late Night Focus', 'Recently Played'],
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'demo-2',
        title: 'Glass Harbor',
        artist: 'Nami Arata',
        albumTitle: 'Night Transit',
        genre: 'Electronic',
        artworkAsset: 'assets/demo_art/glass_harbor.png',
        releaseDate: DateTime(2021, 5, 14),
        duration: const Duration(minutes: 3, seconds: 45),
        playCount: 162,
        skipCount: 8,
        lastPlayedAt: now.subtract(const Duration(days: 1, hours: 2)),
        playlistNames: const ['Late Night Focus', 'Harbor Walk'],
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'demo-3',
        title: 'Tableau',
        artist: 'The Pale Keys',
        albumTitle: 'Still Frames',
        genre: 'Indie Rock',
        artworkAsset: 'assets/demo_art/tableau.png',
        releaseDate: DateTime(2018, 10, 2),
        duration: const Duration(minutes: 5, seconds: 6),
        playCount: 147,
        skipCount: 11,
        lastPlayedAt: now.subtract(const Duration(days: 2)),
        lyrics:
            'Hold the frame and let it breathe\n'
            'Quiet colors underneath\n'
            'Nothing moves and nothing stays',
        playlistNames: const ['Recently Played', 'Studio Notes'],
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'demo-4',
        title: 'Subway Light',
        artist: 'The Pale Keys',
        albumTitle: 'Still Frames',
        genre: 'Indie Rock',
        artworkAsset: 'assets/demo_art/subway_light.png',
        releaseDate: DateTime(2018, 10, 2),
        duration: const Duration(minutes: 3, seconds: 28),
        playCount: 121,
        skipCount: 40,
        lastPlayedAt: now.subtract(const Duration(days: 4)),
        playlistNames: const ['City Pop Tests'],
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'demo-5',
        title: 'Late Bloom',
        artist: 'Mika Seno',
        albumTitle: 'Small Signals',
        genre: 'Pop',
        artworkAsset: 'assets/demo_art/late_bloom.png',
        releaseDate: DateTime(2024, 2, 9),
        duration: const Duration(minutes: 4, seconds: 2),
        playCount: 116,
        skipCount: 5,
        lastPlayedAt: now.subtract(const Duration(days: 118)),
        lyrics:
            'Small signals find their way\n'
            'Through the ordinary day',
        playlistNames: const ['Morning Rotation'],
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'demo-6',
        title: 'North Line',
        artist: 'Mika Seno',
        albumTitle: 'Small Signals',
        genre: 'Pop',
        artworkAsset: 'assets/demo_art/north_line.png',
        releaseDate: DateTime(2024, 2, 9),
        duration: const Duration(minutes: 2, seconds: 58),
        playCount: 96,
        skipCount: 1,
        lastPlayedAt: now.subtract(const Duration(days: 9)),
        playlistNames: const ['Morning Rotation', 'Train Window'],
        isCloudItem: false,
      ),
      LibraryTrack(
        id: 'demo-7',
        title: 'Signal Blue',
        artist: 'Kite Room',
        albumTitle: 'Afterimage',
        genre: 'Ambient',
        artworkAsset: 'assets/demo_art/signal_blue.png',
        releaseDate: DateTime(2015, 7, 24),
        duration: const Duration(minutes: 6, seconds: 18),
        playCount: 78,
        skipCount: 0,
        lastPlayedAt: now.subtract(const Duration(days: 142)),
        playlistNames: const ['Train Window'],
        isCloudItem: false,
      ),
    ];
  }

  List<LibraryTrack> _largeSampleTracks(int count) {
    final safeCount = count < 1 ? 1 : count;
    final now = DateTime.now();
    final artists = safeCount < 20 ? safeCount : safeCount ~/ 20;
    final albums = safeCount < 10 ? safeCount : safeCount ~/ 10;
    const genres = [
      'Electronic',
      'Indie Rock',
      'Pop',
      'Ambient',
      'Jazz',
      'Classical',
      'Hip-Hop',
      'Soundtrack',
      'Folk',
      'Metal',
    ];

    return List.generate(safeCount, (index) {
      final artistIndex = index % artists;
      final albumIndex = index % albums;
      final genre = genres[index % genres.length];
      final playCount = (safeCount - index) % 400 + (index % 17);
      final skipCount = index % 31;
      final playlistBase = index % 1000;
      return LibraryTrack(
        id: 'large-demo-$index',
        title: 'Demo Track ${index.toString().padLeft(5, '0')}',
        artist: 'Demo Artist ${artistIndex.toString().padLeft(4, '0')}',
        albumTitle: 'Demo Album ${albumIndex.toString().padLeft(4, '0')}',
        albumArtist: 'Demo Artist ${artistIndex.toString().padLeft(4, '0')}',
        genre: genre,
        artworkAsset: _demoArtworkAssets[index % _demoArtworkAssets.length],
        releaseDate: DateTime(1975 + index % 50, index % 12 + 1, 1),
        duration: Duration(minutes: 2 + index % 5, seconds: index % 60),
        playCount: playCount,
        skipCount: skipCount,
        lastPlayedAt: index % 5 == 0
            ? null
            : now.subtract(Duration(hours: index % 720)),
        playlistNames: [
          'Playlist ${playlistBase.toString().padLeft(4, '0')}',
          'Mood ${(playlistBase % 80).toString().padLeft(2, '0')}',
          if (index % 3 == 0)
            'Rotation ${(playlistBase % 40).toString().padLeft(2, '0')}',
        ],
        isCloudItem: index % 7 == 0,
      );
    }, growable: false);
  }

  SnapshotHistory _sampleSnapshotHistory(LibraryOverview overview) {
    const snapshotDays = 90;
    final today = DateTime.now();
    final todayStart = DateTime(today.year, today.month, today.day, 6);
    // Compute each track's daily counters once. A historical snapshot needs
    // counters, not a fresh set of rankings, search indexes and playlist maps.
    final plays = [
      for (var i = 0; i < overview.tracks.length; i++)
        _demoCounters(
          overview.tracks[i].playCount,
          _demoPlayDeltas(
            trackIndex: i,
            current: overview.tracks[i].playCount,
            days: snapshotDays,
          ),
          snapshotDays,
        ),
    ];
    final skips = [
      for (var i = 0; i < overview.tracks.length; i++)
        _demoCounters(
          overview.tracks[i].skipCount,
          _demoSkipDeltas(
            trackIndex: i,
            current: overview.tracks[i].skipCount,
            days: snapshotDays,
          ),
          snapshotDays,
        ),
    ];
    final snapshots = <DailyLibrarySnapshot>[];
    for (var dayIndex = 0; dayIndex < snapshotDays; dayIndex++) {
      final day = todayStart.subtract(
        Duration(days: snapshotDays - 1 - dayIndex),
      );
      var totalPlays = 0;
      var totalSkips = 0;
      var totalSeconds = 0;
      final counters = <TrackCounterSnapshot>[];
      for (var i = 0; i < overview.tracks.length; i++) {
        final track = overview.tracks[i];
        final playCount = plays[i][dayIndex];
        final skipCount = skips[i][dayIndex];
        final seconds = track.duration.inSeconds * playCount;
        totalPlays += playCount;
        totalSkips += skipCount;
        totalSeconds += seconds;
        counters.add(
          TrackCounterSnapshot(
            id: track.id,
            title: track.title,
            artist: track.artist,
            albumTitle: track.albumTitle,
            albumArtist: track.albumArtist,
            genre: track.genre,
            playCount: playCount,
            skipCount: skipCount,
            listeningSeconds: seconds,
            lastPlayedAt: track.lastPlayedAt,
          ),
        );
      }
      counters.sort((a, b) => a.id.compareTo(b.id));
      snapshots.add(
        DailyLibrarySnapshot(
          dateKey: snapshotDateKey(day),
          capturedAt: day,
          source: 'demo',
          trackCount: overview.totalTracks,
          totalPlayCount: totalPlays,
          totalSkipCount: totalSkips,
          totalListeningSeconds: totalSeconds,
          tracks: List.unmodifiable(counters),
        ),
      );
    }
    return SnapshotHistory(snapshots: List.unmodifiable(snapshots));
  }

  List<int> _demoCounters(int current, List<int> deltas, int days) {
    final counters = List<int>.filled(days, current);
    var value = current;
    for (var i = days - 2; i >= 0; i--) {
      if (i < deltas.length) value -= deltas[i];
      counters[i] = value < 0 ? 0 : value;
    }
    return counters;
  }

  List<int> _demoPlayDeltas({
    required int trackIndex,
    required int current,
    required int days,
  }) {
    if (days <= 1 || current <= 0) {
      return const <int>[];
    }
    final raw = List<int>.generate(days - 1, (dayIndex) {
      final weekdayPulse = dayIndex % 7 == 5 || dayIndex % 7 == 6 ? 1 : 0;
      final releasePush = trackIndex % 9 == 0 && dayIndex > days - 28 ? 2 : 0;
      final rediscoveryWave =
          trackIndex % 11 == 4 && dayIndex > 16 && dayIndex < 36 ? 2 : 0;
      final steadyFavorite = trackIndex < 8 && (dayIndex + trackIndex) % 3 == 0
          ? 1
          : 0;
      final longTail = trackIndex >= 8 && (dayIndex + trackIndex) % 17 == 0
          ? 1
          : 0;
      return weekdayPulse +
          releasePush +
          rediscoveryWave +
          steadyFavorite +
          longTail;
    });
    return _fitDeltasToCurrent(raw, current);
  }

  List<int> _demoSkipDeltas({
    required int trackIndex,
    required int current,
    required int days,
  }) {
    if (days <= 1 || current <= 0) {
      return const <int>[];
    }
    final raw = List<int>.generate(days - 1, (dayIndex) {
      if (trackIndex % 13 == 3 && dayIndex % 9 == 0) {
        return 2;
      }
      if (trackIndex % 5 == 1 && dayIndex % 14 == 0) {
        return 1;
      }
      return 0;
    });
    return _fitDeltasToCurrent(raw, current);
  }

  List<int> _fitDeltasToCurrent(List<int> raw, int current) {
    final total = raw.fold<int>(0, (sum, value) => sum + value);
    if (total <= current) {
      return raw;
    }
    var remaining = current;
    final fitted = <int>[];
    for (final value in raw) {
      if (remaining <= 0) {
        fitted.add(0);
      } else if (value <= remaining) {
        fitted.add(value);
        remaining -= value;
      } else {
        fitted.add(remaining);
        remaining = 0;
      }
    }
    return List<int>.unmodifiable(fitted);
  }
}

class SnapshotCloudDeletionException implements Exception {
  const SnapshotCloudDeletionException(this.status);

  final SnapshotSyncStatus status;

  @override
  String toString() => 'Snapshot cloud deletion failed: ${status.name}';
}

bool get _isIosMusicRuntime {
  return !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
}

Future<LibraryOverview> _buildLibraryOverview(
  List<LibraryTrack> tracks, {
  required bool isDemo,
}) {
  if (tracks.length < _overviewBuildIsolateTrackThreshold) {
    return Future.value(LibraryOverview.fromTracks(tracks, isDemo: isDemo));
  }
  return compute(
    _buildLibraryOverviewInIsolate,
    _LibraryOverviewBuildInput(tracks: tracks, isDemo: isDemo),
  );
}

LibraryOverview _buildLibraryOverviewInIsolate(
  _LibraryOverviewBuildInput input,
) {
  return LibraryOverview.fromTracks(input.tracks, isDemo: input.isDemo);
}

class _LibraryOverviewBuildInput {
  const _LibraryOverviewBuildInput({
    required this.tracks,
    required this.isDemo,
  });

  final List<LibraryTrack> tracks;
  final bool isDemo;
}
