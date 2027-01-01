import 'dart:ui' as ui;

import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
// The platform fake intercepts the public share_plus call without a native UI.
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/library_overview.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';
import 'package:songbrief/src/domain/music_library_authorization.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';

void main() {
  testWidgets(
    'calendar creates day choices only when opened and selects a day',
    (tester) async {
      await _pumpOverview(
        tester,
        tracks: _heatmapSelectionTracks(),
        snapshotRecordingEnabled: true,
      );
      await tester.pumpAndSettle();
      final selector = find.byKey(const ValueKey('activity-day-selector'));
      await _scrollOverviewUntilVisible(tester, selector);
      expect(find.byType(PopupMenuItem<int>), findsNothing);
      await tester.tap(selector);
      await tester.pumpAndSettle();
      final choices = tester
          .widgetList<PopupMenuItem<int>>(find.byType(PopupMenuItem<int>))
          .toList();
      expect(choices.length, greaterThan(2));
      final yesterday = choices.last.value! - 1;
      final item = find.byWidgetPredicate(
        (widget) => widget is PopupMenuItem<int> && widget.value == yesterday,
      );
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(find.text('Yesterday Peak Track - Peak Artist'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('calendar keeps recorded counts if the original ID is missing', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 12);
    final yesterday = DateTime(now.year, now.month, now.day - 1, 12);
    final historical = _calendarTrack(
      'old-id',
      'Missing recording',
      'Test Artist',
      11,
    ).copyWith(lastPlayedAt: today);
    final collision = _calendarTrack(
      'different-id',
      historical.title,
      historical.artist,
      23,
    );
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks([collision], isDemo: false),
        snapshotHistory: SnapshotHistory(
          snapshots: [
            DailyLibrarySnapshot.fromOverview(
              LibraryOverview.fromTracks([
                historical.copyWith(playCount: 10, lastPlayedAt: yesterday),
              ], isDemo: false),
              capturedAt: yesterday,
            ),
            DailyLibrarySnapshot.fromOverview(
              LibraryOverview.fromTracks([historical], isDemo: false),
              capturedAt: today,
            ),
          ],
        ),
        snapshotRecordingEnabled: true,
      ),
    );
    await tester.pumpAndSettle();

    final row = find.text('Missing recording - Test Artist');
    await _scrollOverviewUntilVisible(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet).last;
    expect(
      find.descendant(of: sheet, matching: find.text('Recorded plays')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('1 play')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.text('23 plays')),
      findsNothing,
    );
  });

  testWidgets('shows the full song ranking for the selected calendar day', (
    tester,
  ) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day, 9);
    final yesterday = DateTime(now.year, now.month, now.day - 1, 9);
    await _pumpOverview(
      tester,
      tracks: [
        for (var rank = 5; rank >= 1; rank--)
          _calendarTrack(
            'today-$rank',
            'Today Song $rank',
            'Test Artist',
            (6 - rank) * 16,
          ).copyWith(lastPlayedAt: today),
        _calendarTrack(
          'yesterday',
          'Yesterday Song',
          'Test Artist',
          16,
        ).copyWith(lastPlayedAt: yesterday),
      ],
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();

    final seeAll = find.text('See all 5 songs');
    final fourthTrack = find.text('Today Song 4 - Test Artist');
    final fifthTrack = find.text('Today Song 5 - Test Artist');
    await _scrollOverviewUntilVisible(tester, seeAll);
    expect(find.text('Today Song 3 - Test Artist'), findsOneWidget);
    expect(fourthTrack, findsNothing);
    expect(fifthTrack, findsNothing);

    await tester.tap(seeAll);
    await tester.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final firstInSheet = find.descendant(
      of: sheet,
      matching: find.text('Today Song 1 - Test Artist'),
    );
    expect(firstInSheet, findsOneWidget);
    expect(fourthTrack, findsOneWidget);
    expect(fifthTrack, findsOneWidget);
    expect(
      tester.getTopLeft(firstInSheet).dy,
      lessThan(tester.getTopLeft(fourthTrack).dy),
    );
    expect(
      tester.getTopLeft(fourthTrack).dy,
      lessThan(tester.getTopLeft(fifthTrack).dy),
    );
    expect(
      find.descendant(of: sheet, matching: find.text('+1')),
      findsOneWidget,
    );
    expect(find.text('Yesterday Song - Test Artist'), findsNothing);

    await tester.tap(fifthTrack);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet.last, matching: find.text('Today Song 5')),
      findsOneWidget,
    );
    Navigator.of(tester.element(sheet.last)).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();
    final previousDay = find.byTooltip('Previous day');
    await _scrollOverviewUntilVisible(tester, previousDay);
    await tester.tap(previousDay);
    await tester.pumpAndSettle();
    expect(find.text('Yesterday Song - Test Artist'), findsOneWidget);
    expect(seeAll, findsNothing);
  });

  testWidgets('opens stat-backed track lists from overview cards', (
    tester,
  ) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    final tracksCard = find.text('Tracks').first;
    final tracksAction = find
        .ancestor(of: tracksCard, matching: find.byType(InkWell))
        .first;
    await tester.ensureVisible(tracksAction);
    await tester.pumpAndSettle();
    await tester.tap(tracksAction);
    await tester.pumpAndSettle();

    expect(find.text('All songs'), findsOneWidget);
    expect(find.textContaining('Library tracks'), findsOneWidget);
  });

  testWidgets('opens a smart list as a track list', (tester) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    final smartList = find.text('High skip rate');
    await tester.scrollUntilVisible(
      smartList,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(smartList);
    await tester.pumpAndSettle();

    expect(find.text('High skip rate'), findsNWidgets(2));
    expect(find.textContaining('Songs with repeated skips'), findsWidgets);
  });

  testWidgets('opens the full artist and genre lists from the overview', (
    tester,
  ) async {
    await _pumpOverview(
      tester,
      tracks: [
        for (var i = 1; i <= 6; i++)
          LibraryTrack(
            id: 'distribution-$i',
            title: 'Distribution Song $i',
            artist: 'Distribution Artist $i',
            albumTitle: 'Distribution Album $i',
            genre: 'Test Genre $i',
            playCount: 7 - i,
            skipCount: 0,
            duration: const Duration(minutes: 3),
            isCloudItem: false,
          ),
      ],
    );
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    await tester.tap(find.text('Distribution Song 1').first);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: sheet, matching: find.text('Distribution Song 1')),
      findsOneWidget,
    );
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();

    final seeGenres = find.text('See all genres');
    await _scrollOverviewUntilVisible(tester, seeGenres);
    expect(find.text('Test Genre 6'), findsNothing);
    await tester.tap(seeGenres);
    await tester.pumpAndSettle();
    final lastGenre = find.descendant(
      of: sheet,
      matching: find.text('Test Genre 6'),
    );
    await tester.ensureVisible(lastGenre);
    await tester.pumpAndSettle();
    await tester.tap(lastGenre);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: sheet.last,
        matching: find.text('Distribution Song 6'),
      ),
      findsWidgets,
    );
    Navigator.of(tester.element(sheet.last)).pop();
    await tester.pumpAndSettle();
    Navigator.of(tester.element(sheet)).pop();
    await tester.pumpAndSettle();

    final seeArtists = find.text('See all artists');
    await _scrollOverviewUntilVisible(tester, seeArtists);
    await tester.tap(seeArtists);
    await tester.pumpAndSettle();
    expect(find.text('Top Artists'), findsOneWidget);
    expect(find.text('Distribution Artist 6'), findsWidgets);
  });

  testWidgets('opens the expanded listening maps view', (tester) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    await _scrollOverviewUntilVisible(tester, find.text('Listening maps'));
    expect(find.text('Listening maps'), findsOneWidget);
    expect(find.text('Tap a year point'), findsOneWidget);

    await _openExpandedListeningMaps(tester);

    expect(find.text('Genre stack by release year'), findsOneWidget);
    expect(find.text('Era mix'), findsOneWidget);
    expect(find.text('Listening calendar'), findsWidgets);
    expect(find.text('Selected day'), findsWidgets);
    expect(find.text('Mo'), findsWidgets);
    expect(find.text('Su'), findsWidgets);
    expect(find.text('Sa'), findsWidgets);
    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('Weekdays'), findsOneWidget);
    expect(find.text('Highlights'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('Su').first).dx,
      lessThan(tester.getTopLeft(find.text('Mo').first).dx),
    );
    expect(
      tester.getTopLeft(find.text('Mo').first).dx,
      lessThan(tester.getTopLeft(find.text('Sa').first).dx),
    );

    final weekdaysTab = find.text('Weekdays');
    await tester.ensureVisible(weekdaysTab);
    await tester.pumpAndSettle();
    await tester.tap(weekdaysTab);
    await tester.pumpAndSettle();

    // The selected day can also be a Monday in the surrounding calendar
    // details. Verify the label specifically in the weekday chart.
    final weekdayChart = find.byKey(const ValueKey('activity-weekdays'));
    expect(weekdayChart, findsOneWidget);
    expect(
      find.descendant(of: weekdayChart, matching: find.text('Mon')),
      findsOneWidget,
    );

    final highlightsTab = find.text('Highlights').last;
    await tester.ensureVisible(highlightsTab);
    await tester.pumpAndSettle();
    await tester.tap(highlightsTab);
    await tester.pumpAndSettle();

    expect(find.text('Peak day'), findsOneWidget);
    expect(find.text('Current streak'), findsOneWidget);
    expect(find.text('Quiet days'), findsOneWidget);
  });

  testWidgets('selects today before the peak day in activity heatmap', (
    tester,
  ) async {
    await _pumpOverview(
      tester,
      tracks: _heatmapSelectionTracks(),
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();

    await _openExpandedListeningMaps(tester);

    expect(find.text('Selected day'), findsWidgets);
    expect(find.text('Today Heatmap Track - Today Artist'), findsWidgets);
    expect(find.text('Yesterday Peak Track - Peak Artist'), findsNothing);
  });

  testWidgets('switches release year map to song count in expanded view', (
    tester,
  ) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    await _openExpandedListeningMaps(tester);

    expect(find.text('Release year x songs'), findsNothing);

    final tracksToggle = find.text('Tracks').last;
    await tester.ensureVisible(tracksToggle);
    await tester.tap(tracksToggle);
    await tester.pumpAndSettle();

    expect(find.text('Release year x songs'), findsOneWidget);
  });

  testWidgets('release year chart provides an accessible data selector', (
    tester,
  ) async {
    await _pumpOverview(tester, tracks: _releaseYearAccessibilityTracks());
    await tester.pumpAndSettle();

    final dataSelector = find.byKey(
      const ValueKey('release-year-data-selector'),
    );
    expect(dataSelector, findsOneWidget);
    expect(find.text('Select year data'), findsOneWidget);
    expect(find.byType(PopupMenuItem<int>), findsNothing);

    await tester.tap(dataSelector);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('2019 -').last);
    await tester.pumpAndSettle();

    expect(find.text('Tap a year point'), findsNothing);
  });

  testWidgets('release year labels respect enlarged system text', (
    tester,
  ) async {
    final years = [1900, 2020];
    await _pumpOverview(
      tester,
      tracks: [
        for (final year in years)
          LibraryTrack(
            id: 'scaled-year-$year',
            title: 'Scaled Year $year',
            artist: 'Accessibility Artist',
            albumTitle: 'Release Years',
            playCount: 10,
            skipCount: 0,
            duration: const Duration(minutes: 3),
            isCloudItem: false,
            releaseDate: DateTime(year, 1, 1),
          ),
      ],
      width: 390,
      textScaleFactor: 2,
    );
    await tester.pumpAndSettle();
    await _scrollOverviewUntilVisible(tester, find.text('Listening maps'));
    await tester.pumpAndSettle();

    final chart = find.byType(LineChart).first;
    final chartData = tester.widget<LineChart>(chart).data;
    // Keep the truthful zero baseline and pad only the horizontal display
    // axis, so a first/last release-year marker is no longer half clipped.
    expect(chartData.minY, 0);
    expect(chartData.minX, lessThan(1900));
    expect(chartData.maxX, greaterThan(2020));
    expect(chartData.clipData.bottom, isFalse);
    final series = chartData.lineBarsData.single;
    expect(series.isCurved, isFalse);
    expect(series.barWidth, 0);
    expect(series.belowBarData.show, isFalse);
    expect(series.dotData.show, isTrue);
    final visibleLabels = find
        .descendant(
          of: chart,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Text &&
                RegExp(r'^\d{4}$').hasMatch(widget.data ?? ''),
          ),
        )
        .evaluate()
        .map(
          (element) =>
              find.byElementPredicate((candidate) => candidate == element),
        )
        .toList();
    expect(visibleLabels.length, greaterThanOrEqualTo(2));
    final rects = visibleLabels.map(tester.getRect).toList()
      ..sort((a, b) => a.left.compareTo(b.left));
    for (var index = 1; index < rects.length; index++) {
      expect(rects[index - 1].right, lessThanOrEqualTo(rects[index].left));
    }
  });

  testWidgets('activity heatmap provides a full-size day selector', (
    tester,
  ) async {
    await _pumpOverview(
      tester,
      tracks: _heatmapSelectionTracks(),
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();

    final previousDay = find.byTooltip('Previous day');
    await tester.scrollUntilVisible(
      previousDay,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    final targetSize = tester.getSize(previousDay);
    expect(targetSize.width, greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(targetSize.height, greaterThanOrEqualTo(kMinInteractiveDimension));
    expect(find.byKey(const ValueKey('activity-day-selector')), findsOneWidget);

    await tester.tap(previousDay);
    await tester.pumpAndSettle();

    expect(find.text('Yesterday Peak Track - Peak Artist'), findsOneWidget);
  });

  testWidgets('calendar month controls navigate and return to today', (
    tester,
  ) async {
    await _pumpOverview(
      tester,
      tracks: _heatmapSelectionTracks(),
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);

    final monthLabel = find
        .byKey(const ValueKey('activity-calendar-month-label'))
        .last;
    final initialMonth = tester.widget<Text>(monthLabel).data;
    final previous = find
        .byKey(const ValueKey('activity-calendar-previous-month'))
        .last;
    await tester.ensureVisible(previous);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(monthLabel).data, isNot(initialMonth));

    await tester.tap(
      find.byKey(const ValueKey('activity-calendar-today')).last,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(monthLabel).data, initialMonth);

    final next = find
        .byKey(const ValueKey('activity-calendar-next-month'))
        .last;
    expect(tester.widget<IconButton>(next).onPressed, isNull);
    final now = DateTime.now();
    final futureDay = find.byKey(
      ValueKey(
        'activity-calendar-day-${_dateKey(DateTime(now.year, now.month, now.day + 1))}',
      ),
    );
    if (now.day < DateTime(now.year, now.month + 1, 0).day) {
      expect(futureDay.last, findsOneWidget);
      expect(
        tester.widget<Semantics>(futureDay.last).properties.enabled,
        isFalse,
      );
      if (DateTime(now.year, now.month + 1, 0).day - now.day >= 7) {
        expect(find.textContaining('Upcoming week'), findsWidgets);
      }
    } else {
      expect(futureDay, findsNothing);
    }
  });

  testWidgets('calendar marks days before the record period', (tester) async {
    await _pumpOverview(
      tester,
      tracks: _heatmapSelectionTracks(),
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);

    final previous = find
        .byKey(const ValueKey('activity-calendar-previous-month'))
        .last;
    while (tester.widget<IconButton>(previous).onPressed != null) {
      await tester.ensureVisible(previous);
      await tester.tap(previous);
      await tester.pumpAndSettle();
    }

    final firstWeek = tester.widget<Container>(
      find.byKey(const ValueKey('activity-calendar-week-0')).last,
    );
    final decoration = firstWeek.decoration! as BoxDecoration;
    final weekBorder = decoration.border! as Border;
    expect(decoration.color, isNull);
    expect(weekBorder.top, BorderSide.none);
    expect(weekBorder.bottom.width, greaterThan(0));
    // A week that has already ended is not partial, even with missing days.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('activity-calendar-week-0')).last,
        matching: find.textContaining('(partial)'),
      ),
      findsNothing,
    );

    final now = DateTime.now();
    final rawStart = DateTime(now.year, now.month, now.day - 83);
    final start = DateTime(
      rawStart.year,
      rawStart.month,
      rawStart.day - (rawStart.weekday - DateTime.monday),
    );
    if (start.day == 1) return;
    final firstOfMonth = find
        .byKey(
          ValueKey(
            'activity-calendar-day-${_dateKey(DateTime(start.year, start.month))}',
          ),
        )
        .last;
    final semantics = tester.widget<Semantics>(firstOfMonth).properties;
    expect(semantics.enabled, isFalse);
    expect(semantics.label, contains('Outside the record period'));
  });

  testWidgets('focused calendar preserves the selected artist mode', (
    tester,
  ) async {
    await _pumpOverview(
      tester,
      tracks: _heatmapSelectionTracks(),
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();
    final artist = find.byKey(const ValueKey('activity-calendar-mode-artist'));
    await _scrollOverviewUntilVisible(tester, artist);
    await tester.tap(artist);
    await tester.pumpAndSettle();
    final expand = find.byKey(const ValueKey('activity-calendar-expand'));
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    final modal = find.byType(BottomSheet).last;
    expect(
      find.descendant(of: modal, matching: find.text('Top artist')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: modal, matching: find.text('Today Artist')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Close').last);
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
  });

  testWidgets('real library without adjacent daily records has no estimate', (
    tester,
  ) async {
    final now = DateTime.now();
    final track = _calendarTrack(
      'single-record',
      'Single Record',
      'Artist',
      100,
    );
    final onlySnapshot = DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks([track], isDemo: false),
      capturedAt: now,
    );
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: LibraryOverview.fromTracks([track], isDemo: false),
        snapshotHistory: SnapshotHistory(snapshots: [onlySnapshot]),
        snapshotRecordingEnabled: true,
      ),
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);

    expect(find.textContaining('No daily records this month'), findsWidgets);
    expect(find.text('Estimate'), findsNothing);
  });

  testWidgets(
    'calendar does not create winners across gaps or filter changes',
    (tester) async {
      final now = DateTime.now();
      final track = _calendarTrack(
        'calendar-history',
        'History Song',
        'History Artist',
        20,
      );
      final overview = LibraryOverview.fromTracks([track], isDemo: false);
      for (final gap in [false, true]) {
        final previousTime = now.subtract(Duration(days: gap ? 2 : 1));
        final previous = DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([
            track.copyWith(playCount: 10),
          ], isDemo: false),
          capturedAt: previousTime,
          filterSignature: 'profile-a',
        );
        final current = DailyLibrarySnapshot.fromOverview(
          overview,
          capturedAt: now,
          filterSignature: gap ? 'profile-a' : 'profile-b',
        );
        await _pumpOverview(
          tester,
          statsState: MusicStatsState(
            authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
            overview: overview,
            snapshotHistory: SnapshotHistory(snapshots: [previous, current]),
            snapshotRecordingEnabled: true,
          ),
        );
        await tester.pumpAndSettle();
        await _openExpandedListeningMaps(tester);
        expect(
          find.textContaining('No daily records this month'),
          findsWidgets,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      }
    },
  );

  testWidgets('jacket and artist modes compare all tracked songs', (
    tester,
  ) async {
    final now = DateTime.now();
    final currentTracks = <LibraryTrack>[
      _calendarTrack('jacket-winner', 'Jacket Winner', 'Solo Artist', 10),
      for (var index = 0; index < 4; index++)
        _calendarTrack(
          'other-$index',
          'Other $index',
          'Other Artist $index',
          9 - index,
        ),
      for (var index = 0; index < 6; index++)
        _calendarTrack(
          'artist-two-$index',
          'Artist Two $index',
          'Artist Two',
          3,
        ),
    ];
    final previousTracks = [
      for (final track in currentTracks) track.copyWith(playCount: 0),
    ];
    final previous = DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks(previousTracks, isDemo: false),
      capturedAt: now.subtract(const Duration(days: 1)),
    );
    final current = DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks(currentTracks, isDemo: false),
      capturedAt: now,
    );
    final overview = LibraryOverview.fromTracks(currentTracks, isDemo: false);
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: overview,
        snapshotHistory: SnapshotHistory(snapshots: [previous, current]),
        snapshotRecordingEnabled: true,
      ),
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);

    final artistMode = find
        .byKey(const ValueKey('activity-calendar-mode-artist'))
        .last;
    await tester.ensureVisible(artistMode);
    await tester.tap(artistMode);
    await tester.pumpAndSettle();
    expect(find.text('Artist Two'), findsWidgets);
    expect(find.text('Top artist'), findsWidgets);
    expect(find.text('18 plays'), findsWidgets);

    final jacketMode = find
        .byKey(const ValueKey('activity-calendar-mode-song'))
        .last;
    await tester.tap(jacketMode);
    await tester.pumpAndSettle();
    expect(find.text('Jacket Winner'), findsWidgets);
    expect(find.text('Top song'), findsWidgets);
    expect(find.text('10 plays'), findsWidgets);
  });

  testWidgets('album mode keeps compilation grouping after library removal', (
    tester,
  ) async {
    final now = DateTime.now();
    LibraryTrack mixTrack(int index) => LibraryTrack(
      id: 'mix-$index',
      title: 'Mix Song $index',
      artist: 'Mix Artist $index',
      albumTitle: 'Mix Album',
      albumArtist: 'Various Artists',
      playCount: 4,
      skipCount: 0,
      duration: const Duration(minutes: 3),
      isCloudItem: false,
    );
    final currentTracks = <LibraryTrack>[
      _calendarTrack('single-winner', 'Single Winner', 'Solo Artist', 10),
      for (var index = 0; index < 4; index++) mixTrack(index),
    ];
    final previous = DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks([
        for (final track in currentTracks) track.copyWith(playCount: 0),
      ], isDemo: false),
      capturedAt: now.subtract(const Duration(days: 1)),
    );
    final overview = LibraryOverview.fromTracks([
      currentTracks.first,
    ], isDemo: false);
    final current = DailyLibrarySnapshot.fromOverview(
      LibraryOverview.fromTracks(currentTracks, isDemo: false),
      capturedAt: now,
    );
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: overview,
        snapshotHistory: SnapshotHistory(snapshots: [previous, current]),
        snapshotRecordingEnabled: true,
      ),
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);

    final caption = find
        .byKey(const ValueKey('activity-calendar-mode-caption'))
        .last;
    final songCaptionHeight = tester.getSize(caption).height;
    expect(tester.widget<Text>(caption).maxLines, isNull);
    final albumMode = find
        .byKey(const ValueKey('activity-calendar-mode-album'))
        .last;
    await tester.ensureVisible(albumMode);
    await tester.tap(albumMode);
    await tester.pumpAndSettle();
    expect(find.text('Top album'), findsWidgets);
    expect(find.text('Mix Album'), findsWidgets);
    expect(find.text('Various Artists'), findsWidgets);
    expect(find.text('16 plays'), findsWidgets);
    // The caption keeps its height, so switching modes does not move the grid.
    expect(tester.getSize(caption).height, songCaptionHeight);
    expect(tester.widget<Text>(caption).maxLines, isNull);

    await tester.tap(
      find.byKey(const ValueKey('activity-calendar-mode-artist')).last,
    );
    await tester.pumpAndSettle();
    expect(find.text('Solo Artist'), findsWidgets);
    expect(find.text('10 plays'), findsWidgets);
    expect(tester.getSize(caption).height, songCaptionHeight);
  });

  testWidgets('aggregate-only snapshot days do not report activity', (
    tester,
  ) async {
    final now = DateTime.now();
    final overview = LibraryOverview.fromTracks([
      _calendarTrack('total-only', 'Unavailable Detail', 'Unknown Artist', 5),
    ], isDemo: false);
    final previousOverview = LibraryOverview.fromTracks([
      _calendarTrack('total-only', 'Unavailable Detail', 'Unknown Artist', 0),
    ], isDemo: false);
    final previousBase = DailyLibrarySnapshot.fromOverview(
      previousOverview,
      capturedAt: now.subtract(const Duration(days: 1)),
    );
    final currentBase = DailyLibrarySnapshot.fromOverview(
      overview,
      capturedAt: now,
    );
    final history = SnapshotHistory(
      snapshots: [
        DailyLibrarySnapshot(
          dateKey: previousBase.dateKey,
          capturedAt: previousBase.capturedAt,
          source: previousBase.source,
          trackCount: previousBase.trackCount,
          totalPlayCount: 0,
          totalSkipCount: previousBase.totalSkipCount,
          totalListeningSeconds: previousBase.totalListeningSeconds,
          tracks: const [],
        ),
        DailyLibrarySnapshot(
          dateKey: currentBase.dateKey,
          capturedAt: currentBase.capturedAt,
          source: currentBase.source,
          trackCount: currentBase.trackCount,
          totalPlayCount: 5,
          totalSkipCount: currentBase.totalSkipCount,
          totalListeningSeconds: currentBase.totalListeningSeconds,
          tracks: const [],
        ),
      ],
    );
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: overview,
        snapshotHistory: history,
        snapshotRecordingEnabled: true,
      ),
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);
    // Other overview cards also have a "Top song" label; check the calendar.
    final calendarCard = find
        .byKey(const ValueKey('activity-card-content'))
        .last;
    expect(
      find.descendant(of: calendarCard, matching: find.text('Top song')),
      findsNothing,
    );
    expect(
      find.descendant(of: calendarCard, matching: find.text('Top artist')),
      findsNothing,
    );
    final todayCell = find
        .byKey(ValueKey('activity-calendar-day-${_dateKey(now)}'))
        .last;
    expect(
      tester.widget<Semantics>(todayCell).properties.label,
      contains('No record'),
    );
    expect(
      find.descendant(of: todayCell, matching: find.text('0')),
      findsNothing,
    );
  });

  testWidgets('calendar remains usable at narrow widths and enlarged text', (
    tester,
  ) async {
    await _pumpOverview(
      tester,
      tracks: _heatmapSelectionTracks(),
      snapshotRecordingEnabled: true,
    );
    await tester.pumpAndSettle();
    await _openExpandedListeningMaps(tester);
    final calendarCards = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_ActivityHeatmapCard',
    );
    final expandedCalendar = tester.widget<Widget>(calendarCards.last);

    for (final width in [320.0, 390.0]) {
      tester.view.physicalSize = Size(width, 1200);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('isolated-calendar-$width'),
          overrides: [
            appLanguageProvider.overrideWith(
              () => _FixedLanguageController(AppLanguage.english),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(child: expandedCalendar),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('activity-calendar')), findsOneWidget);
    }
  });

  testWidgets('opens recap and collection after the library distribution', (
    tester,
  ) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    await _scrollOverviewDisclosureIntoView(tester, find.text('Smart lists'));
    await _scrollOverviewDisclosureIntoView(
      tester,
      find.text('Library distribution'),
    );
    final recap = find.text('Recap highlights');
    await _scrollOverviewDisclosureIntoView(tester, recap);
    expect(find.text('Recap'), findsNothing);
    await tester.tap(recap);
    await tester.pumpAndSettle();
    expect(find.text('Recap'), findsOneWidget);
    expect(find.text('Week'), findsOneWidget);
    expect(find.text('Month'), findsOneWidget);
    expect(find.text('Summary'), findsOneWidget);

    final summaryScope = find.text('Summary');
    await tester.scrollUntilVisible(
      summaryScope,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(summaryScope);
    await tester.pumpAndSettle();

    final periodHeadings = tester
        .widgetList<Text>(find.byKey(const ValueKey('recap-period-heading')))
        .map((heading) => heading.data!)
        .toList();
    final periodTargets = tester
        .widgetList<Text>(find.byKey(const ValueKey('recap-period-target')))
        .map((heading) => heading.data!)
        .toList();
    expect(periodHeadings, hasLength(3));
    for (final title in ['This week', 'This month', 'This year']) {
      expect(
        [
          ...periodHeadings,
          ...periodTargets,
        ].where((heading) => heading == title),
        hasLength(1),
      );
    }
    if (periodTargets.isNotEmpty) {
      expect(find.text('Observed interval highlights'), findsOneWidget);
    } else {
      expect(find.text('Highlights'), findsOneWidget);
    }
    expect(find.text('Next milestone'), findsOneWidget);
    expect(find.text('Listening curve'), findsOneWidget);

    final collection = find.text('Taste and collection');
    await _scrollOverviewDisclosureIntoView(tester, collection);
    expect(find.text('Rediscovery'), findsNothing);
    await tester.tap(collection);
    await tester.pumpAndSettle();
    final rediscovery = find.text('Rediscovery');
    await tester.scrollUntilVisible(
      rediscovery,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Diversity score'), findsOneWidget);
    expect(find.text('Album completion'), findsOneWidget);
    expect(find.text('Late Bloom'), findsWidgets);

    final rediscoverySong = find.descendant(
      of: find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_RediscoveryTrackRow',
      ),
      matching: find.text('Late Bloom'),
    );
    await tester.ensureVisible(rediscoverySong);
    await tester.pumpAndSettle();
    await tester.tap(rediscoverySong);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Late Bloom'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('compact recap exports an opaque poster with selected privacy', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day - now.weekday);
    const title = 'A Very Long Song Title That Must Wrap Without Truncation';
    const artist = 'A Very Long Artist Name That Is Not Added To The Poster';
    final track = _calendarTrack('poster-song', title, artist, 1);
    final current = track.copyWith(playCount: 10, lastPlayedAt: now);
    final before = LibraryOverview.fromTracks([track], isDemo: false);
    final overview = LibraryOverview.fromTracks([current], isDemo: false);
    final platform = _RecapSharePlatform();
    final originalPlatform = SharePlatform.instance;
    SharePlatform.instance = platform;
    addTearDown(() => SharePlatform.instance = originalPlatform);
    await _pumpOverview(
      tester,
      width: 360,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: overview,
        snapshotHistory: SnapshotHistory(
          snapshots: [
            DailyLibrarySnapshot.fromOverview(before, capturedAt: start),
            DailyLibrarySnapshot.fromOverview(overview, capturedAt: now),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openOverviewDisclosure(tester, 'Recap highlights');
    final poster = find.byKey(const ValueKey('recap-poster'));
    await tester.ensureVisible(poster);
    await tester.pumpAndSettle();
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    await tester.pumpAndSettle();
    Finder inPoster(Finder target) =>
        find.descendant(of: poster, matching: target);
    final song = inPoster(find.textContaining(title));
    expect(song, findsWidgets);
    for (final text in tester.widgetList<Text>(song)) {
      expect(text.maxLines, isNull);
      expect(text.overflow, isNot(TextOverflow.ellipsis));
    }
    expect(inPoster(find.text('Recap')), findsOneWidget);
    expect(inPoster(find.text('SONGBRIEF')), findsOneWidget);
    expect(inPoster(find.text(artist)), findsNothing);

    Future<void> tap(Finder button) async {
      await _scrollOverviewUntilVisible(tester, button);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pump();
    }

    Future<ui.Image> captured(
      int call,
      bool isShare, {
      bool sample = false,
    }) async {
      for (var i = 0; i < 40 && platform.calls.length <= call; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump();
      }
      expect(platform.calls, hasLength(call + 1));
      final params = platform.calls[call];
      expect(params.fileNameOverrides, [
        sample ? 'songbrief-sample-recap-week.png' : 'songbrief-recap-week.png',
      ]);
      expect(params.files!.single.mimeType, 'image/png');
      expect(
        params.title,
        isShare
            ? (sample ? 'SongBrief Sample Recap' : 'SongBrief Recap')
            : isNull,
      );
      if (sample) expect(params.text, 'A sample SongBrief listening recap');
      return (await tester.runAsync(() async {
        final bytes = await params.files!.single.readAsBytes();
        final codec = await ui.instantiateImageCodec(bytes);
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      }))!;
    }

    expect(inPoster(find.text('Save PNG')), findsNothing);
    expect(inPoster(find.text('Share')), findsNothing);
    final size = tester.getSize(poster);
    await tap(find.text('Share'));
    final visibleImage = await captured(0, true);
    await tester.pumpAndSettle();
    expect(visibleImage.width, (size.width * 3).ceil());
    expect(visibleImage.height, (size.height * 3).ceil());

    await tap(find.byTooltip('Hide song details'));
    await tester.pumpAndSettle();
    expect(song, findsNothing);
    expect(inPoster(find.text('Hidden for sharing')), findsWidgets);
    final privateSize = tester.getSize(poster);
    await tap(find.text('Save PNG'));
    final privateImage = await captured(1, false);
    await tester.pumpAndSettle();
    expect(privateImage.width, (privateSize.width * 3).ceil());
    expect(privateImage.height, (privateSize.height * 3).ceil());
    final alpha = await tester.runAsync(
      () async =>
          (await privateImage.toByteData(format: ui.ImageByteFormat.rawRgba))!
              .getUint8(3),
    );
    expect(alpha, 255, reason: 'rounded card corners remain opaque on export');
    visibleImage.dispose();
    privateImage.dispose();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final demoOverview = LibraryOverview.fromTracks([current], isDemo: true);
    await _pumpOverview(
      tester,
      width: 430,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: demoOverview,
        snapshotHistory: SnapshotHistory(
          snapshots: [
            DailyLibrarySnapshot.fromOverview(
              LibraryOverview.fromTracks([track], isDemo: true),
              capturedAt: start,
              source: 'demo',
            ),
            DailyLibrarySnapshot.fromOverview(
              demoOverview,
              capturedAt: now,
              source: 'demo',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openOverviewDisclosure(tester, 'Recap highlights');
    final sampleLabel = inPoster(
      find.byKey(const ValueKey('recap-sample-label')),
    );
    expect(sampleLabel, findsOneWidget);
    expect(tester.widget<Text>(sampleLabel).data, 'Sample data');
    await tap(find.text('Share'));
    final sampleImage = await captured(2, true, sample: true);
    sampleImage.dispose();
    expect(tester.takeException(), isNull);
  });

  for (final (language, title) in [
    (AppLanguage.japanese, 'リキャップ'),
    (AppLanguage.chineseSimplified, '回顾'),
    (AppLanguage.korean, '리캡'),
  ]) {
    testWidgets('large poster title is localized in ${language.name}', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      await _pumpOverview(tester, width: 390, language: language);
      await tester.pumpAndSettle();
      final disclosure = find.byKey(
        const PageStorageKey<String>('overview-recap-disclosure'),
      );
      await _scrollOverviewDisclosureIntoView(tester, disclosure);
      await tester.tap(disclosure);
      await tester.pumpAndSettle();
      final poster = find.byKey(const ValueKey('recap-poster'));
      await tester.ensureVisible(poster);
      tester.platformDispatcher.textScaleFactorTestValue = 1.4;
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: poster, matching: find.text(title)),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'recap reports the measured boundary and keeps unknown apart from zero',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final now = DateTime.now();
      final friday = DateTime(now.year, now.month, now.day - now.weekday - 2);
      final skipped = _calendarTrack(
        'only-skips',
        'Skip-only track',
        'Artist',
        2,
      );
      final updated = skipped.copyWith(skipCount: 6);
      final old = LibraryOverview.fromTracks([skipped], isDemo: false);
      final overview = LibraryOverview.fromTracks([updated], isDemo: false);
      final baseline = DailyLibrarySnapshot.fromOverview(
        old,
        capturedAt: friday,
      );
      final latest = DailyLibrarySnapshot.fromOverview(
        overview,
        capturedAt: now,
      );
      for (final known in [false, true]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await _pumpOverview(
          tester,
          statsState: MusicStatsState(
            authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
            overview: overview,
            snapshotHistory: SnapshotHistory(
              snapshots: [if (known) baseline, latest],
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _openOverviewDisclosure(tester, 'Recap highlights');
        final poster = find.byKey(const ValueKey('recap-poster'));
        Finder within(Finder target) =>
            find.descendant(of: poster, matching: target);
        final range = within(
          find.byKey(const ValueKey('recap-measured-range')),
        );
        expect(within(find.textContaining('Skip-only track')), findsNothing);
        if (known) {
          expect(within(find.text('0 plays')), findsOneWidget);
          expect(
            within(find.text('Cross-boundary observation')),
            findsOneWidget,
          );
          final format = friday.year == now.year
              ? DateFormat.MMMd('en')
              : DateFormat.yMMMd('en');
          expect(
            tester.widget<Text>(range).data,
            'Measured ${format.format(friday)} – ${format.format(now)}',
          );
        } else {
          expect(range, findsNothing);
          expect(within(find.text('0 plays')), findsNothing);
          expect(within(find.text('Not enough records')), findsNWidgets(3));
          expect(within(find.text('No sharp change')), findsNothing);
        }
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('recap labels matched completed prefixes and an observed zero', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    // A deterministic scan date makes this fixture independent of the month
    // and day on which the test suite runs.
    final scanDate = DateTime(2027, 3, 4, 14);
    LibraryTrack counter(int count) =>
        _calendarTrack('comparison', 'Comparison Track', 'Artist', count);
    final track = counter(135);
    final overview = _comparisonOverviewAt(scanDate, track);
    DailyLibrarySnapshot observation(DateTime date, int count) =>
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([counter(count)], isDemo: false),
          capturedAt: date,
        );
    for (final known in [true, false]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _pumpOverview(
        tester,
        width: 390,
        statsState: MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
          overview: overview,
          snapshotHistory: SnapshotHistory(
            snapshots: [
              if (known) observation(DateTime(2027, 2, 1), 100),
              observation(DateTime(2027, 2, 3), 100),
              observation(DateTime(2027, 3, 1), 111),
              observation(DateTime(2027, 3, 3), 119),
              observation(scanDate, 135),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _openOverviewDisclosure(tester, 'Recap highlights');
      final month = find.text('Month');
      await _scrollOverviewDisclosureIntoView(tester, month);
      await tester.tap(month);
      await tester.pumpAndSettle();
      final comparison = find.byKey(
        const ValueKey('recap-completed-comparison'),
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('recap-period-heading')))
            .data,
        'Cross-boundary observation',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('recap-period-target')))
            .data,
        'This month',
      );
      expect(find.text('Observed interval highlights'), findsOneWidget);
      if (known) {
        expect(comparison, findsOneWidget);
        expect(
          find.descendant(of: comparison, matching: find.text('0 plays')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: comparison, matching: find.text('8 plays')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: comparison,
            matching: find.text('Observed change: +8 plays'),
          ),
          findsOneWidget,
        );
        final format = DateFormat.yMMMd('en');
        for (final start in [DateTime(2027, 2, 1), DateTime(2027, 3, 1)]) {
          expect(
            find.descendant(
              of: comparison,
              matching: find.text(
                '${format.format(start)} – ${format.format(DateTime(start.year, start.month, 3))}',
              ),
            ),
            findsOneWidget,
          );
        }
      } else {
        expect(comparison, findsNothing);
        expect(
          find.byKey(const ValueKey('recap-comparison-unavailable')),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('recap Jan 2 excludes the cross-year gain from day comparison', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final before = DateTime(2026, 12, 30, 12);
    final now = DateTime(2027, 1, 2, 12);
    final old = _calendarTrack('comparison', 'Comparison Track', 'Artist', 120);
    final latest = old.copyWith(playCount: 128);
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
        overview: _comparisonOverviewAt(now, latest),
        snapshotHistory: SnapshotHistory(
          snapshots: [
            DailyLibrarySnapshot.fromOverview(
              _comparisonOverviewAt(before, old),
              capturedAt: before,
            ),
            DailyLibrarySnapshot.fromOverview(
              _comparisonOverviewAt(now, latest),
              capturedAt: now,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _openOverviewDisclosure(tester, 'Recap highlights');
    final month = find.text('Month');
    await _scrollOverviewDisclosureIntoView(tester, month);
    await tester.tap(month);
    await tester.pumpAndSettle();
    final poster = find.byKey(const ValueKey('recap-poster'));
    Finder within(Finder f) => find.descendant(of: poster, matching: f);
    expect(
      tester
          .widget<Text>(
            within(find.byKey(const ValueKey('recap-period-heading'))),
          )
          .data,
      'Cross-boundary observation',
    );
    expect(
      tester
          .widget<Text>(
            within(find.byKey(const ValueKey('recap-period-target'))),
          )
          .data,
      'This month',
    );
    expect(within(find.text('8 plays')), findsOneWidget);
    final format = DateFormat.yMMMd('en');
    expect(
      tester
          .widget<Text>(
            within(find.byKey(const ValueKey('recap-measured-range'))),
          )
          .data,
      'Measured ${format.format(before)} – ${format.format(now)}',
    );
    expect(
      within(find.byKey(const ValueKey('recap-completed-comparison'))),
      findsNothing,
    );
    expect(
      within(find.byKey(const ValueKey('recap-comparison-unavailable'))),
      findsOneWidget,
    );
    expect(within(find.text('Observed interval highlights')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'recap counts first-heard artists for the selected share period',
    (tester) async {
      final now = DateTime.now();
      final weekStart = DateTime(
        now.year,
        now.month,
        now.day - now.weekday + 1,
      );
      final monthStart = DateTime(now.year, now.month);
      final yearStart = DateTime(now.year);
      final baseline = (weekStart.isBefore(yearStart) ? weekStart : yearStart)
          .subtract(const Duration(days: 1));

      LibraryTrack song(
        String id,
        String artist,
        int plays,
        DateTime playedAt,
      ) => _calendarTrack(
        id,
        id,
        artist,
        plays,
      ).copyWith(lastPlayedAt: playedAt);
      final anchor = _calendarTrack('anchor', 'Anchor', 'Anchor Artist', 0);
      final overview = LibraryOverview.fromTracks([
        anchor,
        song('week-a', 'new   voices', 1, now),
        song('week-b', ' New VOICES ', 1, now),
        song('month', 'Month Artist', 1, monthStart),
        song('year', 'Year Artist', 1, yearStart),
        song('returning-new-song', 'returning act', 1, now),
        song('imported', 'Imported Artist', 42, now),
        song('unidentified', 'Unknown Artist', 1, now),
      ], isDemo: false);
      final history = SnapshotHistory(
        snapshots: [
          DailyLibrarySnapshot.fromOverview(
            LibraryOverview.fromTracks([
              anchor,
              song(
                'returning-old-song',
                '  RETURNING  Act ',
                10,
                baseline.subtract(const Duration(days: 1)),
              ),
            ], isDemo: false),
            capturedAt: baseline.subtract(const Duration(days: 1)),
          ),
          DailyLibrarySnapshot.fromOverview(
            LibraryOverview.fromTracks([anchor], isDemo: false),
            capturedAt: baseline,
          ),
          DailyLibrarySnapshot.fromOverview(overview, capturedAt: now),
        ],
      );
      await _pumpOverview(
        tester,
        statsState: MusicStatsState(
          authorizationStatus: MusicLibraryAuthorizationStatus.authorized,
          overview: overview,
          snapshotHistory: history,
        ),
      );
      await tester.pumpAndSettle();
      await _openOverviewDisclosure(tester, 'Recap highlights');

      void expectNewArtistCount(DateTime start) {
        final count = [
          now,
          monthStart,
          yearStart,
        ].where((date) => !date.isBefore(start)).length;
        final line = find.ancestor(
          of: find.text('New artists'),
          matching: find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == '_RecapLine',
          ),
        );
        expect(
          find.descendant(of: line, matching: find.text('$count')),
          findsOneWidget,
        );
      }

      expectNewArtistCount(weekStart);
      for (final (scope, start) in [
        ('Month', monthStart),
        ('Summary', yearStart),
      ]) {
        final button = find.text(scope);
        await _scrollOverviewDisclosureIntoView(tester, button);
        await tester.tap(button);
        await tester.pumpAndSettle();
        expectNewArtistCount(start);
      }
    },
  );

  testWidgets('stale denied-access history is not shown as this period', (
    tester,
  ) async {
    final now = DateTime.now();
    final previousTrack = LibraryTrack(
      id: 'stale-recap',
      title: 'Stale recap track',
      artist: 'Unavailable Artist',
      albumTitle: 'Old Counts',
      playCount: 100,
      skipCount: 0,
      duration: const Duration(minutes: 3),
      lastPlayedAt: now.subtract(const Duration(days: 30)),
      isCloudItem: false,
    );
    final currentTrack = previousTrack.copyWith(playCount: 1100);
    final history = SnapshotHistory(
      snapshots: [
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([previousTrack], isDemo: false),
          capturedAt: now.subtract(const Duration(days: 30)),
        ),
        DailyLibrarySnapshot.fromOverview(
          LibraryOverview.fromTracks([currentTrack], isDemo: false),
          capturedAt: now.subtract(const Duration(days: 20)),
        ),
      ],
    );
    await _pumpOverview(
      tester,
      statsState: MusicStatsState(
        authorizationStatus: MusicLibraryAuthorizationStatus.denied,
        overview: LibraryOverview.fromTracks([currentTrack], isDemo: false),
        snapshotHistory: history,
        snapshotRecordingEnabled: true,
      ),
    );
    await tester.pumpAndSettle();

    await _openOverviewDisclosure(tester, 'Recap highlights');
    expect(find.text('Waiting'), findsOneWidget);
    expect(find.text('1,000'), findsNothing);
  });

  testWidgets('opens an album completion list', (tester) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    await _openOverviewDisclosure(tester, 'Taste and collection');
    final album = find.text('Small Signals');
    await tester.scrollUntilVisible(
      album,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(album);
    await tester.pumpAndSettle();

    expect(find.textContaining('Album songs'), findsOneWidget);
  });

  testWidgets('loads more album completion rows', (tester) async {
    await _pumpOverview(tester, tracks: _albumCompletionTracks());
    await tester.pumpAndSettle();

    await _openOverviewDisclosure(tester, 'Taste and collection');
    final albumCompletion = find.text('Album completion');
    await tester.scrollUntilVisible(
      albumCompletion,
      420,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Album 05'), findsNothing);

    final loadMoreButton = find.text('Show 3 more');
    await tester.ensureVisible(loadMoreButton);
    await tester.tap(loadMoreButton);
    await tester.pumpAndSettle();

    expect(find.text('Album 05'), findsOneWidget);
    expect(find.text('Album 07'), findsOneWidget);
    expect(loadMoreButton, findsNothing);
  });

  testWidgets('opens a release decade list from expanded listening maps', (
    tester,
  ) async {
    await _pumpOverview(tester);
    await tester.pumpAndSettle();

    await _openExpandedListeningMaps(tester);

    final decadeRow = find.text('2010s');
    await tester.ensureVisible(decadeRow);
    await tester.tap(decadeRow);
    await tester.pumpAndSettle();

    expect(find.textContaining('Release decade songs'), findsOneWidget);
  });
}

class _RecapSharePlatform extends SharePlatform {
  final calls = <ShareParams>[];

  @override
  Future<ShareResult> share(ShareParams params) async {
    calls.add(params);
    return const ShareResult('recap-test', ShareResultStatus.success);
  }
}

Future<void> _openOverviewDisclosure(WidgetTester tester, String title) async {
  final disclosure = find.text(title);
  await _scrollOverviewDisclosureIntoView(tester, disclosure);
  await tester.tap(disclosure);
  await tester.pumpAndSettle();
}

Future<void> _scrollOverviewDisclosureIntoView(
  WidgetTester tester,
  Finder disclosure,
) async {
  final visible = disclosure.hitTestable();
  for (var attempt = 0; attempt < 60; attempt += 1) {
    if (visible.evaluate().isNotEmpty) return;
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
    await tester.pumpAndSettle();
  }
  expect(visible, findsOneWidget);
}

Future<void> _openExpandedListeningMaps(WidgetTester tester) async {
  final expandButton = find.byTooltip('Expand listening maps');
  await _scrollOverviewUntilVisible(tester, expandButton);
  await tester.tap(expandButton);
  await tester.pumpAndSettle();
}

Future<void> _scrollOverviewUntilVisible(
  WidgetTester tester,
  Finder target,
) async {
  for (var attempt = 0; attempt < 30; attempt += 1) {
    if (target.evaluate().isNotEmpty) {
      await tester.ensureVisible(target.first);
      await tester.pumpAndSettle();
      return;
    }
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
  }
  expect(target, findsWidgets);
}

Future<void> _pumpOverview(
  WidgetTester tester, {
  List<LibraryTrack>? tracks,
  bool snapshotRecordingEnabled = false,
  MusicStatsState? statsState,
  AppLanguage language = AppLanguage.english,
  double width = 900,
  double textScaleFactor = 1,
}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 1200);
  tester.platformDispatcher.textScaleFactorTestValue = textScaleFactor;
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        appLanguageProvider.overrideWith(
          () => _FixedLanguageController(language),
        ),
        homeSectionProvider.overrideWith(
          () => _FixedHomeSectionController(HomeSection.overview),
        ),
        if (statsState != null)
          musicStatsControllerProvider.overrideWith(
            () => _StaticMusicStatsController(statsState),
          )
        else if (tracks != null)
          musicStatsControllerProvider.overrideWith(
            () => _FixedMusicStatsController(
              tracks,
              snapshotRecordingEnabled: snapshotRecordingEnabled,
            ),
          ),
      ],
      child: const SongBriefApp(),
    ),
  );
}

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

LibraryOverview _comparisonOverviewAt(DateTime scanDate, LibraryTrack track) {
  final source = LibraryOverview.fromTracks([track], isDemo: false);
  return LibraryOverview(
    tracks: source.tracks,
    topTracks: source.topTracks,
    topArtists: source.topArtists,
    topAlbums: source.topAlbums,
    recentTracks: source.recentTracks,
    recentTrackDetails: source.recentTrackDetails,
    totalPlayCount: source.totalPlayCount,
    totalSkipCount: source.totalSkipCount,
    totalListeningSeconds: source.totalListeningSeconds,
    totalArtists: source.totalArtists,
    totalAlbums: source.totalAlbums,
    generatedAt: scanDate,
    isDemo: false,
    tracksById: {track.id: track},
    tracksByArtist: {
      track.artist: [track],
    },
    tracksByAlbumArtist: const {},
    tracksByAlbum: {
      track.albumTitle: [track],
    },
    tracksByGenre: const {},
    tracksByPlaylist: const {},
    searchTexts: const ['comparison track artist'],
    tracksByRecent: source.tracksByRecent,
    tracksByPlayCount: source.tracksByPlayCount,
    tracksBySkipCount: source.tracksBySkipCount,
    tracksByTitle: source.tracksByTitle,
  );
}

LibraryTrack _calendarTrack(
  String id,
  String title,
  String artist,
  int playCount,
) {
  return LibraryTrack(
    id: id,
    title: title,
    artist: artist,
    albumTitle: 'Calendar Test',
    playCount: playCount,
    skipCount: 0,
    duration: const Duration(minutes: 3),
    isCloudItem: false,
  );
}

class _StaticMusicStatsController extends MusicStatsController {
  _StaticMusicStatsController(this.statsState);

  final MusicStatsState statsState;

  @override
  Future<MusicStatsState> build() async => statsState;
}

class _FixedMusicStatsController extends MusicStatsController {
  _FixedMusicStatsController(
    this.tracks, {
    required this.snapshotRecordingEnabled,
  });

  final List<LibraryTrack> tracks;
  final bool snapshotRecordingEnabled;

  @override
  Future<MusicStatsState> build() async {
    return MusicStatsState(
      authorizationStatus: MusicLibraryAuthorizationStatus.unsupported,
      overview: LibraryOverview.fromTracks(tracks, isDemo: true),
      snapshotHistory: SnapshotHistory.empty,
      snapshotRecordingEnabled: snapshotRecordingEnabled,
    );
  }
}

class _FixedLanguageController extends AppLanguageController {
  _FixedLanguageController(this.language);

  final AppLanguage language;

  @override
  AppLanguage build() {
    return language;
  }
}

class _FixedHomeSectionController extends HomeSectionController {
  _FixedHomeSectionController(this.section);

  final HomeSection section;

  @override
  HomeSection build() {
    return section;
  }
}

List<LibraryTrack> _albumCompletionTracks() {
  return List.generate(7, (index) {
    final number = index + 1;
    return LibraryTrack(
      id: 'album-completion-$number',
      title: 'Track $number',
      artist: 'Test Artist',
      albumTitle: 'Album ${number.toString().padLeft(2, '0')}',
      albumArtist: 'Test Artist',
      playCount: 10 - index,
      skipCount: index,
      duration: const Duration(minutes: 3),
      releaseDate: DateTime(2020, 1, number),
      isCloudItem: false,
    );
  }, growable: false);
}

List<LibraryTrack> _heatmapSelectionTracks() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day, 9);
  final yesterday = today.subtract(const Duration(days: 1));
  return [
    LibraryTrack(
      id: 'heatmap-today',
      title: 'Today Heatmap Track',
      artist: 'Today Artist',
      albumTitle: 'Daily Signals',
      playCount: 16,
      skipCount: 0,
      duration: const Duration(minutes: 3),
      lastPlayedAt: today,
      isCloudItem: false,
    ),
    LibraryTrack(
      id: 'heatmap-yesterday-peak',
      title: 'Yesterday Peak Track',
      artist: 'Peak Artist',
      albumTitle: 'Daily Signals',
      playCount: 160,
      skipCount: 0,
      duration: const Duration(minutes: 3),
      lastPlayedAt: yesterday,
      isCloudItem: false,
    ),
  ];
}

List<LibraryTrack> _releaseYearAccessibilityTracks() {
  return [
    for (var index = 0; index < 3; index++)
      LibraryTrack(
        id: 'release-year-accessibility-$index',
        title: 'Release Year Track $index',
        artist: 'Accessibility Artist',
        albumTitle: 'Release Years',
        playCount: 10 + index,
        skipCount: 0,
        duration: const Duration(minutes: 3),
        releaseDate: DateTime(2019 + index, 1, 1),
        isCloudItem: false,
      ),
  ];
}
