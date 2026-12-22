import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/data/library_snapshot_repository.dart';
import 'package:songbrief/src/data/music_library_channel.dart';
import 'package:songbrief/src/data/music_stats_repository.dart';
import 'package:songbrief/src/domain/library_load_progress.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/domain/song_replay_history.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/library_filter_preferences.dart';
import 'package:songbrief/src/settings/music_data_preferences_storage.dart';

const _librarySong = LibraryTrack(
  id: 'library-1',
  title: 'Library Song',
  artist: 'Library Artist',
  albumTitle: 'Library Album',
  duration: Duration(minutes: 3),
  playCount: 4,
  skipCount: 0,
  isCloudItem: false,
  genre: 'Excluded Genre',
  playlistNames: ['Excluded Playlist'],
);

void main() {
  test('native playback snapshot preserves numeric native ID provenance', () {
    final snapshot = MusicPlaybackSnapshot.fromPlatformValue({
      'trackId': '1234567890',
      'isPlaying': true,
      'title': 'Same Song',
      'artist': 'Same Artist',
      'albumTitle': 'Album',
    });
    expect(snapshot?.trackId, '1234567890');
    expect(snapshot?.trackIdIsLibraryId, isTrue);
  });

  test('playback identity does not cross known native song IDs', () {
    const album = LibraryTrack(
      id: '1234567890',
      title: 'Same Song',
      artist: 'Same Artist',
      albumTitle: 'Album',
      duration: Duration(minutes: 3),
      playCount: 0,
      skipCount: 0,
      isCloudItem: false,
    );
    const single = LibraryTrack(
      id: '1234567891',
      title: 'Same Song',
      artist: 'Same Artist',
      albumTitle: 'Single',
      duration: Duration(minutes: 3),
      playCount: 0,
      skipCount: 0,
      isCloudItem: false,
    );
    const nativePlayback = PlaybackState(
      activeTrackId: '1234567890',
      activeTrackIdIsLibraryId: true,
      nowPlaying: album,
    );
    expect(nativePlayback.isTrackActive('1234567891', track: single), isFalse);
    expect(nativePlayback.isTrackActive('1234567890', track: album), isTrue);
  });

  test('native persistent ID wins over a matching catalog alias', () async {
    final catalog = LibraryTrackCatalog()
      ..replace([
        LibraryTrack(
          id: '1234567890',
          title: 'Library Song',
          artist: 'Library Artist',
          albumTitle: 'Library Album',
          appleMusicStoreId: '456789',
          duration: const Duration(minutes: 3),
          playCount: 1,
          skipCount: 0,
          isCloudItem: false,
        ),
      ]);
    final repository = _FakeMusicStatsRepository(
      libraryCatalog: catalog,
      currentPlaybackOverride: MusicPlaybackSnapshot.fromPlatformValue({
        'trackId': '9999999999',
        'trackIdIsLibraryId': true,
        'appleMusicStoreId': '456789',
        'isPlaying': true,
        'title': 'Library Song',
        'artist': 'Library Artist',
        'albumTitle': 'Library Album',
      }),
    );
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await container.read(playbackControllerProvider.notifier).syncWithPlayer();
    final state = container.read(playbackControllerProvider);
    expect(state.activeTrackId, '9999999999');
    expect(state.nowPlaying?.id, '9999999999');
    expect(state.activeTrackIdIsLibraryId, isTrue);
  });

  test('catalog playback fallback requires a matching known album', () {
    const album = LibraryTrack(
      id: 'library-album',
      title: 'Same Song',
      artist: 'Same Artist',
      albumTitle: 'Album',
      appleMusicStoreId: '123456',
      duration: Duration(minutes: 3),
      playCount: 0,
      skipCount: 0,
      isCloudItem: false,
    );
    const single = LibraryTrack(
      id: 'library-single',
      title: 'Same Song',
      artist: 'Same Artist',
      albumTitle: 'Single',
      appleMusicStoreId: '654321',
      duration: Duration(minutes: 3),
      playCount: 0,
      skipCount: 0,
      isCloudItem: false,
    );
    const catalogPlayback = PlaybackState(
      activeTrackId: '123456',
      nowPlaying: LibraryTrack(
        id: '123456',
        appleMusicStoreId: '123456',
        title: 'Same Song',
        artist: 'Same Artist',
        albumTitle: 'Album',
        duration: Duration(minutes: 3),
        playCount: 0,
        skipCount: 0,
        isCloudItem: false,
      ),
    );
    expect(
      catalogPlayback.isTrackActive('library-album', track: album),
      isTrue,
    );
    expect(
      catalogPlayback.isTrackActive('library-single', track: single),
      isFalse,
    );
  });

  test('an external edition with a conflicting catalog ID remains outside the library', () async {
    const library = LibraryTrack(
      id: '42',
      title: 'Song',
      artist: 'Artist',
      albumTitle: 'Album',
      appleMusicStoreId: '456789',
      duration: Duration(minutes: 3),
      playCount: 2,
      skipCount: 0,
      isCloudItem: false,
    );
    final catalog = LibraryTrackCatalog()..replace([library]);
    final repository = _FakeMusicStatsRepository(
      libraryCatalog: catalog,
      overview: LibraryOverview.fromTracks([library], isDemo: false),
      currentPlaybackOverride: MusicPlaybackSnapshot.fromPlatformValue({
        'appleMusicStoreId': '789012',
        'isPlaying': true,
        'title': library.title,
        'artist': library.artist,
        'albumTitle': library.albumTitle,
      }),
    );
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await container.read(musicStatsControllerProvider.future);
    final controller = container.read(playbackControllerProvider.notifier);
    await controller.syncWithPlayer();
    final state = container.read(playbackControllerProvider);
    expect(state.nowPlaying?.appleMusicStoreId, '789012');
    expect(state.isTrackPlaying(library.id, track: library), isFalse);
    expect(
      container
          .read(visibleOutsideLibraryPlaysProvider)
          .single
          .appleMusicStoreId,
      '789012',
    );
    expect(uniqueHistoryTracks([state.nowPlaying!, library]), hasLength(2));
    await controller.toggleTrack(library.id);
    expect(repository.playTrackCalls, 1);
    expect(repository.pauseCalls, 0);
  });

  test(
    'external ID uses library identity and pauses without replacing queue',
    () async {
      final repository = _FakeMusicStatsRepository(
        overview: LibraryOverview.fromTracks([_librarySong], isDemo: false),
        currentPlaybackOverride: MusicPlaybackSnapshot.fromPlatformValue({
          'trackId': 'external-99',
          'trackIdIsLibraryId': false,
          'isPlaying': true,
          'title': 'Library Song',
          'artist': 'Library Artist',
          'albumTitle': 'Library Album',
        }),
      );
      final container = ProviderContainer(
        overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      await container.read(musicStatsControllerProvider.future);
      final controller = container.read(playbackControllerProvider.notifier);
      await controller.syncWithPlayer();
      final state = container.read(playbackControllerProvider);
      expect(state.activeTrackId, 'library-1');
      expect(state.nowPlaying?.playCount, 4);
      expect(state.isTrackPlaying('library-1'), isTrue);
      await controller.toggleTrack('library-1');
      expect(repository.pauseCalls, 1);
      expect(repository.playTrackCalls, 0);
      expect(container.read(outsideLibraryPlaysProvider), isEmpty);
    },
  );

  for (final excludedId in ['library-1', 'external-99']) {
    test(
      'excluded library song $excludedId is not saved as outside history',
      () async {
        final catalog = LibraryTrackCatalog()..replace([_librarySong]);
        final repository = _FakeMusicStatsRepository(
          libraryCatalog: catalog,
          overview: LibraryOverview.empty(isDemo: false),
          currentPlaybackOverride: MusicPlaybackSnapshot.fromPlatformValue({
            'trackId': excludedId,
            'trackIdIsLibraryId': false,
            'isPlaying': true,
            'title': 'Library Song',
            'artist': 'Library Artist',
            'albumTitle': 'Library Album',
          }),
        );
        final container = ProviderContainer(
          overrides: [
            musicStatsRepositoryProvider.overrideWithValue(repository),
          ],
        );
        addTearDown(container.dispose);
        await container.read(musicStatsControllerProvider.future);
        container
            .read(libraryFilterPreferencesProvider.notifier)
            .addExcludedGenre('Excluded Genre');
        await container
            .read(playbackControllerProvider.notifier)
            .syncWithPlayer();
        expect(container.read(outsideLibraryPlaysProvider), isEmpty);
        expect(repository.loadCalls, 1);
      },
    );
  }

  test(
    'a repeated outside-library observation stays undated after restore',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      ProviderContainer open() => ProviderContainer(
        overrides: [
          musicDataSharedPreferencesProvider.overrideWithValue(preferences),
        ],
      );
      final first = open();
      final controller = first.read(outsideLibraryPlaysProvider.notifier);
      final start = DateTime(2026, 2, 1, 12, 15, 11, 500, 791);
      final later = start.add(const Duration(seconds: 30));
      controller.record(_librarySong, at: start);
      controller.record(_librarySong, at: later);
      expect(
        first
            .read(outsideLibraryPlaysProvider)
            .single
            .lastPlayedAtIsObservation,
        isTrue,
      );
      first.dispose();
      final restored = open();
      addTearDown(restored.dispose);
      final row = restored.read(outsideLibraryPlaysProvider).single;
      final ledger = restored.read(supplementalHistoryProvider);
      final replay = projectSongReplayHistory(
        track: row,
        history: SnapshotHistory.empty,
        events: ledger.calendarEvents,
      );
      expect(row.lastPlayedAtIsObservation, isTrue);
      expect(
        row.lastPlayedAt,
        DateTime.fromMillisecondsSinceEpoch(later.millisecondsSinceEpoch),
      );
      expect(replay.exact, isEmpty);
      expect(replay.observed, hasLength(1));
    },
  );

  test(
    'a newer outside observation uses the ledger source of the displayed count',
    () async {
      final repository = _FakeMusicStatsRepository(
        overview: LibraryOverview.empty(isDemo: false),
      );
      final container = ProviderContainer(
        overrides: [
          musicStatsRepositoryProvider.overrideWithValue(repository),
          musicDataPreferencesFallbackProvider.overrideWithValue(
            Future.value(null),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(musicStatsControllerProvider.future);
      final time = DateTime(2026, 1, 18, 12);
      const display = _librarySong;
      final stored = LibraryTrack(
        id: 'ledger-id',
        title: display.title,
        albumTitle: display.albumTitle,
        artist: display.artist,
        appleMusicStoreId: '123',
        duration: display.duration,
        playCount: 0,
        skipCount: 0,
        isCloudItem: true,
        lastPlayedAt: time,
      );
      container.read(supplementalHistoryProvider.notifier).ingest([stored]);
      container
          .read(outsideLibraryPlaysProvider.notifier)
          .record(display, at: time.add(const Duration(days: 1)));
      final visible = container.read(visibleOutsideLibraryPlaysProvider).single;
      final matched = container
          .read(outsideHistoryCounterCatalogProvider)
          .matchPlaybackTrack(visible);
      expect(visible.id, display.id);
      expect(visible.lastPlayedAtIsObservation, isTrue);
      expect(visible.playCount, 1);
      expect(matched?.id, stored.id);
      final replay = projectSongReplayHistory(
        track: visible,
        history: SnapshotHistory.empty,
        events: container.read(supplementalHistoryProvider).calendarEvents,
        resolvedAlias: matched,
      );
      expect(replay.exact.map((event) => event.playedAt), [time.toUtc()]);
    },
  );

  test('an unidentified outside song cannot borrow dates from either known release', () async {
    final repository = _FakeMusicStatsRepository(
      overview: LibraryOverview.empty(isDemo: false),
    );
    final container = ProviderContainer(
      overrides: [
        musicStatsRepositoryProvider.overrideWithValue(repository),
        musicDataPreferencesFallbackProvider.overrideWithValue(
          Future.value(null),
        ),
      ],
    );
    addTearDown(container.dispose);
    await container.read(musicStatsControllerProvider.future);
    final rows = [
      for (final (id, album) in [('123', 'Album A'), ('456', 'Album B')])
        LibraryTrack(
          id: id,
          appleMusicStoreId: id,
          title: 'Same Title',
          artist: 'Artist',
          albumTitle: album,
          duration: const Duration(minutes: 3),
          playCount: 1,
          skipCount: 0,
          isCloudItem: true,
          lastPlayedAt: DateTime(2026, 1, 17),
        ),
    ];
    container.read(supplementalHistoryProvider.notifier).ingest(rows);
    final unidentified = LibraryTrack(
      id: 'now-playing:Same Title|Artist',
      title: 'Same Title',
      artist: 'Artist',
      albumTitle: 'Unknown Album',
      duration: const Duration(minutes: 3),
      playCount: 0,
      skipCount: 0,
      isCloudItem: true,
    );
    container
        .read(outsideLibraryPlaysProvider.notifier)
        .record(unidentified, at: DateTime(2026, 1, 18));
    final visible = container.read(visibleOutsideLibraryPlaysProvider);
    expect(
      visible.map((row) => row.appleMusicStoreId).whereType<String>(),
      unorderedEquals(['123', '456']),
    );
    expect(
      visible
          .where((row) => row.appleMusicStoreId != null)
          .every((row) => row.playCount == 1),
      isTrue,
    );
    final catalog = container.read(outsideHistoryCounterCatalogProvider);
    expect(catalog.matchSupplementalHistoryTrack(unidentified), isNull);
    expect(catalog.matchSupplementalHistoryTrack(rows.first)?.id, '123');
    expect(catalog.matchSupplementalHistoryTrack(rows.last)?.id, '456');
    final replay = projectSongReplayHistory(
      track: unidentified,
      history: SnapshotHistory.empty,
      events: container.read(supplementalHistoryProvider).calendarEvents,
      resolvedAlias: catalog.matchSupplementalHistoryTrack(unidentified),
    );
    expect(replay.exact, isEmpty);
  });

  test('existing outside history follows current keyword and cached playlist filters', () async {
    final catalog = LibraryTrackCatalog();
    final repository = _FakeMusicStatsRepository(
      libraryCatalog: catalog,
      overview: LibraryOverview.empty(isDemo: false),
    );
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    await container.read(musicStatsControllerProvider.future);
    final history = container.read(outsideLibraryPlaysProvider.notifier);
    history.record(_librarySong);
    expect(container.read(visibleOutsideLibraryPlaysProvider), hasLength(1));
    container
        .read(libraryFilterPreferencesProvider.notifier)
        .addExcludedKeyword('Library Song');
    expect(container.read(visibleOutsideLibraryPlaysProvider), isEmpty);
    container.read(libraryFilterPreferencesProvider.notifier).clearAll();
    expect(container.read(visibleOutsideLibraryPlaysProvider), hasLength(1));
    container
        .read(libraryFilterPreferencesProvider.notifier)
        .addExcludedPlaylist('Excluded Playlist');
    expect(container.read(visibleOutsideLibraryPlaysProvider), isEmpty);
    // Previously persisted minimal native metadata still matches the full catalog.
    final minimal = MusicPlaybackSnapshot.fromPlatformValue({
      'trackId': 'external-99',
      'title': 'Library Song',
      'artist': 'Library Artist',
    })!.track!;
    history.record(minimal);
    catalog.replace([_librarySong]);
    container.invalidate(visibleOutsideLibraryPlaysProvider);
    expect(container.read(visibleOutsideLibraryPlaysProvider), isEmpty);
  });

  test('syncs playback state from the native current item', () async {
    final repository = _FakeMusicStatsRepository(
      currentPlaybackOverride: const MusicPlaybackSnapshot(
        trackId: 'track-2',
        isPlaying: true,
      ),
    );
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    await container.read(playbackControllerProvider.notifier).syncWithPlayer();

    final state = container.read(playbackControllerProvider);
    expect(state.activeTrackId, 'track-2');
    expect(state.isPlaying, isTrue);
  });

  test('updates playback state from native playback events', () async {
    final events = StreamController<MusicPlaybackSnapshot>();
    final repository = _FakeMusicStatsRepository(playbackEvents: events.stream);
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    addTearDown(events.close);

    container.read(playbackControllerProvider);
    events.add(
      const MusicPlaybackSnapshot(trackId: 'track-3', isPlaying: true),
    );
    await Future<void>.delayed(Duration.zero);

    final state = container.read(playbackControllerProvider);
    expect(state.activeTrackId, 'track-3');
    expect(state.isPlaying, isTrue);
  });

  test('reads songs that are playing but not in the library', () {
    final snapshot = MusicPlaybackSnapshot.fromPlatformValue({
      'isPlaying': true,
      'title': 'Streamed Song',
      'artist': 'Guest Artist',
      'albumTitle': 'Playlist Album',
      'durationSeconds': 200,
    });

    expect(snapshot?.trackId, isNull);
    expect(snapshot?.track?.title, 'Streamed Song');
    expect(snapshot?.track?.artist, 'Guest Artist');
    expect(snapshot?.track?.duration, const Duration(seconds: 200));
    expect(snapshot?.track?.id, isNotEmpty);
  });

  test(
    'player passes catalog identity separately from persistent identity',
    () {
      final snapshot = MusicPlaybackSnapshot.fromPlatformValue({
        'trackId': '9876543210987654321',
        'appleMusicStoreId': ' 1536479228 ',
        'title': 'snow drop',
        'artist': "L'Arc-en-Ciel",
        'isPlaying': true,
      });
      expect(snapshot?.trackId, '9876543210987654321');
      expect(snapshot?.track?.id, '9876543210987654321');
      expect(snapshot?.track?.appleMusicStoreId, '1536479228');
      final catalog = LibraryTrackCatalog()
        ..replace([
          const LibraryTrack(
            id: 'native-library-id',
            title: 'snow drop',
            artist: 'Different spelling',
            albumTitle: 'Different edition',
            duration: Duration(seconds: 275),
            playCount: 10,
            skipCount: 0,
            isCloudItem: true,
            appleMusicStoreId: '1536479228',
          ),
        ]);
      expect(catalog.match(snapshot!.track!)?.id, 'native-library-id');
    },
  );

  test('player never promotes a library ID to a catalog ID', () {
    final snapshot = MusicPlaybackSnapshot.fromPlatformValue({
      'trackId': '123456789',
      'appleMusicStoreId': 'i.private-library-id',
      'title': 'snow drop',
      'isPlaying': true,
    });
    expect(snapshot?.track?.appleMusicStoreId, isNull);
    expect(snapshot?.track?.id, '123456789');
  });

  test(
    'catalog handoff resolves native playback without outside double count',
    () async {
      const native = LibraryTrack(
        id: 'native-snow-drop',
        title: 'snow drop',
        artist: "L’Arc-en-Ciel",
        albumTitle: 'snow drop',
        duration: Duration(seconds: 275),
        playCount: 15,
        skipCount: 2,
        isCloudItem: true,
        appleMusicStoreId: '1536479228',
      );
      final catalog = LibraryTrackCatalog()..replace([native]);
      final repository = _FakeMusicStatsRepository(
        overview: LibraryOverview.fromTracks([native], isDemo: false),
        libraryCatalog: catalog,
        currentPlaybackOverride: MusicPlaybackSnapshot.fromPlatformValue({
          'trackId': 'different-player-id',
          'trackIdIsLibraryId': false,
          'appleMusicStoreId': '1536479228',
          'title': 'snow drop',
          'artist': "L'Arc-en-Ciel",
          'albumTitle': 'snow drop - Single',
          'isPlaying': true,
        }),
      );
      final container = ProviderContainer(
        overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);
      await container.read(musicStatsControllerProvider.future);
      await container
          .read(playbackControllerProvider.notifier)
          .syncWithPlayer();
      final playback = container.read(playbackControllerProvider);
      expect(playback.activeTrackId, native.id);
      expect(playback.nowPlaying?.playCount, 15);
      expect(container.read(outsideLibraryPlaysProvider), isEmpty);
      await container
          .read(playbackControllerProvider.notifier)
          .toggleTrack(native.id);
      expect(repository.pauseCalls, 1);
      expect(repository.playTrackCalls, 0);
    },
  );

  test('records only songs played outside the library', () async {
    final events = StreamController<MusicPlaybackSnapshot>();
    final repository = _FakeMusicStatsRepository(
      playbackEvents: events.stream,
      overview: LibraryOverview.fromTracks(const [
        LibraryTrack(
          id: 'library-1',
          title: 'Library Song',
          artist: 'Library Artist',
          albumTitle: 'Library Album',
          duration: Duration(minutes: 3),
          playCount: 4,
          skipCount: 0,
          isCloudItem: false,
        ),
      ], isDemo: false),
    );
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    addTearDown(events.close);

    await container.read(musicStatsControllerProvider.future);
    container.read(playbackControllerProvider);
    events
      ..add(
        MusicPlaybackSnapshot.fromPlatformValue({
          'trackId': 'library-1',
          'isPlaying': true,
          'title': 'Library Song',
          'artist': 'Library Artist',
        })!,
      )
      ..add(
        MusicPlaybackSnapshot.fromPlatformValue({
          'trackId': 'streamed-1',
          'isPlaying': true,
          'title': 'Streamed Song',
          'artist': 'Guest Artist',
        })!,
      )
      ..add(
        MusicPlaybackSnapshot.fromPlatformValue({
          'trackId': 'streamed-1',
          'isPlaying': true,
          'title': 'Streamed Song',
          'artist': 'Guest Artist',
        })!,
      );
    await Future<void>.delayed(Duration.zero);

    final plays = container.read(outsideLibraryPlaysProvider);
    expect(plays.map((track) => track.id), ['streamed-1']);
    expect(plays.single.lastPlayedAt, isNotNull);
    final state = container.read(playbackControllerProvider);
    expect(state.activeTrackId, 'streamed-1');
    expect(state.nowPlaying?.title, 'Streamed Song');
  });

  test('skip syncs playback without reloading the library', () async {
    final repository = _FakeMusicStatsRepository(
      currentPlaybackOverride: const MusicPlaybackSnapshot(
        trackId: 'track-9',
        isPlaying: true,
      ),
    );
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    await container.read(playbackControllerProvider.notifier).skipToNext();

    final state = container.read(playbackControllerProvider);
    expect(repository.skipToNextCalls, 1);
    expect(repository.loadCalls, 0);
    expect(state.activeTrackId, 'track-9');
    expect(state.isPlaying, isTrue);
  });

  test(
    'toggle resumes the active paused track without restarting it',
    () async {
      final repository = _FakeMusicStatsRepository();
      final container = ProviderContainer(
        overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
      );
      addTearDown(container.dispose);

      final controller = container.read(playbackControllerProvider.notifier);
      await controller.playTrack('track-1');
      await controller.pause();
      await controller.toggleTrack('track-1');

      final state = container.read(playbackControllerProvider);
      expect(repository.playTrackCalls, 1);
      expect(repository.pauseCalls, 1);
      expect(repository.playCalls, 1);
      expect(state.activeTrackId, 'track-1');
      expect(state.isPlaying, isTrue);
    },
  );

  test('restart plays the active paused track from the beginning', () async {
    final repository = _FakeMusicStatsRepository();
    final container = ProviderContainer(
      overrides: [musicStatsRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);

    final controller = container.read(playbackControllerProvider.notifier);
    await controller.playTrack('track-1');
    await controller.pause();
    await controller.restartTrack('track-1');

    final state = container.read(playbackControllerProvider);
    expect(repository.playTrackCalls, 2);
    expect(repository.playCalls, 0);
    expect(repository.pauseCalls, 1);
    expect(state.activeTrackId, 'track-1');
    expect(state.isPlaying, isTrue);
  });
}

class _FakeMusicStatsRepository extends MusicStatsRepository {
  _FakeMusicStatsRepository({
    this.currentPlaybackOverride,
    Stream<MusicPlaybackSnapshot>? playbackEvents,
    this.overview,
    super.libraryCatalog,
  }) : playbackEventsOverride =
           playbackEvents ?? const Stream<MusicPlaybackSnapshot>.empty(),
       super(_NoopMusicLibraryClient(), LibrarySnapshotRepository());

  final MusicPlaybackSnapshot? currentPlaybackOverride;
  final Stream<MusicPlaybackSnapshot> playbackEventsOverride;
  final LibraryOverview? overview;
  var loadCalls = 0;
  var skipToNextCalls = 0;
  var playTrackCalls = 0;
  var playCalls = 0;
  var pauseCalls = 0;

  @override
  Future<MusicStatsState> load({
    bool requestAccess = false,
    LibraryLoadProgressCallback? onProgress,
    void Function(MusicStatsState state)? onOverviewReady,
  }) async {
    loadCalls += 1;
    return MusicStatsState(
      authorizationStatus: overview == null
          ? MusicLibraryAuthorizationStatus.unsupported
          : MusicLibraryAuthorizationStatus.authorized,
      overview: overview ?? LibraryOverview.empty(isDemo: true),
      snapshotHistory: SnapshotHistory.empty,
    );
  }

  @override
  Future<MusicPlaybackSnapshot?> currentPlayback() async {
    return currentPlaybackOverride;
  }

  @override
  Stream<MusicPlaybackSnapshot> playbackEvents() => playbackEventsOverride;

  @override
  Future<void> skipToNext() async {
    skipToNextCalls += 1;
  }

  @override
  Future<void> playTrack(String trackId) async {
    playTrackCalls += 1;
  }

  @override
  Future<void> play() async {
    playCalls += 1;
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
  }
}

class _NoopMusicLibraryClient implements MusicLibraryClient {
  @override
  Future<MusicLibraryAuthorizationStatus> authorizationStatus() async {
    return MusicLibraryAuthorizationStatus.unsupported;
  }

  @override
  Future<MusicLibraryAuthorizationStatus> requestAuthorization() async {
    return MusicLibraryAuthorizationStatus.unsupported;
  }

  @override
  Future<bool> openAppSettings() async => false;

  @override
  Future<List<LibraryTrack>> fetchTracks() async => const [];

  @override
  Future<MusicPlaybackSnapshot?> currentPlayback() async => null;

  @override
  Stream<MusicPlaybackSnapshot> playbackEvents() {
    return const Stream<MusicPlaybackSnapshot>.empty();
  }

  @override
  Future<Uint8List?> fetchArtwork(String trackId, {required int size}) async {
    return null;
  }

  @override
  Future<String?> fetchLyrics(String trackId) async => null;

  @override
  Future<void> playTrack(String trackId) async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> skipToNext() async {}

  @override
  Future<void> skipToPrevious() async {}

  @override
  Future<void> scheduleSnapshotRefresh() async {}

  @override
  Future<void> rescheduleSnapshotRefresh() async {}

  @override
  Future<SnapshotRefreshDiagnostics> snapshotRefreshDiagnostics() async {
    return const SnapshotRefreshDiagnostics.unsupported();
  }

  @override
  Future<String?> exportSnapshotRefreshLogs() async => null;

  @override
  Future<SnapshotSyncResult> syncSnapshotHistory() async {
    return const SnapshotSyncResult(status: SnapshotSyncStatus.unchanged);
  }

  @override
  Future<SnapshotSyncResult> deleteCloudSnapshots({
    String? olderThanDateKey,
  }) async {
    return const SnapshotSyncResult(status: SnapshotSyncStatus.unchanged);
  }
}
