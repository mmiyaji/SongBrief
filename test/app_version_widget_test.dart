import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:songbrief/src/app.dart';
import 'package:songbrief/src/domain/music_stats_state.dart';
import 'package:songbrief/src/features/home/home_controller.dart';
import 'package:songbrief/src/settings/app_preferences.dart';
import 'package:songbrief/src/settings/snapshot_preferences.dart';

import '../tool/fixtures/store_demo.dart';

void main() {
  testWidgets(
    'App Info shows the platform marketing version and archive build independently',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      PackageInfo.setMockInitialValues(
        appName: 'SongBrief',
        packageName: 'app.songbrief.songbrief',
        version: '27.101.1',
        buildNumber: '2701011200',
        buildSignature: '',
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final container = ProviderContainer(
        overrides: [
          homeSectionProvider.overrideWith(_Settings.new),
          appLanguageProvider.overrideWith(_English.new),
          snapshotCloudSyncProvider.overrideWith(_Local.new),
          musicStatsControllerProvider.overrideWith(_Stats.new),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const SongBriefApp(),
        ),
      );
      await tester.pumpAndSettle();
      final about = find.byKey(const ValueKey('settings-category-about'));
      await tester.tap(about);
      await tester.pumpAndSettle();
      expect(find.text('27.101.1+2701011200'), findsOneWidget);
      expect(find.text('1.0.1+2'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}

class _Settings extends HomeSectionController {
  @override
  HomeSection build() => HomeSection.settings;
}

class _English extends AppLanguageController {
  @override
  AppLanguage build() => AppLanguage.english;
}

class _Local extends SnapshotCloudSyncController {
  @override
  bool build() => false;
}

class _Stats extends MusicStatsController {
  @override
  Future<MusicStatsState> build() async => websiteDemoState();
}
