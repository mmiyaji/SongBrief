import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/domain/supplemental_listening_history.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/features/home/supplemental_history_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

const _first = LibraryTrack(
  id: 'unified-replay-a',
  title: 'Morning Drive',
  artist: 'Northbound',
  albumTitle: 'Morning Drive – Single',
  duration: Duration(minutes: 3),
  playCount: 6,
  skipCount: 0,
  isCloudItem: false,
);
const _second = LibraryTrack(
  id: 'unified-replay-b',
  title: 'A very long title that must never appear again in the replay section',
  artist: 'Another Artist',
  albumTitle: 'Another Album',
  duration: Duration(minutes: 3),
  playCount: 2,
  skipCount: 0,
  isCloudItem: false,
);

void main() {
  testWidgets('Now Playing has a flat replay section with adaptive panes', (
    tester,
  ) async {
    final player = await _pump(tester, const Size(1194, 834));
    final section = await _reveal(tester);
    Finder inside(Finder match) =>
        find.descendant(of: section, matching: match);
    final heading = inside(find.text('This song’s play history'));
    final chart = inside(
      find.byKey(const ValueKey('now-playing-replay-chart')),
    );
    final recent = inside(
      find.byKey(const ValueKey('now-playing-replay-recent')),
    );
    final divider = inside(
      find.byKey(const ValueKey('now-playing-replay-divider')),
    );
    final action = inside(find.text('View all'));
    final firstRow = inside(
      find.byKey(const ValueKey('now-playing-replay-date-0')),
    );
    expect(heading, findsOneWidget);
    expect(action, findsOneWidget);
    expect(inside(find.byType(Card)), findsNothing);
    expect(inside(find.text(_first.title)), findsNothing);
    expect(find.text('Listening trend'), findsNothing);
    expect(firstRow, findsOneWidget);
    expect(
      inside(find.byKey(const ValueKey('now-playing-replay-date-2'))),
      findsOneWidget,
    );
    expect(
      inside(find.byKey(const ValueKey('now-playing-replay-date-3'))),
      findsNothing,
    );
    expect(divider, findsOneWidget);
    final chartBox = tester.getRect(chart);
    final recentBox = tester.getRect(recent);
    expect(recentBox.left, greaterThan(chartBox.right));
    expect(recentBox.top, closeTo(chartBox.top, 1));
    expect(
      chartBox.width / (chartBox.width + recentBox.width),
      closeTo(.58, .01),
    );

    for (final (size, scale, brightness) in [
      (const Size(834, 1194), 1.0, Brightness.light),
      (const Size(428, 926), 1.0, Brightness.dark),
      (const Size(1194, 834), 1.7, Brightness.dark),
      (const Size(360, 780), 1.7, Brightness.light),
    ]) {
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      tester.platformDispatcher.platformBrightnessTestValue = brightness;
      await tester.pumpAndSettle();
      await _reveal(tester);
      expect(divider, findsNothing);
      expect(
        tester.getTopLeft(recent).dy,
        greaterThan(tester.getBottomLeft(chart).dy),
      );
      expect(firstRow, findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    tester.view.physicalSize = const Size(1194, 834);
    await tester.pumpAndSettle();
    await _reveal(tester);
    final before = tester
        .widgetList<Text>(
          find.descendant(of: firstRow, matching: find.byType(Text)),
        )
        .map((t) => t.data)
        .toList();
    expect(before.first, DateFormat.MMMEd('en').format(_at(0)));
    expect(before.last, '8:00 PM', reason: 'use latest time of same date');
    final secondRow = inside(
      find.byKey(const ValueKey('now-playing-replay-date-1')),
    );
    expect(
      find.descendant(
        of: secondRow,
        matching: find.text(DateFormat.MMMEd('en').format(_at(1))),
      ),
      findsOneWidget,
    );
    expect(inside(find.text('Newest global record')), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Recently played songs'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Newest global record'), findsOneWidget);
    await _reveal(tester);
    player.show(_second);
    await tester.pump();
    expect(
      firstRow,
      findsNothing,
      reason: 'never show the preceding song’s dates',
    );
    await tester.pumpAndSettle();
    expect(
      firstRow,
      findsNothing,
      reason: 'an observation is not a dated play',
    );
    expect(inside(find.text('No confirmed play dates yet')), findsOneWidget);
    expect(inside(find.text('No dated plays recorded')), findsOneWidget);
    expect(action, findsOneWidget);
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final detail = find.byKey(const ValueKey('song-replay-page'));
    expect(detail, findsOneWidget);
    expect(
      find.descendant(of: detail, matching: find.text(_second.title)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

DateTime _at(int index) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - index - 1, 16, index);
}

Future<Finder> _reveal(WidgetTester tester) async {
  final finder = find.byKey(const ValueKey('song-replay-preview'));
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      130,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  return finder;
}

Future<_Playback> _pump(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  SharedPreferences.setMockInitialValues({});
  final player = _Playback();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appLanguageProvider.overrideWith(_English.new),
        musicStatsControllerProvider.overrideWith(_Stats.new),
        playbackControllerProvider.overrideWith(() => player),
        supplementalHistoryProvider.overrideWith(_Ledger.new),
        trackArtworkProvider.overrideWith((ref, id) async => null),
        trackLyricsProvider.overrideWith((ref, id) async => null),
      ],
      child: const SongBriefApp(),
    ),
  );
  await tester.pumpAndSettle();
  return player;
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

class _Stats extends MusicStatsController {
  @override
  Future<MusicStatsState> build() async => MusicStatsState(
    authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
    overview: LibraryOverview.fromTracks([
      _first,
      _second,
      LibraryTrack(
        id: 'unified-replay-global',
        title: 'Newest global record',
        artist: 'Third Artist',
        albumTitle: 'Third Album',
        duration: const Duration(minutes: 3),
        playCount: 1,
        skipCount: 0,
        isCloudItem: false,
        lastPlayedAt: DateTime.now(),
      ),
    ], isDemo: false),
    snapshotHistory: SnapshotHistory.empty,
  );
}

class _Playback extends PlaybackController {
  @override
  PlaybackState build() => const PlaybackState(
    activeTrackId: 'unified-replay-a',
    nowPlaying: _first,
    isPlaying: true,
  );

  void show(LibraryTrack next) => state = PlaybackState(
    activeTrackId: next.id,
    nowPlaying: next,
    isPlaying: true,
  );
}

class _Ledger extends SupplementalHistoryController {
  @override
  bool get hasRestored => true;

  @override
  SupplementalListeningHistory build() =>
      const SupplementalListeningHistory.empty()
          .ingest([
            for (var i = 0; i < 4; i++) _first.copyWith(lastPlayedAt: _at(i)),
            _first.copyWith(lastPlayedAt: _at(0).add(const Duration(hours: 4))),
          ])
          .observe(_second, at: DateTime.now());
}
