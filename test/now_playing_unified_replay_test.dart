import 'package:material_ui/material_ui.dart';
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
    expect(before.first, _dateLabel(_at(0)));
    expect(before.last, '8:00 PM', reason: 'use latest time of same date');
    final secondRow = inside(
      find.byKey(const ValueKey('now-playing-replay-date-1')),
    );
    expect(
      find.descendant(of: secondRow, matching: find.text(_dateLabel(_at(1)))),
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

  testWidgets('month taps distinguish exact plays, zero and missing dates', (
    tester,
  ) async {
    final ledger = _Ledger();
    final player = await _pump(tester, const Size(428, 926), ledger: ledger);
    final section = await _reveal(tester);
    Finder scope(Finder match) => find.descendant(of: section, matching: match);
    final readout = scope(
      find.byKey(const ValueKey('song-replay-month-readout')),
    );
    final playedDate = _at(0);
    final played = DateTime(playedDate.year, playedDate.month);
    final zero = DateTime(_fixtureNow.year, _fixtureNow.month - 3);
    final missing = DateTime(_fixtureNow.year, _fixtureNow.month - 6);
    final outline = scope(
      find.byKey(const ValueKey('song-replay-selected-outline')),
    );
    final marker = scope(
      find.byKey(const ValueKey('song-replay-selected-marker')),
    );
    final guide = scope(
      find.byKey(const ValueKey('song-replay-selected-guide')),
    );
    expect(outline, findsNothing);
    expect(marker, findsNothing);
    Future<void> select(DateTime date) async {
      final control = scope(
        find.byKey(ValueKey('select-replay-month-${date.year}-${date.month}')),
      );
      await tester.ensureVisible(control);
      await tester.tap(control);
      await tester.pumpAndSettle();
      expect(outline, date == played ? findsOneWidget : findsNothing);
      expect(guide, findsNothing);
      expect(marker, findsOneWidget);
      expect(find.descendant(of: control, matching: marker), findsOneWidget);
      final semantics = tester.widget<Semantics>(
        find.ancestor(of: control, matching: find.byType(Semantics)).first,
      );
      expect(semantics.properties.selected, isTrue);
      expect(readout, findsOneWidget);
      expect(
        find.descendant(
          of: readout,
          matching: find.text(DateFormat.yMMMM('en').format(date)),
        ),
        findsOneWidget,
      );
    }

    Finder count(String expected) => find.descendant(
      of: readout,
      matching: find.textContaining(expected, findRichText: true),
    );
    expect(readout, findsNothing);
    await select(played);
    final actualCount = [
      for (var i = 0; i < 4; i++) _at(i),
      _at(0).add(const Duration(hours: 4)),
    ].where((at) => DateUtils.isSameMonth(at, played)).length;
    expect(count('Recorded plays  $actualCount'), findsOneWidget);
    ledger.addPlay(playedDate.add(const Duration(minutes: 2)));
    await tester.pumpAndSettle();
    expect(
      count('Recorded plays  ${actualCount + 1}'),
      findsOneWidget,
      reason: 'selected month reflects new dated evidence without a retap',
    );
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    final chart = scope(find.byKey(const ValueKey('now-playing-replay-chart')));
    final start = scroll.position.pixels;
    await tester.dragFrom(
      tester.getTopLeft(chart) + const Offset(120, 46),
      const Offset(0, -70),
    );
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(start));
    expect(
      readout,
      findsOneWidget,
      reason: 'vertical drag scrolls instead of selecting',
    );
    await select(zero);
    expect(count('Recorded plays  0'), findsOneWidget);
    final zeroBar = scope(
      find.byKey(ValueKey('song-replay-month-${zero.year}-${zero.month}-0')),
    );
    expect(tester.getSize(zeroBar).height, 3);

    expect(
      tester.getTopLeft(marker).dy,
      greaterThan(tester.getBottomLeft(zeroBar).dy),
    );
    await select(missing);
    expect(count('Not recorded'), findsOneWidget);
    final missingBar = scope(
      find.byKey(
        ValueKey('song-replay-month-${missing.year}-${missing.month}-missing'),
      ),
    );
    expect(tester.getSize(missingBar).height, 1);

    expect(
      tester.getTopLeft(marker).dy,
      greaterThan(tester.getBottomLeft(missingBar).dy),
    );

    player.show(_first.copyWith(playCount: 50));
    await tester.pumpAndSettle();
    expect(
      count('Not recorded'),
      findsOneWidget,
      reason: 'same song retains selected month',
    );
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();
    await select(played);
    expect(tester.takeException(), isNull);

    player.show(_second);
    await tester.pump();
    expect(
      readout,
      findsNothing,
      reason: 'new song clears selected evidence immediately',
    );
    await tester.pumpAndSettle();
    expect(readout, findsNothing);
    expect(scope(find.text('No dated plays recorded')), findsOneWidget);
    player.show(_first);
    await tester.pumpAndSettle();
    expect(
      readout,
      findsNothing,
      reason: 'returning to the prior song starts unselected',
    );
  });

  testWidgets('year detail marks zero and missing under the data baseline', (
    tester,
  ) async {
    // Keep both sample months reachable even when they straddle New Year.
    final ledger = _Ledger(
      earlierPlay: DateTime(_fixtureNow.year, _fixtureNow.month - 8, 2),
    );
    await _pump(tester, const Size(1194, 834), ledger: ledger);
    final section = await _reveal(tester);
    final button = find.descendant(
      of: section,
      matching: find.text('View all'),
    );
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    final page = find.byKey(const ValueKey('song-replay-page'));
    Finder inside(Finder match) => find.descendant(of: page, matching: match);
    Future<void> tap(Finder control) async {
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    var displayedYear = _at(0).year;
    for (final (offset, expected) in [
      (-3, 'Recorded plays  0'),
      (-6, 'Not recorded'),
    ]) {
      final target = DateTime(_fixtureNow.year, _fixtureNow.month + offset);
      while (displayedYear > target.year) {
        await tap(inside(find.byTooltip('Previous period')));
        displayedYear--;
      }
      final month = inside(
        find.byKey(
          ValueKey('song-replay-month-${target.year}-${target.month}'),
        ),
      );
      await tap(month);
      final marker = find.descendant(
        of: month,
        matching: find.byKey(const ValueKey('song-replay-selected-marker')),
      );
      expect(marker, findsOneWidget);
      final mark = inside(
        find.byKey(
          ValueKey(
            'song-replay-month-data-mark-${target.year}-${target.month}',
          ),
        ),
      );
      expect(tester.getSize(mark).height, offset == -3 ? 4 : 1);
      final dataColor =
          (tester.widget<Container>(mark).decoration! as BoxDecoration).color;
      final palette = Theme.of(tester.element(mark)).colorScheme;
      expect(dataColor, palette.onSurfaceVariant);
      expect(dataColor, isNot(palette.outlineVariant));
      expect(
        inside(find.byKey(const ValueKey('song-replay-selected-outline'))),
        findsNothing,
      );
      final readout = inside(
        find.byKey(const ValueKey('song-replay-month-readout')),
      );
      expect(
        find.descendant(
          of: readout,
          matching: find.textContaining(expected, findRichText: true),
        ),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('sample trend uses only seeded counts and respects recording', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1194, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final earlier = DateTime(now.year, now.month - 2);
    final middle = DateTime(now.year, now.month - 1);
    final latest = DateTime(now.year, now.month);
    final sample = _first.copyWith(lastPlayedAt: latest);
    final sampleOverview = LibraryOverview.fromTracks([sample], isDemo: true);
    DailyLibrarySnapshot record(DateTime date, int count, String source) =>
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([
            sample.copyWith(playCount: count),
          ], isDemo: true),
          capturedAt: date,
          source: source,
        );
    final stats = _DemoStats(
      MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: sampleOverview,
        snapshotRecordingEnabled: true,
        snapshotHistory: SnapshotHistory(
          snapshots: [
            record(earlier, 1, 'demo'),
            record(middle, 4, 'demo'),
            record(DateTime(middle.year, middle.month, 2), 999, 'foreground'),
            record(latest, 6, 'demo'),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLanguageProvider.overrideWith(_English.new),
          musicStatsControllerProvider.overrideWith(() => stats),
          supplementalHistoryProvider.overrideWith(_Ledger.new),
        ],
        child: const SongBriefApp(),
      ),
    );
    await tester.pumpAndSettle();
    final section = await _reveal(tester);
    Finder scoped(Finder match) =>
        find.descendant(of: section, matching: match);
    Finder bar(DateTime month, int count) => scoped(
      find.byKey(
        ValueKey('song-replay-month-${month.year}-${month.month}-$count'),
      ),
    );
    expect(scoped(find.text('Sample listening trend')), findsOneWidget);
    expect(bar(middle, 3), findsOneWidget);
    expect(bar(latest, 2), findsOneWidget);
    expect(
      tester.getSize(bar(middle, 3)).height,
      greaterThan(tester.getSize(bar(latest, 2)).height),
    );
    await tester.tap(
      scoped(
        find.byKey(
          ValueKey('select-replay-month-${middle.year}-${middle.month}'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      scoped(find.textContaining('Sample play count  3', findRichText: true)),
      findsOneWidget,
    );
    expect(scoped(find.text('View all')), findsNothing);
    expect(
      scoped(find.byKey(const ValueKey('now-playing-replay-recent'))),
      findsNothing,
    );
    stats.disableRecording();
    await tester.pumpAndSettle();
    expect(section, findsNothing);
    expect(tester.takeException(), isNull);
  });
}

final _fixtureNow = DateTime.now();

DateTime _at(int index) => DateTime(
  _fixtureNow.year,
  _fixtureNow.month,
  _fixtureNow.day - index - 1,
  16,
  index,
);

String _dateLabel(DateTime date) =>
    (date.year == _fixtureNow.year
            ? DateFormat.MMMEd('en')
            : DateFormat.yMMMd('en'))
        .format(date);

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

Future<_Playback> _pump(
  WidgetTester tester,
  Size size, {
  _Ledger? ledger,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
  SharedPreferences.setMockInitialValues({
    'songbrief_theme_brightness_v1': 'system',
  });
  final player = _Playback();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        appLanguageProvider.overrideWith(_English.new),
        musicStatsControllerProvider.overrideWith(_Stats.new),
        playbackControllerProvider.overrideWith(() => player),
        supplementalHistoryProvider.overrideWith(() => ledger ?? _Ledger()),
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
    snapshotHistory: SnapshotHistory(
      snapshots: [
        for (final offset in [-3, -2])
          DailyLibrarySnapshot.fromOverview(
            LibraryOverview.fromTracks([_first], isDemo: false),
            capturedAt: DateTime(_fixtureNow.year, _fixtureNow.month + offset),
            source: 'foreground',
          ),
      ],
    ),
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
  _Ledger({this.earlierPlay});
  final DateTime? earlierPlay;

  void addPlay(DateTime date) =>
      state = state.ingest([_first.copyWith(lastPlayedAt: date)]);

  @override
  bool get hasRestored => true;

  @override
  SupplementalListeningHistory build() =>
      const SupplementalListeningHistory.empty()
          .ingest([
            if (earlierPlay case final older?)
              _first.copyWith(lastPlayedAt: older),
            for (var i = 0; i < 4; i++) _first.copyWith(lastPlayedAt: _at(i)),
            _first.copyWith(lastPlayedAt: _at(0).add(const Duration(hours: 4))),
          ])
          .observe(_second, at: DateTime.now());
}

class _DemoStats extends MusicStatsController {
  _DemoStats(this.initial);
  final MusicStatsState initial;

  @override
  Future<MusicStatsState> build() async => initial;

  void disableRecording() {
    state = AsyncData(
      MusicStatsState(
        authorizationStatus: initial.authorizationStatus,
        overview: initial.overview,
        snapshotHistory: initial.snapshotHistory,
        snapshotRecordingEnabled: false,
      ),
    );
  }
}
