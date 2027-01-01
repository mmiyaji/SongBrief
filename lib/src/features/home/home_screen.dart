import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' show ImageByteFormat, ImageFilter;
import 'dart:ui' as ui show TextDirection;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/apple_music_link.dart';
import '../../domain/calendar_ranking.dart';
import '../../domain/recap_period_comparison.dart';
import '../../domain/library_load_progress.dart';
import '../../domain/library_overview.dart';
import '../../domain/library_snapshot.dart';
import '../../domain/listening_activity.dart';
import '../../domain/song_replay_history.dart';
import '../../domain/library_track.dart';
import '../../domain/music_library_authorization.dart';
import '../../domain/music_stats_state.dart';
import '../../domain/supplemental_listening_history.dart';
import '../../analytics/crash_reporting.dart';
import '../../data/music_library_channel.dart';
import '../../data/music_stats_repository.dart';
import '../../data/listening_diagnostics.dart';
import '../../data/startup_diagnostics.dart';
import '../../data/private_diagnostics.dart';
import '../../export/library_exporter.dart';
import '../../localization/app_text.dart';
import '../../localization/additional_copy.dart';
import '../../monetization/ad_consent.dart';
import '../../monetization/ad_banner_slot.dart';
import '../../settings/app_lock.dart';
import '../../settings/app_preferences.dart';
import '../../settings/demo_library_preferences.dart';
import '../../settings/library_filter_preferences.dart';
import '../../settings/snapshot_preferences.dart';
import '../../settings/supplemental_history_preferences.dart';
import '../../theme/app_theme.dart';
import 'home_controller.dart';
import 'counted_listening_provider.dart';
import 'recent_listening_provider.dart';
import 'supplemental_history_controller.dart';
import 'widgets/glass_surface.dart';

part 'parts/playing_section.dart';
part 'parts/song_replay_history.dart';
part 'parts/song_replay_page.dart';
part 'parts/overview_section.dart';
part 'parts/overview_listening_maps.dart';
part 'parts/overview_insights.dart';
part 'parts/overview_recaps.dart';
part 'parts/rankings_section.dart';
part 'parts/library_section.dart';
part 'parts/settings_general.dart';
part 'parts/settings_filters.dart';
part 'parts/settings_snapshots.dart';
part 'parts/settings_data.dart';
part 'parts/settings_privacy.dart';
part 'parts/external_links.dart';
part 'parts/shared_helpers.dart';

// Phone page gutters establish a single alignment edge; safe areas remain
// owned by Scaffold. Wide/rail layouts retain their existing spacing.
const _phonePageGutter = 14.0;

double _phoneGutter(
  BuildContext context,
  double wide, {
  double compact = _phonePageGutter,
}) => MediaQuery.sizeOf(context).width < 720 ? compact : wide;

const _privacyPolicyUrl = 'https://songbrief.ruhenheim.org/privacy/';
const _pullRefreshIndicatorTimeout = Duration(seconds: 12);
const _termsOfUseUrl = 'https://songbrief.ruhenheim.org/terms/';
const _officialWebsiteUrl = 'https://songbrief.ruhenheim.org/';
const _authorUrl = 'https://ruhenheim.org';

final _appVersionLabelProvider = FutureProvider<String>((ref) async {
  final packageInfo = await PackageInfo.fromPlatform();
  return _formatAppVersion(packageInfo);
});

String _formatAppVersion(PackageInfo packageInfo) {
  final version = packageInfo.version.trim();
  final buildNumber = packageInfo.buildNumber.trim();
  if (buildNumber.isEmpty) {
    return version;
  }
  return '$version+$buildNumber';
}

String _t(
  BuildContext context,
  String en,
  String ja, {
  String? zh,
  String? ko,
  String? template,
  List<Object?> Function()? values,
}) {
  return appText(
    context,
    en,
    ja,
    zh: zh,
    ko: ko,
    template: template,
    values: values,
  );
}

String _localeName(BuildContext context) {
  return intlFormattingLocale(Localizations.localeOf(context));
}

NumberFormat _numberFormat(BuildContext context) {
  return NumberFormat.decimalPattern(_localeName(context));
}

String _localizedFixed(BuildContext context, num value, int decimals) {
  final format = NumberFormat('0', _localeName(context))
    ..minimumFractionDigits = decimals
    ..maximumFractionDigits = decimals;
  return format.format(value);
}

DateFormat _shortDateFormat(BuildContext context) {
  // Keep the established short form for the original four languages.
  if (additionalCopyForLocale(Localizations.localeOf(context)) == null) {
    return DateFormat('M/d');
  }
  return DateFormat.Md(_localeName(context));
}

String _localizedPercent(BuildContext context, num value) {
  final format = NumberFormat.percentPattern(_localeName(context))
    ..minimumFractionDigits = 1
    ..maximumFractionDigits = 1;
  return format.format(value / 100);
}

DateFormat _dateTimeFormat(BuildContext context) {
  return DateFormat.yMMMd(_localeName(context)).add_Hm();
}

String _countLabel(
  BuildContext context,
  int count, {
  required String singular,
  required String plural,
  required String jaUnit,
  required String zhUnit,
  required String koUnit,
}) {
  final translated = additionalCountLabel(context, count, singular, plural);
  if (translated != null) return translated;
  final formatted = _numberFormat(context).format(count);
  final languageCode = Localizations.localeOf(context).languageCode;
  return switch (languageCode) {
    'ja' => '$formatted$jaUnit',
    'zh' => '$formatted$zhUnit',
    'ko' => '$formatted$koUnit',
    _ => '$formatted ${count == 1 ? singular : plural}',
  };
}

String _playCountLabel(BuildContext context, int count) {
  return _countLabel(
    context,
    count,
    singular: 'play',
    plural: 'plays',
    jaUnit: '回',
    zhUnit: '次',
    koUnit: '회',
  );
}

String _skipCountLabel(BuildContext context, int count) {
  return _countLabel(
    context,
    count,
    singular: 'skip',
    plural: 'skips',
    jaUnit: '回',
    zhUnit: '次',
    koUnit: '회',
  );
}

String _trackCountLabel(BuildContext context, int count) {
  return _countLabel(
    context,
    count,
    singular: 'track',
    plural: 'tracks',
    jaUnit: '曲',
    zhUnit: '首',
    koUnit: '곡',
  );
}

String _artistCountLabel(BuildContext context, int count) {
  return _countLabel(
    context,
    count,
    singular: 'artist',
    plural: 'artists',
    jaUnit: 'アーティスト',
    zhUnit: '位艺人',
    koUnit: '아티스트',
  );
}

String _albumCountLabel(BuildContext context, int count) {
  return _countLabel(
    context,
    count,
    singular: 'album',
    plural: 'albums',
    jaUnit: 'アルバム',
    zhUnit: '张专辑',
    koUnit: '앨범',
  );
}

String _dayCountLabel(BuildContext context, int count) {
  return _countLabel(
    context,
    count,
    singular: 'day',
    plural: 'days',
    jaUnit: '日',
    zhUnit: '天',
    koUnit: '일',
  );
}

String _trackWebSearchQuery(LibraryTrack track) {
  return _joinSearchTerms([track.title, track.artist]);
}

String _albumWebSearchQuery(LibraryTrack track) {
  return _joinSearchTerms([
    track.albumTitle,
    track.albumArtist ?? track.artist,
  ]);
}

String _artistWebSearchQuery(String artist) {
  return _joinSearchTerms([artist]);
}

String _joinSearchTerms(Iterable<String?> values) {
  return values
      .map((value) => value?.trim() ?? '')
      .where((value) => value.isNotEmpty)
      .toSet()
      .join(' ');
}

Uri _webSearchUri(String query) {
  return Uri.https('www.google.com', '/search', {'q': query});
}

String _authorizationLabel(
  BuildContext context,
  MusicLibraryAuthorizationStatus status,
) {
  return switch (status) {
    MusicLibraryAuthorizationStatus.notDetermined => _t(
      context,
      'Not requested',
      '未リクエスト',
    ),
    MusicLibraryAuthorizationStatus.authorized => _t(
      context,
      'Authorized',
      '許可済み',
    ),
    MusicLibraryAuthorizationStatus.denied => _t(context, 'Denied', '拒否'),
    MusicLibraryAuthorizationStatus.restricted => _t(
      context,
      'Restricted',
      '制限中',
    ),
    MusicLibraryAuthorizationStatus.unsupported => _t(
      context,
      'Demo mode',
      'デモモード',
    ),
  };
}

String _musicAccessStatusTooltipLabel(
  BuildContext context,
  bool isDemo,
  MusicLibraryAuthorizationStatus status,
  DateTime? lastDataRefreshAt,
) {
  final statusLabel = isDemo
      ? _t(context, 'Demo mode', 'デモモード', zh: '演示模式', ko: '데모 모드')
      : switch (status) {
          MusicLibraryAuthorizationStatus.notDetermined => _t(
            context,
            'Apple Music access not requested',
            'Apple Musicアクセス未確認',
            zh: '尚未请求 Apple Music 访问权限',
            ko: 'Apple Music 접근 권한 미요청',
          ),
          MusicLibraryAuthorizationStatus.authorized => _t(
            context,
            'Apple Music authorized',
            'Apple Music認証済み',
            zh: 'Apple Music 已授权',
            ko: 'Apple Music 인증됨',
          ),
          MusicLibraryAuthorizationStatus.denied => _t(
            context,
            'Apple Music access denied',
            'Apple Musicアクセス拒否',
            zh: 'Apple Music 访问被拒绝',
            ko: 'Apple Music 접근 거부됨',
          ),
          MusicLibraryAuthorizationStatus.restricted => _t(
            context,
            'Apple Music access restricted',
            'Apple Musicアクセス制限中',
            zh: 'Apple Music 访问受限',
            ko: 'Apple Music 접근 제한됨',
          ),
          MusicLibraryAuthorizationStatus.unsupported => _t(
            context,
            'Apple Music unavailable',
            'Apple Music利用不可',
            zh: 'Apple Music 不可用',
            ko: 'Apple Music 사용 불가',
          ),
        };

  if (lastDataRefreshAt == null) {
    return statusLabel;
  }
  final refreshedAt = _dateTimeFormat(context).format(lastDataRefreshAt);
  return '$statusLabel\n${_t(context, 'Last data update $refreshedAt', '最終データ取得 $refreshedAt', zh: '最后获取数据 $refreshedAt', ko: '마지막 데이터 가져오기 $refreshedAt', template: "Last data update {0}", values: () => [refreshedAt])}';
}

Future<void> _refreshStatsFromPull(WidgetRef ref) {
  final refresh = ref
      .read(musicStatsControllerProvider.notifier)
      .refreshStats();
  return refresh.timeout(_pullRefreshIndicatorTimeout, onTimeout: () {});
}

String _themeStyleLabel(BuildContext context, SongBriefThemeStyle style) {
  return switch (style) {
    SongBriefThemeStyle.prism => _t(context, 'Prism', 'プリズム'),
    SongBriefThemeStyle.flux => _t(context, 'Flux', 'フラックス'),
    SongBriefThemeStyle.ember => _t(context, 'Ember', 'エンバー'),
    SongBriefThemeStyle.mono => _t(context, 'Mono', 'モノ'),
    SongBriefThemeStyle.aurora => _t(context, 'Aurora', 'オーロラ'),
    SongBriefThemeStyle.grove => _t(context, 'Grove', 'グローブ'),
    SongBriefThemeStyle.pulse => _t(context, 'Pulse', 'パルス'),
    SongBriefThemeStyle.muse => _t(context, 'Muse', 'ミューズ'),
  };
}

String _themeStyleDescription(BuildContext context, SongBriefThemeStyle style) {
  return switch (style) {
    SongBriefThemeStyle.prism => _t(
      context,
      'Light-split accents for a data-first surface.',
      '光の分解をイメージしたデータ重視のテーマです。',
    ),
    SongBriefThemeStyle.flux => _t(
      context,
      'Blue and mint accents with a crisp, calm look.',
      'ブルーとミントを基調にした、すっきりしたテーマです。',
    ),
    SongBriefThemeStyle.ember => _t(
      context,
      'Pink and amber music-focused theme.',
      'ピンクとアンバーを基調にした音楽向けテーマです。',
    ),
    SongBriefThemeStyle.mono => _t(
      context,
      'High-contrast monochrome theme.',
      '白黒を基調にした高コントラストテーマです。',
    ),
    SongBriefThemeStyle.aurora => _t(
      context,
      'Magenta, ice blue, and amber accents with a polar-night feel.',
      'マゼンタ、アイスブルー、アンバーで極夜の光をイメージしたテーマです。',
    ),
    SongBriefThemeStyle.grove => _t(
      context,
      'Natural green with cyan and coral accents.',
      '自然なグリーンにシアンとコーラルを添えたテーマです。',
    ),
    SongBriefThemeStyle.pulse => _t(
      context,
      'Blue, teal, and rose accents for crisp contrast.',
      'ブルー、ティール、ローズで明快に見せるテーマです。',
    ),
    SongBriefThemeStyle.muse => _t(
      context,
      'Violet, teal, and amber accents with a softer tone.',
      'バイオレット、ティール、アンバーを柔らかく組み合わせたテーマです。',
    ),
  };
}

String _themeBrightnessLabel(
  BuildContext context,
  SongBriefThemeBrightness brightness,
) {
  return switch (brightness) {
    SongBriefThemeBrightness.dark => _t(context, 'Dark', 'ダーク'),
    SongBriefThemeBrightness.light => _t(context, 'Light', 'ライト'),
    SongBriefThemeBrightness.system => _t(context, 'System', 'システム'),
  };
}

String _themeBrightnessDescription(
  BuildContext context,
  SongBriefThemeBrightness brightness,
) {
  return switch (brightness) {
    SongBriefThemeBrightness.dark => _t(
      context,
      'Uses a dark appearance.',
      '暗い配色で表示します。',
    ),
    SongBriefThemeBrightness.light => _t(
      context,
      'Uses a light appearance.',
      '明るい配色で表示します。',
    ),
    SongBriefThemeBrightness.system => _t(
      context,
      'Follows the device appearance setting.',
      '端末の外観設定に合わせます。',
      zh: '跟随设备外观设置。',
      ko: '기기의 화면 설정을 따릅니다.',
    ),
  };
}

String _languageLabel(BuildContext context, AppLanguage language) {
  return switch (language) {
    AppLanguage.system => _t(
      context,
      'System',
      'システム (System)',
      zh: '系统 (System)',
      ko: '시스템 (System)',
    ),
    AppLanguage.japanese => '日本語 (Japanese)',
    AppLanguage.english => 'English',
    AppLanguage.chineseSimplified => '简体中文 (Simplified Chinese)',
    AppLanguage.korean => '한국어 (Korean)',
    AppLanguage.chineseTraditional => '繁體中文 (Traditional Chinese)',
    AppLanguage.spanish => 'Español',
    AppLanguage.french => 'Français',
    AppLanguage.german => 'Deutsch',
    AppLanguage.portugueseBrazil => 'Português (Brasil)',
  };
}

String _languageDescription(BuildContext context, AppLanguage language) {
  return switch (language) {
    AppLanguage.system => _t(
      context,
      'Follows the device language when available.',
      '利用可能な場合は端末の言語設定に合わせます。',
      zh: '可用时跟随设备的语言设置。',
      ko: '가능한 경우 기기의 언어 설정을 따릅니다.',
    ),
    AppLanguage.japanese => _t(
      context,
      'Uses Japanese app text.',
      'アプリ内の表示を日本語にします。',
      zh: '应用内文字将显示为日语。',
      ko: '앱 내 문구를 일본어로 표시합니다.',
    ),
    AppLanguage.english => _t(
      context,
      'Uses English app text.',
      'アプリ内の表示を英語にします。',
      zh: '应用内文字将显示为英语。',
      ko: '앱 내 문구를 영어로 표시합니다.',
    ),
    AppLanguage.chineseSimplified => _t(
      context,
      'Uses Simplified Chinese app text.',
      'アプリ内の表示を簡体字中国語にします。',
      zh: '应用内文字将显示为简体中文。',
      ko: '앱 내 문구를 중국어 간체로 표시합니다.',
    ),
    AppLanguage.korean => _t(
      context,
      'Uses Korean app text.',
      'アプリ内の表示を韓国語にします。',
      zh: '应用内文字将显示为韩语。',
      ko: '앱 내 문구를 한국어로 표시합니다.',
    ),
    AppLanguage.chineseTraditional => _t(
      context,
      'Uses Traditional Chinese app text.',
      'アプリ内の表示を繁体字中国語にします。',
      zh: '应用内文字将显示为繁体中文。',
      ko: '앱 내 문구를 중국어 번체로 표시합니다.',
    ),
    AppLanguage.spanish => _t(
      context,
      'Uses Spanish app text.',
      'アプリ内の表示をスペイン語にします。',
      zh: '应用内文字将显示为西班牙语。',
      ko: '앱 내 문구를 스페인어로 표시합니다.',
    ),
    AppLanguage.french => _t(
      context,
      'Uses French app text.',
      'アプリ内の表示をフランス語にします。',
      zh: '应用内文字将显示为法语。',
      ko: '앱 내 문구를 프랑스어로 표시합니다.',
    ),
    AppLanguage.german => _t(
      context,
      'Uses German app text.',
      'アプリ内の表示をドイツ語にします。',
      zh: '应用内文字将显示为德语。',
      ko: '앱 내 문구를 독일어로 표시합니다.',
    ),
    AppLanguage.portugueseBrazil => _t(
      context,
      'Uses Brazilian Portuguese app text.',
      'アプリ内の表示をブラジルポルトガル語にします。',
      zh: '应用内文字将显示为巴西葡萄牙语。',
      ko: '앱 내 문구를 브라질 포르투갈어로 표시합니다.',
    ),
  };
}

enum _LibraryBrowseMode {
  songs,
  artists,
  albums,
  genres,
  playlists;

  IconData get icon {
    return switch (this) {
      _LibraryBrowseMode.songs => Icons.music_note_rounded,
      _LibraryBrowseMode.artists => Icons.person_rounded,
      _LibraryBrowseMode.albums => Icons.album_rounded,
      _LibraryBrowseMode.genres => Icons.category_rounded,
      _LibraryBrowseMode.playlists => Icons.playlist_play_rounded,
    };
  }
}

enum _LibrarySortMode { recent, plays, skips, title }

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  DateTime? _lastResumeRefreshAt;
  late final ForegroundLibraryRefresh _foregroundRefresh;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foregroundRefresh = ref.read(foregroundLibraryRefreshProvider);
    _foregroundRefresh.setForeground(
      WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _foregroundRefresh.setForeground(false);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foregroundRefresh.setForeground(state == AppLifecycleState.resumed);
    if (state != AppLifecycleState.resumed) {
      return;
    }

    ref.read(playbackControllerProvider.notifier).syncWithPlayer();
    final now = DateTime.now();
    final lastRefresh = _lastResumeRefreshAt;
    if (lastRefresh != null &&
        now.difference(lastRefresh) < const Duration(minutes: 1)) {
      return;
    }
    _lastResumeRefreshAt = now;
    ref.read(musicStatsControllerProvider.notifier).refreshStatsSilently();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(musicStatsControllerProvider);
    final selectedSection = ref.watch(homeSectionProvider);
    final startupOverview = state.isLoading && !state.hasValue
        ? ref.watch(startupOverviewProvider)
        : null;
    final stats = state.value ?? startupOverview;
    final useIosLaunchAppearance =
        _isIosApp && state.isLoading && stats == null;
    final loadingTheme = useIosLaunchAppearance
        ? buildSongBriefTheme(
            style: SongBriefThemeStyle.mono,
            brightness: Brightness.dark,
          )
        : null;
    // Compare snapshot pairs in idle-time batches as soon as the full history
    // is loaded, so the first overview switch reads cached deltas. Listening
    // keeps the warm-up alive without rebuilding the home screen.
    final loadedHistory = state.value?.snapshotHistory;
    if (loadedHistory != null && loadedHistory.snapshots.length >= 2) {
      ref.listen(_calendarHistoryReadyProvider(loadedHistory), (_, _) {});
    }
    ref.listen(manualStatsRefreshFailureProvider, (_, failure) {
      if (failure == null) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            _t(
              context,
              'Could not refresh the music library.',
              'ミュージックライブラリを更新できませんでした。',
              zh: '无法刷新音乐资料库。',
              ko: '음악 보관함을 새로 고칠 수 없습니다.',
            ),
          ),
        ),
      );
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final useRail = constraints.maxWidth >= 720;
        final hasData = stats != null;

        final backgroundColor = useIosLaunchAppearance
            ? _iosLaunchBackground
            : Theme.of(context).colorScheme.surface;
        final scaffold = Scaffold(
          extendBody: hasData && !useRail,
          backgroundColor: backgroundColor,
          bottomNavigationBar: !useRail
              ? Offstage(
                  offstage: !hasData,
                  child: ExcludeFocus(
                    excluding: !hasData,
                    child: _MobilePlaybackChrome(stats: stats),
                  ),
                )
              : null,
          body: Stack(
            children: [
              ColoredBox(
                color: backgroundColor,
                child: const SizedBox.expand(),
              ),
              SafeArea(
                bottom: useRail,
                child: state.when(
                  skipLoadingOnReload: state.hasValue,
                  skipError: true,
                  data: (stats) => _AdaptiveShell(
                    stats: stats,
                    selectedSection: selectedSection,
                    useRail: useRail,
                  ),
                  error: (_, _) => const _ErrorState(),
                  loading: () => startupOverview != null
                      ? _AdaptiveShell(
                          stats: startupOverview,
                          selectedSection: selectedSection,
                          useRail: useRail,
                          historyPending: true,
                        )
                      : loadingTheme == null
                      ? const _LoadingState()
                      : Theme(
                          data: loadingTheme.copyWith(
                            colorScheme: loadingTheme.colorScheme.copyWith(
                              // Accent colors from the iOS app icon.
                              primary: const Color(0xFF61DFD0),
                              secondary: const Color(0xFFD9F53A),
                              tertiary: const Color(0xFF667CFF),
                            ),
                          ),
                          child: const _LoadingState(),
                        ),
                ),
              ),
            ],
          ),
        );
        return _isIosApp
            ? AnnotatedRegion<SystemUiOverlayStyle>(
                value:
                    useIosLaunchAppearance ||
                        Theme.of(context).brightness == Brightness.dark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark,
                child: scaffold,
              )
            : scaffold;
      },
    );
  }
}

class _AdaptiveShell extends StatelessWidget {
  const _AdaptiveShell({
    required this.stats,
    required this.selectedSection,
    required this.useRail,
    this.historyPending = false,
  });

  final MusicStatsState stats;
  final HomeSection selectedSection;
  final bool useRail;
  final bool historyPending;

  @override
  Widget build(BuildContext context) {
    final content = _StatsContent(
      stats: stats,
      selectedSection: selectedSection,
      useRail: useRail,
      historyPending: historyPending,
    );

    if (!useRail) {
      return content;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SideTabs(stats: stats, selectedSection: selectedSection),
        Expanded(child: content),
      ],
    );
  }
}

class _BottomTabs extends ConsumerStatefulWidget {
  const _BottomTabs();

  @override
  ConsumerState<_BottomTabs> createState() => _BottomTabsState();
}

class _BottomTabsState extends ConsumerState<_BottomTabs> {
  HomeSection? _lastTappedSection;
  Timer? _tabTapTimer;

  @override
  void dispose() {
    _tabTapTimer?.cancel();
    super.dispose();
  }

  void _selectDestination(int index) {
    final section = HomeSection.values[index];
    final isDoubleTap =
        _lastTappedSection == section &&
        ref.read(homeSectionProvider) == section;
    _tabTapTimer?.cancel();
    if (isDoubleTap) {
      _lastTappedSection = null;
      final binding = WidgetsBinding.instance;
      // Let a tab selected by the first tap attach its scroll position.
      binding.addPostFrameCallback((_) {
        if (!mounted || ref.read(homeSectionProvider) != section) return;
        final controller = PrimaryScrollController.maybeOf(context);
        if (controller == null || controller.positions.length != 1) return;
        final position = controller.position;
        if (position.hasContentDimensions) {
          position.jumpTo(position.minScrollExtent);
        }
      });
      binding.ensureVisualUpdate();
      return;
    }

    _lastTappedSection = section;
    _tabTapTimer = Timer(kDoubleTapTimeout, () => _lastTappedSection = null);
    ref.read(homeSectionProvider.notifier).setSection(section);
  }

  @override
  Widget build(BuildContext context) {
    final selectedSection = ref.watch(homeSectionProvider);
    final theme = Theme.of(context);
    final available =
        (MediaQuery.sizeOf(context).width - 44) / HomeSection.values.length;
    final labelStyle = theme.navigationBarTheme.labelTextStyle?.resolve({
      WidgetState.selected,
    });
    final textScaler = MediaQuery.textScalerOf(context);
    final longLocale = const {
      'de',
      'es',
      'fr',
      'pt',
    }.contains(Localizations.localeOf(context).languageCode);
    final useCompactLabels =
        MediaQuery.sizeOf(context).width < 360 ||
        textScaler.scale(11) > 14 ||
        (longLocale &&
            HomeSection.values.any((section) {
              final painter = TextPainter(
                text: TextSpan(
                  text: _sectionLabel(context, section),
                  style: labelStyle,
                ),
                textDirection: Directionality.of(context),
                textScaler: textScaler,
                maxLines: 1,
              )..layout();
              final wide = painter.width > available - 8;
              painter.dispose();
              return wide;
            }));
    return NavigationBar(
      selectedIndex: selectedSection.index,
      height: 72,
      backgroundColor: Colors.transparent,
      indicatorColor: theme.colorScheme.primary.withValues(alpha: 0.22),
      indicatorShape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(9)),
      ),
      destinations: _navigationDestinations(context, compact: useCompactLabels),
      onDestinationSelected: _selectDestination,
    );
  }
}

class _MobilePlaybackChrome extends ConsumerWidget {
  const _MobilePlaybackChrome({required this.stats});

  final MusicStatsState? stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final playback = ref.watch(playbackControllerProvider);
    final selectedSection = ref.watch(homeSectionProvider);
    final transportVisibility = ref.watch(_heroTransportVisibilityProvider);
    final overview = stats?.overview;
    final activeTrack = overview == null
        ? null
        : _playbackTrack(overview, playback);
    final track = activeTrack ?? overview?.latestTrack;
    final isLight = colors.brightness == Brightness.light;
    const radius = BorderRadius.all(Radius.circular(16));
    return SafeArea(
      key: const ValueKey('mobile-playback-chrome'),
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          _phonePageGutter,
          0,
          _phonePageGutter,
          10,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: kIsWeb
                ? const []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isLight ? 0.06 : 0.10,
                      ),
                      blurRadius: 14,
                      offset: const Offset(0, 4),
                    ),
                  ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              enabled: !kIsWeb,
              filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surface.withValues(
                    alpha: isLight || kIsWeb ? 0.97 : 0.86,
                  ),
                  borderRadius: radius,
                  border: Border.all(
                    color: colors.primary.withValues(alpha: 0.14),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 6, 6, 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (track != null) ...[
                        ValueListenableBuilder<bool>(
                          valueListenable: transportVisibility,
                          builder: (context, heroVisible, _) => _MiniPlayerBar(
                            track: track,
                            showTransport:
                                selectedSection != HomeSection.playing ||
                                !heroVisible,
                          ),
                        ),
                        const SizedBox(height: 2),
                      ],
                      const _BottomTabs(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MiniPlayerBar extends ConsumerWidget {
  const _MiniPlayerBar({required this.track, required this.showTransport});

  final LibraryTrack track;
  final bool showTransport;

  // Reserve the same geometry for both presentation modes. The full player
  // and its condensed detail affordance must never resize the bottom chrome
  // or reflow the title while the hero transport scrolls in/out of view.
  static const double _controlExtent = 48;
  static const double _trailingExtent = _controlExtent * 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final artwork = ref.watch(trackArtworkProvider(track.id));
    final playback = ref.watch(playbackControllerProvider);
    final busy = playback.isBusy;
    final isPlaying = playback.isTrackPlaying(track.id, track: track);
    final colors = theme.colorScheme;
    final isLight = colors.brightness == Brightness.light;
    return DecoratedBox(
      key: const ValueKey('mini-player'),
      decoration: BoxDecoration(
        // The enclosing mobile chrome owns the outline. A distinct inset
        // surface identifies the player without another nested border.
        color: isLight
            ? colors.surfaceContainerHighest
            : colors.surfaceContainerHighest.withValues(alpha: 0.48),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Material(
                color: Colors.transparent,
                child: Tooltip(
                  message: _t(
                    context,
                    'Show current track details',
                    '再生中の曲の詳細を表示',
                    zh: '显示当前歌曲详情',
                    ko: '현재 곡 상세 보기',
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      _showTrackDetailSheet(context, track);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            _MiniArtwork(
                              track: track,
                              artwork: artwork,
                              dimension: 38,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                track.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: theme.colorScheme.onSurface,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            if (!showTransport)
                              const SizedBox(
                                width: _trailingExtent,
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Icon(
                                    Icons.chevron_right_rounded,
                                    size: 20,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showTransport) ...[
              SizedBox.square(
                dimension: _controlExtent,
                child: IconButton(
                  onPressed: busy
                      ? null
                      : () {
                          ref
                              .read(playbackControllerProvider.notifier)
                              .toggleTrack(track.id);
                        },
                  tooltip: isPlaying
                      ? _t(context, 'Pause', '一時停止')
                      : _t(context, 'Play', '再生'),
                  icon: Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                ),
              ),
              SizedBox.square(
                dimension: _controlExtent,
                child: IconButton(
                  onPressed: busy
                      ? null
                      : () {
                          ref
                              .read(playbackControllerProvider.notifier)
                              .skipToNext();
                        },
                  tooltip: _t(context, 'Next', '次へ'),
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MiniArtwork extends StatelessWidget {
  const _MiniArtwork({
    required this.track,
    required this.artwork,
    this.dimension = 38,
  });

  final LibraryTrack track;
  final AsyncValue<Uint8List?> artwork;
  final double dimension;

  @override
  Widget build(BuildContext context) {
    final bytes = artwork.asData?.value;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: dimension,
        child: bytes == null
            ? track.artworkAsset == null
                  ? ColoredBox(
                      color: Theme.of(context).colorScheme.primary
                          .withValues(alpha: 0.18),
                      child: Icon(
                        Icons.album_rounded,
                        color: Theme.of(context).colorScheme.primary,
                        size: 22,
                      ),
                    )
                  : Image.asset(track.artworkAsset!, fit: BoxFit.cover)
            : Image.memory(bytes, fit: BoxFit.cover),
      ),
    );
  }
}

class _SideTabs extends ConsumerWidget {
  const _SideTabs({required this.stats, required this.selectedSection});

  final MusicStatsState stats;
  final HomeSection selectedSection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final width = MediaQuery.sizeOf(context).width;
    final extended = width >= 980;
    final playback = ref.watch(playbackControllerProvider);
    final track =
        _playbackTrack(stats.overview, playback) ?? stats.overview.latestTrack;
    final artwork = track == null
        ? null
        : ref.watch(trackArtworkProvider(track.id));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 0, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(
            end: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: NavigationRail(
                selectedIndex: selectedSection.index,
                backgroundColor: Colors.transparent,
                extended: extended,
                minExtendedWidth: 188,
                leading: const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: _AppBrandIcon(size: 44),
                ),
                destinations: HomeSection.values
                    .map(
                      (section) => NavigationRailDestination(
                        icon: Icon(_sectionIcon(section)),
                        selectedIcon: Icon(_sectionSelectedIcon(section)),
                        label: Text(_sectionLabel(context, section)),
                      ),
                    )
                    .toList(),
                onDestinationSelected: (index) {
                  ref
                      .read(homeSectionProvider.notifier)
                      .setSection(HomeSection.values[index]);
                },
              ),
            ),
            if (track != null && artwork != null) ...[
              const SizedBox(height: 8),
              _RailNowPlayingShortcut(
                track: track,
                artwork: artwork,
                extended: extended,
                isPlaying: playback.isTrackPlaying(track.id, track: track),
                onTap: () => ref
                    .read(homeSectionProvider.notifier)
                    .setSection(HomeSection.playing),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RailNowPlayingShortcut extends StatelessWidget {
  const _RailNowPlayingShortcut({
    required this.track,
    required this.artwork,
    required this.extended,
    required this.isPlaying,
    required this.onTap,
  });

  final LibraryTrack track;
  final AsyncValue<Uint8List?> artwork;
  final bool extended;
  final bool isPlaying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(16);
    final content = extended
        ? Row(
            children: [
              _MiniArtwork(track: track, artwork: artwork),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                isPlaying ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                color: theme.colorScheme.primary,
                size: 18,
              ),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _MiniArtwork(track: track, artwork: artwork),
              const SizedBox(height: 5),
              Icon(
                isPlaying ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                color: theme.colorScheme.primary,
                size: 17,
              ),
            ],
          );
    final tooltip = _t(
      context,
      'Open now playing: ${track.title}',
      '再生中を開く: ${track.title}',
      zh: '打开正在播放：${track.title}',
      ko: '현재 재생 열기: ${track.title}',
      template: "Open now playing: {0}",
      values: () => [track.title],
    );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Tooltip(
        message: tooltip,
        child: Semantics(
          button: true,
          label: tooltip,
          child: Material(
            key: const ValueKey('rail-now-playing-shortcut'),
            color: theme.colorScheme.primary.withValues(alpha: 0.08),
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: radius,
              onTap: onTap,
              child: Padding(
                padding: EdgeInsets.all(extended ? 8 : 7),
                child: SizedBox(width: extended ? 156 : 44, child: content),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatsContent extends ConsumerStatefulWidget {
  const _StatsContent({
    required this.stats,
    required this.selectedSection,
    required this.useRail,
    required this.historyPending,
  });

  final MusicStatsState stats;
  final HomeSection selectedSection;
  final bool useRail;
  final bool historyPending;

  @override
  ConsumerState<_StatsContent> createState() => _StatsContentState();
}

class _StatsContentState extends ConsumerState<_StatsContent> {
  final _settingsKey = GlobalKey<_SettingsSectionState>();
  final _heroTransportKey = GlobalKey();
  bool _visibilityCheckPending = false;

  void _scheduleTransportVisibilityCheck() {
    if (_visibilityCheckPending || !mounted) return;
    _visibilityCheckPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _visibilityCheckPending = false;
      if (!mounted) return;
      final visibility = ref.read(_heroTransportVisibilityProvider);
      final visible = _isHeroTransportVisible();
      if (visibility.value != visible) visibility.value = visible;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _isHeroTransportVisible() {
    if (widget.useRail || widget.selectedSection != HomeSection.playing) {
      return false;
    }
    final box = _heroTransportKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    // The Now Playing sliver retains visited panels. A kept-alive render box
    // can still have its previous size even though it is not being painted.
    for (RenderObject? node = box; node != null; node = node.parent) {
      final data = node.parentData;
      if (data is SliverMultiBoxAdaptorParentData && data.keptAlive) {
        return false;
      }
    }
    final abstractViewport = RenderAbstractViewport.maybeOf(box);
    final viewport = abstractViewport is RenderBox
        ? abstractViewport as RenderBox
        : null;
    if (viewport == null || !viewport.attached || !viewport.hasSize) {
      return false;
    }
    final controls = box.localToGlobal(Offset.zero) & box.size;
    final viewportRect = viewport.localToGlobal(Offset.zero) & viewport.size;
    // The scaffold extends under the floating bottom chrome. Require the
    // entire transport to be reachable above even the *expanded* chrome, so
    // swapping mini-player modes cannot produce a visibility feedback loop.
    final visibleBottom = viewportRect.bottom - _mobileContentBottomPadding;
    return controls.isFinite &&
        viewportRect.isFinite &&
        controls.top >= viewportRect.top &&
        controls.bottom <= visibleBottom;
  }

  double get _mobileContentBottomPadding =>
      172 + MediaQueryData.fromView(View.of(context)).viewPadding.bottom;

  @override
  Widget build(BuildContext context) {
    final stats = widget.stats;
    final selectedSection = widget.selectedSection;
    final useRail = widget.useRail;
    final historyPending = widget.historyPending;
    final mobileBottomPadding = _mobileContentBottomPadding;
    _scheduleTransportVisibilityCheck();
    final viewport = RefreshIndicator.adaptive(
      onRefresh: () => _refreshStatsFromPull(ref),
      notificationPredicate: (notification) =>
          !historyPending && defaultScrollNotificationPredicate(notification),
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (_) {
          if (!useRail && selectedSection == HomeSection.playing) {
            _scheduleTransportVisibilityCheck();
          }
          return false;
        },
        child: NotificationListener<ScrollNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                !useRail &&
                selectedSection == HomeSection.playing) {
              _scheduleTransportVisibilityCheck();
            }
            return false;
          },
          child: CustomScrollView(
            key: PageStorageKey<HomeSection>(selectedSection),
            primary: useRail ? null : true,
            scrollCacheExtent:
                selectedSection == HomeSection.playing ||
                    selectedSection == HomeSection.overview
                ? const ScrollCacheExtent.pixels(0)
                : null,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  useRail ? 24 : _phonePageGutter,
                  12,
                  useRail ? 28 : _phonePageGutter,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 900),
                      child: _Header(
                        stats: stats,
                        selectedSection: selectedSection,
                      ),
                    ),
                  ),
                ),
              ),
              if (selectedSection == HomeSection.overview)
                _OverviewSliverSection(
                  stats: stats,
                  historyPending: historyPending,
                  horizontalPadding: EdgeInsets.only(
                    left: useRail ? 24 : _phonePageGutter,
                    right: useRail ? 28 : _phonePageGutter,
                  ),
                  bottomPadding: useRail ? 28 : mobileBottomPadding,
                )
              else if (selectedSection == HomeSection.playing)
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    useRail ? 24 : _phonePageGutter,
                    16,
                    useRail ? 28 : _phonePageGutter,
                    useRail ? 28 : mobileBottomPadding,
                  ),
                  sliver: _NowPlayingSection(
                    stats: stats,
                    asSliver: true,
                    historyPending: historyPending,
                    transportKey: useRail ? null : _heroTransportKey,
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    useRail ? 24 : _phonePageGutter,
                    16,
                    useRail ? 28 : _phonePageGutter,
                    useRail ? 28 : mobileBottomPadding,
                  ),
                  sliver: SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 900),
                        child: _SectionBody(
                          stats: stats,
                          selectedSection: selectedSection,
                          historyPending: historyPending,
                          settingsKey: _settingsKey,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (useRail || selectedSection != HomeSection.settings) return viewport;

    return _SettingsBackSwipe(
      onBack: () => _settingsKey.currentState?._select(null),
      child: viewport,
    );
  }
}

class _SectionBody extends ConsumerWidget {
  const _SectionBody({
    required this.stats,
    required this.selectedSection,
    required this.historyPending,
    required this.settingsKey,
  });

  final MusicStatsState stats;
  final HomeSection selectedSection;
  final bool historyPending;
  final GlobalKey<_SettingsSectionState> settingsKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (selectedSection) {
      HomeSection.playing => _NowPlayingSection(stats: stats),
      HomeSection.overview => _OverviewSection(stats: stats),
      HomeSection.rankings => _buildRankings(context, ref),
      HomeSection.library =>
        historyPending
            ? _LibrarySection(overview: stats.overview, loading: true)
            : ref
                  .watch(libraryTabOverviewProvider)
                  .when(
                    skipLoadingOnReload: true,
                    data: (data) => _LibrarySection(
                      overview: data.overview,
                      songsOverview: data.songsOverview,
                      supplementalTrackIds: data.supplementalTrackIds,
                    ),
                    loading: () => _LibrarySection(
                      overview: stats.overview,
                      loading: true,
                    ),
                    error: (_, _) => Center(
                      child: TextButton(
                        onPressed: () =>
                            ref.invalidate(libraryTabOverviewProvider),
                        child: Text(
                          _t(context, 'Retry', '再試行', zh: '重试', ko: '다시 시도'),
                        ),
                      ),
                    ),
                  ),
      // Lets the 20px icons of plain switch rows keep their text on the same
      // column as _SettingsRow instead of the default 24px leading slot.
      HomeSection.settings => ListTileTheme.merge(
        minLeadingWidth: 20,
        child: _SettingsSection(
          key: settingsKey,
          stats: stats,
          historyPending: historyPending,
        ),
      ),
    };
  }

  Widget _buildRankings(BuildContext context, WidgetRef ref) {
    final countedOverview = historyPending
        ? stats.overview
        : ref.watch(rankingScopeProvider) == RankingScope.recent
        ? ref.watch(libraryBrowsingOverviewProvider)
        : ref.watch(countedListeningOverviewProvider);
    final supplementalTracks = historyPending
        ? const <LibraryTrack>[]
        : ref.watch(countedOutsideTracksProvider);
    if (!countedOverview.hasTracks) return const _EmptyLibraryPanel();

    return _RankingPanel(
      overview: countedOverview,
      snapshotOverview: stats.overview,
      history: stats.snapshotHistory,
      snapshotRecordingEnabled: stats.snapshotRecordingEnabled,
      historyPending: historyPending,
      includesSupplemental: supplementalTracks.isNotEmpty,
    );
  }
}

class _AppBrandIcon extends StatelessWidget {
  const _AppBrandIcon({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.22),
      child: Image.asset(
        'assets/branding/songbrief_icon_ios.png',
        width: size,
        height: size,
        excludeFromSemantics: true,
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.stats, required this.selectedSection});

  final MusicStatsState stats;
  final HomeSection selectedSection;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overview = stats.overview;
    final isSettings = selectedSection == HomeSection.settings;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (MediaQuery.sizeOf(context).width < 720) ...[
                    const _AppBrandIcon(size: 38),
                    const SizedBox(width: 10),
                  ],
                  Flexible(
                    child: Text(
                      isSettings ? _t(context, 'Settings', '設定') : 'SongBrief',
                      style: theme.textTheme.headlineLarge,
                    ),
                  ),
                ],
              ),
              if (!isSettings &&
                  _labelsDemo(overview) &&
                  !screenshotModeEnabled) ...[
                const SizedBox(height: 6),
                Text(
                  _t(
                    context,
                    'Demo library',
                    'デモライブラリ',
                    zh: '演示资料库',
                    ko: '데모 라이브러리',
                  ),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        _MusicAccessStatusPill(
          isDemo: _labelsDemo(overview),
          status: _displayedAuthorizationStatus(stats),
          lastDataRefreshAt: stats.lastDataRefreshAt,
        ),
      ],
    );
  }
}

class _MusicAccessStatusPill extends StatefulWidget {
  const _MusicAccessStatusPill({
    required this.isDemo,
    required this.status,
    required this.lastDataRefreshAt,
  });

  final bool isDemo;
  final MusicLibraryAuthorizationStatus status;
  final DateTime? lastDataRefreshAt;

  @override
  State<_MusicAccessStatusPill> createState() => _MusicAccessStatusPillState();
}

class _MusicAccessStatusPillState extends State<_MusicAccessStatusPill> {
  final _tooltipKey = GlobalKey<TooltipState>();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = _musicAccessStatusTooltipLabel(
      context,
      widget.isDemo,
      widget.status,
      widget.lastDataRefreshAt,
    );
    final icon = widget.isDemo
        ? Icons.science_outlined
        : _musicAccessStatusIcon(widget.status);
    final color = _musicAccessStatusColor(theme, widget.isDemo, widget.status);

    return Tooltip(
      key: _tooltipKey,
      message: label,
      triggerMode: TooltipTriggerMode.manual,
      showDuration: const Duration(seconds: 2),
      child: Semantics(
        button: true,
        label: label,
        child: Material(
          key: const ValueKey('music-access-status-button'),
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () {
              _tooltipKey.currentState?.ensureTooltipVisible();
            },
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GlassSurface(
                padding: const EdgeInsets.all(10),
                radius: 18,
                tint: const Color(0x55FFFFFF),
                shadowOpacity: 0.02,
                child: Icon(icon, color: color, size: 22),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

IconData _musicAccessStatusIcon(MusicLibraryAuthorizationStatus status) {
  return switch (status) {
    MusicLibraryAuthorizationStatus.authorized => Icons.apple_rounded,
    MusicLibraryAuthorizationStatus.notDetermined => Icons.music_note_outlined,
    MusicLibraryAuthorizationStatus.denied ||
    MusicLibraryAuthorizationStatus.restricted => Icons.lock_outline_rounded,
    MusicLibraryAuthorizationStatus.unsupported => Icons.info_outline_rounded,
  };
}

Color _musicAccessStatusColor(
  ThemeData theme,
  bool isDemo,
  MusicLibraryAuthorizationStatus status,
) {
  if (isDemo) {
    return theme.colorScheme.onSurfaceVariant;
  }
  return switch (status) {
    MusicLibraryAuthorizationStatus.authorized => theme.colorScheme.primary,
    MusicLibraryAuthorizationStatus.notDetermined =>
      theme.colorScheme.onSurfaceVariant,
    MusicLibraryAuthorizationStatus.denied ||
    MusicLibraryAuthorizationStatus.restricted => theme.colorScheme.error,
    MusicLibraryAuthorizationStatus.unsupported =>
      theme.colorScheme.onSurfaceVariant,
  };
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      radius: 16,
      tint: const Color(0x55FFFFFF),
      shadowOpacity: 0.02,
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _AuthorizationPanel extends ConsumerWidget {
  const _AuthorizationPanel({required this.status});

  final MusicLibraryAuthorizationStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final message = switch (status) {
      MusicLibraryAuthorizationStatus.notDetermined => _t(
        context,
        'SongBrief uses Music access to read play counts and skip counts.',
        'SongBriefは再生回数とスキップ回数を読み取るためにミュージックアクセスを使用します。',
      ),
      MusicLibraryAuthorizationStatus.denied => _t(
        context,
        'Music access is off. Allow access in iOS Settings to scan your library.',
        'ミュージックアクセスはオフです。ライブラリを読み込むにはiOS設定でアクセスを許可してください。',
        zh: '音乐访问已关闭。请在 iOS 设置中允许访问以扫描音乐资料库。',
        ko: '음악 접근이 꺼져 있습니다. 보관함을 스캔하려면 iOS 설정에서 접근을 허용하세요.',
      ),
      MusicLibraryAuthorizationStatus.restricted => _t(
        context,
        'Music access is restricted on this device.',
        'この端末ではミュージックアクセスが制限されています。',
        zh: '此设备上的音乐访问受到限制。',
        ko: '이 기기에서는 음악 접근이 제한되어 있습니다.',
      ),
      _ => _t(
        context,
        'Music access is unavailable on this device.',
        'この端末ではミュージックアクセスを利用できません。',
        zh: '此设备无法使用音乐访问。',
        ko: '이 기기에서는 음악 접근을 사용할 수 없습니다.',
      ),
    };

    return GlassSurface(
      tint: const Color(0x5CFFFFFF),
      radius: 18,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final action = switch (status) {
            MusicLibraryAuthorizationStatus.notDetermined => FilledButton.icon(
              onPressed: () {
                ref.read(musicStatsControllerProvider.notifier).requestAccess();
              },
              icon: const Icon(Icons.arrow_forward),
              label: Text(_t(context, 'Continue', '続ける', zh: '继续', ko: '계속')),
            ),
            MusicLibraryAuthorizationStatus.denied => FilledButton.icon(
              onPressed: () => _openMusicSettings(context, ref),
              icon: const Icon(Icons.settings_outlined),
              label: Text(
                _t(context, 'Open Settings', '設定を開く', zh: '打开设置', ko: '설정 열기'),
              ),
            ),
            _ => null,
          };

          final content = Row(
            children: [
              Icon(Icons.library_music, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(child: Text(message, style: theme.textTheme.bodyMedium)),
            ],
          );

          if (constraints.maxWidth < 520) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                content,
                if (action != null) ...[
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerRight, child: action),
                ],
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: content),
              if (action != null) ...[const SizedBox(width: 12), action],
            ],
          );
        },
      ),
    );
  }
}

Future<void> _openMusicSettings(BuildContext context, WidgetRef ref) async {
  final opened = await ref
      .read(musicStatsControllerProvider.notifier)
      .openMusicSettings();
  if (opened || !context.mounted) {
    return;
  }
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        _t(
          context,
          'Could not open iOS Settings.',
          'iOS設定を開けませんでした。',
          zh: '无法打开 iOS 设置。',
          ko: 'iOS 설정을 열 수 없습니다.',
        ),
      ),
    ),
  );
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return GlassSurface(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      radius: 18,
      tint: const Color(0x50FFFFFF),
      shadowOpacity: 0.025,
      child: Row(
        children: [
          Icon(Icons.phone_iphone, color: theme.colorScheme.tertiary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              _t(
                context,
                'Demo data shown until iOS Music access is available.',
                'iOSミュージックへのアクセスが利用可能になるまでデモデータを表示しています。',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
