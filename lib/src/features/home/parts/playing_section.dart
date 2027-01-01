part of '../home_screen.dart';

// This is viewport-only presentation state, not playback state. The bottom
// bar can omit repeated controls while the full transport is in view.
final _heroTransportVisibilityProvider = Provider<ValueNotifier<bool>>((ref) {
  final visibility = ValueNotifier<bool>(false);
  ref.onDispose(visibility.dispose);
  return visibility;
});

class _NowPlayingSection extends ConsumerWidget {
  const _NowPlayingSection({
    required this.stats,
    this.asSliver = false,
    this.historyPending = false,
    this.transportKey,
  });

  final MusicStatsState stats;
  final bool asSliver;
  final bool historyPending;
  final GlobalKey? transportKey;

  Widget _panels(List<Widget> children) {
    if (!asSliver) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    }
    final occurrences = <Type, int>{};
    final keys = [
      for (final child in children)
        ValueKey((
          child.runtimeType,
          occurrences.update(
            child.runtimeType,
            (n) => n + 1,
            ifAbsent: () => 0,
          ),
        )),
    ];
    return SliverList.builder(
      itemCount: children.length,
      findChildIndexCallback: (key) {
        final index = keys.indexWhere((candidate) => candidate == key);
        return index < 0 ? null : index;
      },
      itemBuilder: (context, index) => _RetainedPlayingPanel(
        key: keys[index],
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: SizedBox(width: double.infinity, child: children[index]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = stats.overview;
    final playback = ref.watch(playbackControllerProvider);
    final activeTrack = _playbackTrack(overview, playback);
    final outsideLibraryPlays = overview.isDemo
        ? const <LibraryTrack>[]
        : ref.watch(visibleOutsideLibraryPlaysProvider);
    final displayedTrack =
        activeTrack ?? overview.latestTrack ?? outsideLibraryPlays.firstOrNull;
    final track = _withPlaybackCountFromHistory(
      overview,
      displayedTrack,
      outsideLibraryPlays,
    );

    if (track == null) {
      return _panels([
        if (!stats.authorizationStatus.canReadLibrary && !overview.isDemo)
          _AuthorizationPanel(status: stats.authorizationStatus),
        if (!stats.authorizationStatus.canReadLibrary && !overview.isDemo)
          const SizedBox(height: 14),
        const _EmptyLibraryPanel(),
      ]);
    }

    final artwork = ref.watch(trackArtworkProvider(track.id));
    final outsideLibrary = _isOutsideLibrary(overview, track);
    final playRankIndex = overview.topTracks.indexWhere(
      (entry) => entry.representativeTrackId == track.id,
    );
    final playRank = playRankIndex < 0 ? null : playRankIndex + 1;

    return _panels([
      if (!stats.authorizationStatus.canReadLibrary && !overview.isDemo) ...[
        _AuthorizationPanel(status: stats.authorizationStatus),
        const SizedBox(height: 14),
      ],
      if (outsideLibrary) ...[
        _OutsideLibraryNotice(
          playCount: track.playCount,
          includedInTotals: ref.watch(supplementalHistoryIncludedProvider),
        ),
        const SizedBox(height: 8),
      ],
      _HeroTrackPanel(
        track: track,
        artwork: artwork,
        playRank: playRank,
        transportKey: transportKey,
      ),
      if (!overview.isDemo) ...[
        const SizedBox(height: 14),
        _SongReplayPreview(
          track: track,
          historyPending: historyPending,
          inNowPlaying: true,
        ),
      ],
      if (overview.isDemo &&
          stats.snapshotRecordingEnabled &&
          overview.trackById(track.id) != null) ...[
        const SizedBox(height: 14),
        _DemoNowPlayingTrend(trackId: track.id, history: stats.snapshotHistory),
      ],
      const SizedBox(height: 14),
      _NowPlayingLyricsPanel(track: track),
      _PlayingRecentHistory(
        outsideLibraryIds: {for (final play in outsideLibraryPlays) play.id},
        historyPending: historyPending,
      ),
    ]);
  }
}

// The recent-history projection can merge a large native library. Subscribe
// only when the sliver reaches this panel, rather than while building the hero.
class _PlayingRecentHistory extends ConsumerWidget {
  const _PlayingRecentHistory({
    required this.outsideLibraryIds,
    required this.historyPending,
  });
  final Set<String> outsideLibraryIds;
  final bool historyPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tracks = historyPending
        ? const <LibraryTrack>[]
        : ref.watch(recentListeningTracksProvider);
    if (!historyPending && tracks.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: _RecentTracksPanel(
        tracks: tracks,
        outsideLibraryIds: outsideLibraryIds,
        loading: historyPending,
      ),
    );
  }
}

// Keep a visited panel alive when it scrolls out of view. Stable keys in
// _panels also retain its state when optional notices change position.
class _RetainedPlayingPanel extends StatefulWidget {
  const _RetainedPlayingPanel({required this.child, super.key});
  final Widget child;
  @override
  State<_RetainedPlayingPanel> createState() => _RetainedPlayingPanelState();
}

class _RetainedPlayingPanelState extends State<_RetainedPlayingPanel>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

/// Marks a song the player reports but the Music library query does not
/// include (for example, streamed from an Apple Music playlist without being
/// added). Supplemental counts represent confirmed minimum plays.
class _OutsideLibraryNotice extends StatelessWidget {
  const _OutsideLibraryNotice({
    required this.playCount,
    this.includedInTotals = true,
  });

  final int playCount;
  final bool includedInTotals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      child: Tooltip(
        key: const ValueKey('outside-library-notice'),
        triggerMode: TooltipTriggerMode.tap,
        showDuration: const Duration(seconds: 4),
        message: !includedInTotals
            ? _t(
                context,
                'Plays outside your library aren’t shown in totals or history.',
                'ライブラリ外の再生は、集計と履歴に表示されません。',
                zh: '资料库外的播放不显示在统计和历史记录中。',
                ko: '보관함 외 재생은 합계와 기록에 표시되지 않아요.',
              )
            : _minimumPlayCountLabel(context, playCount),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withValues(
              alpha: 0.6,
            ),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  size: 15,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 5),
                Text(
                  _t(
                    context,
                    'Outside library',
                    'ライブラリ外',
                    zh: '资料库外',
                    ko: '보관함 외',
                  ),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Prefers in-memory lyrics (demo data) and otherwise loads them on demand.
AsyncValue<String?> _watchTrackLyrics(WidgetRef ref, LibraryTrack track) {
  final inMemoryLyrics = track.lyrics;
  if (inMemoryLyrics != null) {
    return AsyncValue<String?>.data(inMemoryLyrics);
  }
  return ref.watch(trackLyricsProvider(track.id));
}

class _NowPlayingLyricsPanel extends ConsumerWidget {
  const _NowPlayingLyricsPanel({required this.track});

  final LibraryTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyricsAsync = _watchTrackLyrics(ref, track);
    final lyrics = lyricsAsync.asData?.value?.trim();
    final isLoadingLyrics = lyricsAsync.isLoading;

    return GlassSurface.section(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _TrackContextTitle(
            icon: Icons.lyrics_outlined,
            title: _t(context, 'Lyrics', '歌詞'),
          ),
          const SizedBox(height: 12),
          if (isLoadingLyrics && !lyricsAsync.hasValue)
            const _LyricsSkeleton()
          else if (lyrics == null || lyrics.isEmpty)
            _TrackContextEmptyText(
              text: _t(
                context,
                'No local lyrics were found for this song.',
                'この曲のローカル歌詞は見つかりませんでした。',
                zh: '未找到此歌曲的本地歌词。',
                ko: '이 곡의 로컬 가사를 찾을 수 없습니다.',
              ),
            )
          else
            _CollapsibleLyricsText(lyrics: lyrics),
        ],
      ),
    );
  }
}

class _LyricsSkeleton extends StatelessWidget {
  const _LyricsSkeleton();

  @override
  Widget build(BuildContext context) {
    return _LoadingSkeleton(
      label: _t(
        context,
        'Loading lyrics',
        '歌詞を読み込んでいます',
        zh: '正在读取歌词',
        ko: '가사를 읽고 있습니다',
      ),
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FractionallySizedBox(
            widthFactor: 0.72,
            alignment: AlignmentDirectional.centerStart,
            child: _SkeletonBlock(height: 10),
          ),
          SizedBox(height: 11),
          FractionallySizedBox(
            widthFactor: 0.86,
            alignment: AlignmentDirectional.centerStart,
            child: _SkeletonBlock(height: 10),
          ),
          SizedBox(height: 11),
          FractionallySizedBox(
            widthFactor: 0.51,
            alignment: AlignmentDirectional.centerStart,
            child: _SkeletonBlock(height: 10),
          ),
        ],
      ),
    );
  }
}

class _HeroTrackPanel extends ConsumerWidget {
  const _HeroTrackPanel({
    required this.track,
    required this.artwork,
    required this.playRank,
    this.transportKey,
  });

  final LibraryTrack track;
  final AsyncValue<Uint8List?> artwork;
  final int? playRank;
  final GlobalKey? transportKey;

  Widget _artworkContent() {
    if (artwork.isLoading && !artwork.hasValue && track.artworkAsset == null) {
      return LayoutBuilder(
        builder: (context, constraints) => _LoadingSkeleton(
          label: _t(
            context,
            'Loading artwork',
            'ジャケットを読み込んでいます',
            zh: '正在读取封面',
            ko: '앨범 표지를 읽고 있습니다',
          ),
          child: _SkeletonBlock(height: constraints.maxHeight, radius: 12),
        ),
      );
    }
    return _TrackArtworkImage(
      key: ValueKey(track.id),
      track: track,
      artwork: artwork,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playback = ref.watch(playbackControllerProvider);
    final busy = playback.isBusy;
    final isPlaying = playback.isTrackPlaying(track.id, track: track);
    final controller = ref.read(playbackControllerProvider.notifier);
    final color = theme.colorScheme;
    final albumArtist = track.albumArtist ?? track.artist;
    final overlay =
        MediaQuery.sizeOf(context).width < 720 &&
        ref.watch(phonePlayingLayoutProvider) == PhonePlayingLayout.overlay;

    List<Widget> metadata({required bool largeTitle}) {
      final foreground = overlay ? Colors.white : null;
      final secondary = overlay ? Colors.white : color.onSurfaceVariant;
      final titleStyle = overlay
          ? theme.textTheme.headlineLarge
          : largeTitle
          ? theme.textTheme.headlineMedium
          : theme.textTheme.titleLarge;
      return [
        Text(
          track.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: titleStyle?.copyWith(
            color: foreground,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          track.artist,
          maxLines: overlay ? 2 : null,
          overflow: overlay ? TextOverflow.ellipsis : null,
          style: theme.textTheme.titleSmall?.copyWith(color: foreground),
        ),
        Text(
          albumArtist == track.artist
              ? track.albumTitle
              : '$albumArtist - ${track.albumTitle}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(color: secondary),
        ),
        if (playRank != null) ...[
          const SizedBox(height: 4),
          Text(
            _playRankBadgeLabel(context, playRank!),
            style: theme.textTheme.labelMedium?.copyWith(color: foreground),
          ),
        ],
      ];
    }

    final controls = KeyedSubtree(
      key: transportKey,
      child: Wrap(
        key: const ValueKey('hero-transport-controls'),
        spacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton(
            tooltip: _t(context, 'Previous', '前へ'),
            onPressed: busy ? null : controller.skipToPrevious,
            icon: const Icon(Icons.skip_previous_rounded),
          ),
          IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: color.primary,
              foregroundColor: color.onPrimary,
              minimumSize: const Size.square(48),
            ),
            tooltip: isPlaying
                ? _t(context, 'Pause', '一時停止')
                : _t(context, 'Play this track', 'この曲を再生'),
            onPressed: busy ? null : () => controller.toggleTrack(track.id),
            icon: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
          ),
          IconButton(
            tooltip: _t(context, 'Next', '次へ'),
            onPressed: busy ? null : controller.skipToNext,
            icon: const Icon(Icons.skip_next_rounded),
          ),
          IconButton(
            tooltip: _playFromBeginningLabel(context),
            onPressed: busy ? null : () => controller.restartTrack(track.id),
            icon: const Icon(Icons.replay_rounded),
          ),
        ],
      ),
    );
    final links = Wrap(
      spacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        _OpenInAppleMusicButton(track: track, compact: true),
        _SearchWebButton(
          query: _trackWebSearchQuery(track),
          subject: track.title,
          compact: true,
        ),
      ],
    );
    final artworkImage = _artworkContent();
    final statStrip = _HeroStatStrip(track: track);
    return Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (overlay) {
            final controlsOverArtwork = constraints.maxWidth >= 250;
            return Column(
              key: const ValueKey('phone-playing-overlay'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.min(constraints.maxWidth / 1.05, 440.0),
                    ),
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Positioned.fill(child: artworkImage),
                        Padding(
                          padding: EdgeInsets.only(
                            top: (constraints.maxWidth * 0.25).clamp(
                              controlsOverArtwork ? 72.0 : 0.0,
                              100.0,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(
                                height: 44,
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.transparent,
                                        Color(0xB8000000),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              DecoratedBox(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xB8000000),
                                      Color(0xE6000000),
                                    ],
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    18,
                                    0,
                                    18,
                                    16,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: metadata(largeTitle: true),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (controlsOverArtwork)
                          PositionedDirectional(
                            top: 12,
                            end: 12,
                            child: Material(
                              color: const Color(0xB8000000),
                              borderRadius: BorderRadius.circular(28),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                child: IconButtonTheme(
                                  data: IconButtonThemeData(
                                    style: IconButton.styleFrom(
                                      foregroundColor: Colors.white,
                                      disabledForegroundColor: Colors.white54,
                                    ),
                                  ),
                                  child: controls,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                if (!controlsOverArtwork) controls,
                const SizedBox(height: 12),
                statStrip,
                links,
              ],
            );
          }

          final wide = constraints.maxWidth >= 560;
          final artworkSize = wide
              ? (constraints.maxWidth * 0.40).clamp(206.0, 314.0).toDouble()
              : (constraints.maxWidth * 0.34).clamp(80.0, 128.0).toDouble();
          final gap = wide ? 22.0 : 12.0;
          final controlsBesideArt =
              constraints.maxWidth - artworkSize - gap >= 198;
          return Column(
            key: const ValueKey('playing-side-by-side'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: artworkSize,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: artworkImage,
                    ),
                  ),
                  SizedBox(width: gap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ...metadata(largeTitle: wide),
                        if (controlsBesideArt) ...[
                          const SizedBox(height: 8),
                          controls,
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (!controlsBesideArt) ...[const SizedBox(height: 8), controls],
              const SizedBox(height: 12),
              statStrip,
              links,
            ],
          );
        },
      ),
    );
  }
}

String _playRankBadgeLabel(BuildContext context, int rank) {
  final formattedRank = _numberFormat(context).format(rank);
  return _t(
    context,
    '#$formattedRank by plays',
    '再生 $formattedRank位',
    zh: '播放第$formattedRank名',
    ko: '재생 $formattedRank위',
    template: "#{0} by plays",
    values: () => [formattedRank],
  );
}

class _HeroStatStrip extends ConsumerWidget {
  const _HeroStatStrip({required this.track});

  final LibraryTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stats = [
      _HeroStat(
        icon: Icons.play_arrow_rounded,
        label: _t(context, 'Plays', '再生回数'),
        value: _playCountLabel(context, track.playCount),
        color: theme.colorScheme.onSurface,
        onTap: () => _focusTrackInRanking(context, ref, track),
      ),
      _HeroStat(
        icon: Icons.fast_forward_rounded,
        label: _t(context, 'Skips', 'スキップ'),
        value: _skipCountLabel(context, track.skipCount),
        color: theme.colorScheme.onSurface,
        onTap: () => _focusTrackInRanking(context, ref, track),
      ),
      _HeroStat(
        icon: Icons.schedule_rounded,
        label: _t(context, 'Last played', '最終再生'),
        value: _replayDateLabel(context, ref, track, compact: true),
        color: theme.colorScheme.onSurface,
      ),
    ];
    return Container(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: LayoutBuilder(
        builder: (context, bounds) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final locale = Localizations.localeOf(context);
          final longLabels = const {
            'de',
            'fr',
            'es',
            'pt',
          }.contains(locale.languageCode);
          if (bounds.maxWidth < 260 * scale) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var index = 0; index < stats.length; index++) ...[
                  if (index > 0) const Divider(height: 16),
                  stats[index],
                ],
              ],
            );
          }
          final threeColumns =
              bounds.maxWidth >= (longLabels ? 460 : 350) * scale;
          if (threeColumns) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: stats[0]),
                const _VerticalDividerLine(),
                Expanded(child: stats[1]),
                const _VerticalDividerLine(),
                Expanded(child: stats[2]),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: stats[0]),
                  const _VerticalDividerLine(),
                  Expanded(child: stats[1]),
                ],
              ),
              const Divider(height: 16),
              stats[2],
            ],
          );
        },
      ),
    );
  }
}

class _VerticalDividerLine extends StatelessWidget {
  const _VerticalDividerLine();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 54,
      margin: const EdgeInsets.symmetric(horizontal: 10),
      color: Theme.of(context).colorScheme.outlineVariant
          .withValues(alpha: 0.52),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          value,
          style: theme.textTheme.titleLarge?.copyWith(
            color: color,
            fontWeight: FontWeight.w900,
          ),
        ),
      ],
    );

    // Pad every stat the same way so tappable and static cells line up.
    final padded = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 3),
      child: content,
    );
    if (onTap == null) {
      return padded;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: padded,
    );
  }
}

class _RecentTracksPanel extends StatefulWidget {
  const _RecentTracksPanel({
    required this.tracks,
    required this.outsideLibraryIds,
    required this.loading,
  });

  final List<LibraryTrack> tracks;
  final Set<String> outsideLibraryIds;
  final bool loading;

  @override
  State<_RecentTracksPanel> createState() => _RecentTracksPanelState();
}

class _RecentTracksPanelState extends State<_RecentTracksPanel> {
  static const _initialVisibleCount = 4;
  static const _loadMoreCount = 4;

  int _visibleCount = _initialVisibleCount;

  @override
  void didUpdateWidget(covariant _RecentTracksPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tracks != widget.tracks &&
        _visibleCount > widget.tracks.length) {
      _visibleCount = _clampInt(
        _visibleCount,
        _initialVisibleCount,
        widget.tracks.length,
      );
    }
  }

  void _loadMore() {
    setState(() {
      _visibleCount = _clampInt(
        _visibleCount + _loadMoreCount,
        _initialVisibleCount,
        widget.tracks.length,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = _t(context, 'Recently played songs', '最近再生した曲');
    final visibleTracks = widget.tracks
        .take(_visibleCount)
        .toList(growable: false);
    final titleRow = Row(
      children: [
        Icon(Icons.history_rounded, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
    final showAllLabel = _t(context, 'See all', 'すべて見る');
    final showAll = TextButton(
      onPressed: () {
        final tracks = widget.tracks;
        final outsideIds = widget.outsideLibraryIds;
        _showSongListSheet(
          context,
          title: title,
          itemCount: tracks.length,
          itemBuilder: (context, index) => _RecentTrackRow(
            track: tracks[index],
            outsideLibrary: outsideIds.contains(tracks[index].id),
          ),
        );
      },
      child: Text(showAllLabel),
    );
    return GlassSurface.section(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.tracks.length > _initialVisibleCount)
            LayoutBuilder(
              builder: (context, constraints) {
                final label = TextPainter(
                  text: TextSpan(
                    text: showAllLabel,
                    style:
                        theme.textButtonTheme.style?.textStyle?.resolve({}) ??
                        theme.textTheme.labelLarge,
                  ),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                  maxLines: 1,
                )..layout();
                final stack = label.width + 32 > constraints.maxWidth / 2;
                label.dispose();
                if (stack) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      titleRow,
                      Align(alignment: Alignment.centerRight, child: showAll),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: titleRow),
                    showAll,
                  ],
                );
              },
            )
          else
            titleRow,
          const SizedBox(height: 10),
          if (widget.loading)
            _LoadingSkeleton(
              label: _listeningHistoryLoadingLabel(context),
              child: const _SkeletonRows(count: _initialVisibleCount),
            )
          else
            ...visibleTracks.map(
              (track) => _RecentTrackRow(
                track: track,
                outsideLibrary: widget.outsideLibraryIds.contains(track.id),
              ),
            ),
          if (visibleTracks.length < widget.tracks.length) ...[
            const SizedBox(height: 8),
            _LoadMoreButton(
              shownCount: visibleTracks.length,
              totalCount: widget.tracks.length,
              nextCount: _loadMoreCount,
              onPressed: _loadMore,
            ),
          ],
        ],
      ),
    );
  }
}

class _RecentTrackRow extends ConsumerWidget {
  const _RecentTrackRow({required this.track, this.outsideLibrary = false});

  final LibraryTrack track;

  /// A history-only song has confirmed minimums and no library playback ID.
  final bool outsideLibrary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final artwork = ref.watch(trackArtworkProvider(track.id));
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () =>
          _showTrackDetailSheet(context, track, isSupplemental: outsideLibrary),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 9),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: SizedBox.square(
                dimension: 50,
                child: _TrackArtworkImage(track: track, artwork: artwork),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    track.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    outsideLibrary
                        ? '${track.artist} · ${_minimumPlayCountLabel(context, track.playCount)}'
                        : track.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            // A capped width keeps the time and menu pinned to the row's end
            // instead of drifting with the length of each time label.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: Text(
                outsideLibrary && track.lastPlayedAt == null
                    ? _t(
                        context,
                        'Time unavailable',
                        '時刻不明',
                        zh: '时间未知',
                        ko: '시간 알 수 없음',
                      )
                    : _shortPlayedAtLabel(
                        context,
                        track.lastPlayedAt,
                        isObservation: track.lastPlayedAtIsObservation,
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (outsideLibrary)
              SizedBox(
                width: 48,
                child: Icon(
                  Icons.chevron_right_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              IconButton(
                onPressed: () {
                  showModalBottomSheet<void>(
                    context: context,
                    showDragHandle: true,
                    builder: (context) => _TrackActionSheet(track: track),
                  );
                },
                tooltip: _t(context, 'More', 'その他'),
                icon: const Icon(Icons.more_vert_rounded),
              ),
          ],
        ),
      ),
    );
  }
}

class _TrackActionSheet extends ConsumerWidget {
  const _TrackActionSheet({required this.track});

  final LibraryTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final playback = ref.watch(playbackControllerProvider);
    final isPlaying = playback.isTrackPlaying(track.id, track: track);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _phoneGutter(context, 20),
        8,
        _phoneGutter(context, 20),
        28,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(track.title, style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            track.artist,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: playback.isBusy
                ? null
                : () {
                    Navigator.of(context).pop();
                    ref
                        .read(playbackControllerProvider.notifier)
                        .toggleTrack(track.id);
                  },
            icon: Icon(
              isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            ),
            label: Text(
              isPlaying
                  ? _t(context, 'Pause', '一時停止')
                  : _t(context, 'Play', '再生'),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: playback.isBusy
                ? null
                : () {
                    Navigator.of(context).pop();
                    ref
                        .read(playbackControllerProvider.notifier)
                        .restartTrack(track.id);
                  },
            icon: const Icon(Icons.replay_rounded),
            label: Text(_playFromBeginningLabel(context)),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              _showTrackDetailSheet(context, track);
            },
            icon: const Icon(Icons.info_outline_rounded),
            label: Text(_t(context, 'Show details', '詳細を見る')),
          ),
        ],
      ),
    );
  }
}

String _seeAllSongsLabel(BuildContext context, int count) {
  final formatted = _numberFormat(context).format(count);
  return _t(
    context,
    'See all $formatted songs',
    '全$formatted曲を見る',
    zh: '查看全部 $formatted 首歌曲',
    ko: '전체 $formatted곡 보기',
    template: "See all {0} songs",
    values: () => [formatted],
  );
}

void _showSongListSheet(
  BuildContext context, {
  required String title,
  required int itemCount,
  required IndexedWidgetBuilder itemBuilder,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.86,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            _phoneGutter(context, 20),
            0,
            _phoneGutter(context, 20),
            24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: itemCount,
                  itemBuilder: itemBuilder,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

void _showRecordedSongDetails(BuildContext context, TrackCounterDelta delta) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          _phoneGutter(context, 20),
          4,
          _phoneGutter(context, 20),
          24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(delta.title, style: Theme.of(context).textTheme.titleLarge),
            Text(delta.artist),
            if (delta.albumTitle.isNotEmpty) Text(delta.albumTitle),
            const SizedBox(height: 12),
            Text(
              _t(
                context,
                'Recorded plays',
                '記録された再生回数',
                zh: '记录的播放次数',
                ko: '기록된 재생 횟수',
              ),
            ),
            Text(_playCountLabel(context, delta.playDelta)),
            _SearchWebButton(
              query: '${delta.title} ${delta.artist}',
              subject: delta.title,
            ),
          ],
        ),
      ),
    ),
  );
}

void _showTrackDetailSheet(
  BuildContext context,
  LibraryTrack track, {
  bool isSupplemental = false,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) =>
        _TrackDetailSheet(track: track, isSupplemental: isSupplemental),
  );
}

class _TrackDetailSheet extends ConsumerStatefulWidget {
  const _TrackDetailSheet({required this.track, required this.isSupplemental});

  final LibraryTrack track;
  final bool isSupplemental;

  @override
  ConsumerState<_TrackDetailSheet> createState() => _TrackDetailSheetState();
}

class _TrackDetailSheetState extends ConsumerState<_TrackDetailSheet> {
  late LibraryTrack _displayedTrack;
  late bool _followsPlayback;

  @override
  void initState() {
    super.initState();
    _displayedTrack = widget.track;
    _followsPlayback =
        !widget.isSupplemental &&
        ref
            .read(playbackControllerProvider)
            .isTrackActive(widget.track.id, track: widget.track);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<PlaybackState>(playbackControllerProvider, (previous, next) {
      if (widget.isSupplemental) return;
      if (!_followsPlayback) {
        if (next.isTrackActive(_displayedTrack.id, track: _displayedTrack)) {
          _followsPlayback = true;
        } else {
          return;
        }
      }
      final overview = ref.read(musicStatsControllerProvider).value?.overview;
      final track = overview == null
          ? next.nowPlaying
          : _playbackTrack(overview, next);
      if (track == null) {
        return;
      }
      setState(() {
        _displayedTrack = track;
      });
    });

    final currentOverview = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );
    final overview = widget.isSupplemental ? null : currentOverview;
    final displayedTrack =
        (_followsPlayback && overview != null
            ? _playbackTrack(overview, ref.read(playbackControllerProvider))
            : null) ??
        overview?.trackById(_displayedTrack.id) ??
        _displayedTrack;
    final track = widget.isSupplemental
        ? _currentSelectedReplayTrack(ref, displayedTrack, currentOverview)
        : _withPlaybackCountFromHistory(
            overview,
            displayedTrack,
            overview?.isDemo == true ||
                    overview?.trackById(displayedTrack.id) != null
                ? const []
                : ref.watch(visibleOutsideLibraryPlaysProvider),
          )!;
    final theme = Theme.of(context);
    final artwork = ref.watch(trackArtworkProvider(track.id));
    final height = MediaQuery.sizeOf(context).height;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.86),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            _phoneGutter(context, 20),
            4,
            _phoneGutter(context, 20),
            28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final artworkSize = math.min(
                    112.0,
                    constraints.maxWidth * 0.32,
                  );
                  final controlsBeside =
                      constraints.maxWidth - artworkSize - 14 >= 202 &&
                      MediaQuery.textScalerOf(context).scale(16) <= 21;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.square(
                              key: const ValueKey('track-detail-artwork'),
                              dimension: artworkSize,
                              child: _TrackArtworkImage(
                                track: track,
                                artwork: artwork,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  track.title,
                                  style: theme.textTheme.titleLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  track.artist,
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                if (!widget.isSupplemental &&
                                    controlsBeside) ...[
                                  const SizedBox(height: 4),
                                  _PlaybackControls(
                                    track: track,
                                    compact: true,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (!widget.isSupplemental && !controlsBeside) ...[
                        const SizedBox(height: 8),
                        _PlaybackControls(track: track, compact: true),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 16),
              _TrackDetailsPanel(
                track: track,
                isSupplemental: widget.isSupplemental,
              ),
              if (overview?.isDemo != true) ...[
                const SizedBox(height: 18),
                _SongReplayPreview(track: track),
              ],
              const Divider(height: 24),
              Wrap(
                spacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _OpenInAppleMusicButton(track: track, compact: true),
                  _SearchWebButton(
                    query: _trackWebSearchQuery(track),
                    subject: track.title,
                    compact: true,
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _TrackLibraryContextPanel(track: track),
            ],
          ),
        ),
      ),
    );
  }
}

void _showTrackGroupSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required IconData icon,
  required List<LibraryTrack> tracks,
  RankingScope? rankingScope,
  String? rankingTitle,
  String? webSearchQuery,
  String? webSearchSubject,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _TrackGroupSheet(
      title: title,
      subtitle: subtitle,
      icon: icon,
      tracks: tracks,
      rankingScope: rankingScope,
      rankingTitle: rankingTitle,
      webSearchQuery: webSearchQuery,
      webSearchSubject: webSearchSubject,
    ),
  );
}

void _showLibraryGroupListSheet(
  BuildContext context, {
  required String title,
  required String subtitle,
  required IconData icon,
  required List<_LibraryGroupEntry> groups,
}) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _LibraryGroupListSheet(
      title: title,
      subtitle: subtitle,
      icon: icon,
      groups: groups,
    ),
  );
}

class _LibraryGroupListSheet extends StatelessWidget {
  const _LibraryGroupListSheet({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.groups,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<_LibraryGroupEntry> groups;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height;
    final totalPlayCount = groups.fold<int>(
      0,
      (total, group) => total + group.playCount,
    );
    final totalTracks = groups.fold<int>(
      0,
      (total, group) => total + group.trackCount,
    );

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.86),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            _phoneGutter(context, 20),
            4,
            _phoneGutter(context, 20),
            28,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '$subtitle ・ ${_countLabel(context, groups.length, singular: 'group', plural: 'groups', jaUnit: '件', zhUnit: '组', koUnit: '개 그룹')} ・ ${_trackCountLabel(context, totalTracks)} ・ ${_playCountLabel(context, totalPlayCount)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (groups.isEmpty)
                Text(
                  _t(context, 'No entries yet.', '項目はまだありません。'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: groups.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 8),
                    itemBuilder: (context, index) =>
                        _LibraryGroupRow(group: groups[index]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackGroupSheet extends ConsumerWidget {
  const _TrackGroupSheet({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tracks,
    this.rankingScope,
    this.rankingTitle,
    this.webSearchQuery,
    this.webSearchSubject,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<LibraryTrack> tracks;
  final RankingScope? rankingScope;
  final String? rankingTitle;
  final String? webSearchQuery;
  final String? webSearchSubject;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final native = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );
    final supplemental = native == null || native.isDemo
        ? const <LibraryTrack>[]
        : tracks
              .where((track) => _isOutsideLibrary(native, track))
              .toList(growable: false);
    final totalPlayCount = tracks.fold<int>(
      0,
      (total, track) => total + track.playCount,
    );
    final totalSkipCount = tracks.fold<int>(
      0,
      (total, track) => total + track.skipCount,
    );
    final totalListeningSeconds = tracks.fold<int>(
      0,
      (total, track) => total + track.listeningSeconds,
    );
    final latestTrack = _latestPlayedTrack(tracks);
    final topTrack = tracks.isEmpty ? null : tracks.first;
    final height = MediaQuery.sizeOf(context).height;
    final effectiveWebSearchQuery =
        webSearchQuery ?? _webSearchQueryForTrackGroupSheet();
    final effectiveWebSearchSubject = webSearchSubject ?? title;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height * 0.86),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            _phoneGutter(context, 20),
            4,
            _phoneGutter(context, 20),
            28,
          ),
          children: [
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$subtitle ・ ${_trackCountLabel(context, tracks.length)} ・ ${_playCountLabel(context, totalPlayCount)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (rankingScope != null && rankingTitle != null) ...[
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () {
                  _focusRankingEntry(
                    context,
                    ref,
                    scope: rankingScope!,
                    title: rankingTitle!,
                    closeAllRoutes: true,
                  );
                },
                icon: const Icon(Icons.leaderboard_rounded),
                label: Text(
                  _t(context, 'Show position in ranking', 'ランキング内の位置を見る'),
                ),
              ),
            ],
            if (effectiveWebSearchQuery.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              _SearchWebButton(
                query: effectiveWebSearchQuery,
                subject: effectiveWebSearchSubject,
              ),
            ],
            const SizedBox(height: 14),
            _TrackGroupSummary(
              trackCount: tracks.length,
              totalPlayCount: totalPlayCount,
              totalSkipCount: totalSkipCount,
              totalListeningSeconds: totalListeningSeconds,
              topTrack: topTrack,
              latestTrack: latestTrack,
              includesSupplemental: supplemental.isNotEmpty,
            ),
            const SizedBox(height: 14),
            for (final indexed in tracks.indexed) ...[
              if (indexed.$1 > 0) const SizedBox(height: 8),
              _GroupTrackRow(track: indexed.$2, rank: indexed.$1 + 1),
            ],
          ],
        ),
      ),
    );
  }

  String _webSearchQueryForTrackGroupSheet() {
    return switch (rankingScope) {
      RankingScope.artists => _artistWebSearchQuery(rankingTitle ?? title),
      RankingScope.albums => _joinSearchTerms([title, subtitle]),
      _ => '',
    };
  }
}

class _TrackGroupSummary extends StatelessWidget {
  const _TrackGroupSummary({
    required this.trackCount,
    required this.totalPlayCount,
    required this.totalSkipCount,
    required this.totalListeningSeconds,
    required this.topTrack,
    required this.latestTrack,
    this.includesSupplemental = false,
  });

  final int trackCount;
  final int totalPlayCount;
  final int totalSkipCount;
  final int totalListeningSeconds;
  final LibraryTrack? topTrack;
  final LibraryTrack? latestTrack;
  final bool includesSupplemental;

  @override
  Widget build(BuildContext context) {
    final values = [
      _GroupSummaryValue(
        icon: Icons.music_note_rounded,
        label: _t(context, 'Tracks', '曲'),
        value: _numberFormat(context).format(trackCount),
      ),
      _GroupSummaryValue(
        icon: Icons.play_arrow_rounded,
        label: _t(context, 'Plays', '再生回数'),
        value: _numberFormat(context).format(totalPlayCount),
      ),
      _GroupSummaryValue(
        icon: Icons.fast_forward_rounded,
        label: includesSupplemental
            ? _t(
                context,
                'Skips (library)',
                'スキップ（登録曲）',
                zh: '跳过（媒体库）',
                ko: '건너뛰기 (보관함)',
              )
            : _t(context, 'Skips', 'スキップ'),
        value: _numberFormat(context).format(totalSkipCount),
      ),
      _GroupSummaryValue(
        icon: Icons.schedule_rounded,
        label: _t(context, 'Hours', '時間'),
        value: _hoursLabel(context, totalListeningSeconds),
      ),
      _GroupSummaryValue(
        icon: Icons.leaderboard_rounded,
        label: _t(context, 'Top song', '上位の曲'),
        value: topTrack?.title ?? _t(context, 'None', 'なし'),
      ),
      _GroupSummaryValue(
        icon: Icons.history_rounded,
        label: _t(context, 'Latest', '直近'),
        value: latestTrack == null
            ? _t(context, 'None', 'なし')
            : latestTrack!.title,
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 3 : 2;
        return GridView.builder(
          padding: EdgeInsets.zero,
          primary: false,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: values.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: columns == 3 ? 2.35 : 2.05,
          ),
          itemBuilder: (context, index) =>
              _TrackGroupSummaryTile(value: values[index]),
        );
      },
    );
  }
}

class _TrackGroupSummaryTile extends StatelessWidget {
  const _TrackGroupSummaryTile({required this.value});

  final _GroupSummaryValue value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.44,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.34),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            Icon(value.icon, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    value.value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupTrackRow extends ConsumerWidget {
  const _GroupTrackRow({required this.track, required this.rank});

  final LibraryTrack track;
  final int rank;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final artwork = ref.watch(trackArtworkProvider(track.id));
    final native = ref.watch(
      musicStatsControllerProvider.select((value) => value.value?.overview),
    );
    final supplemental =
        native != null && !native.isDemo && _isOutsideLibrary(native, track);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () =>
            _showTrackDetailSheet(context, track, isSupplemental: supplemental),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Row(
            children: [
              SizedBox(
                width: 30,
                child: Text(
                  '$rank',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                  dimension: 42,
                  child: _TrackArtworkImage(track: track, artwork: artwork),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      supplemental
                          ? '${track.albumTitle} · ${_t(context, 'Outside library', 'ライブラリ外', zh: '资料库外', ko: '보관함 외')}'
                          : track.albumTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (supplemental)
                SizedBox(
                  width: 140,
                  child: Text(
                    _minimumPlayCountLabel(context, track.playCount),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                )
              else
                Text(
                  _numberFormat(context).format(track.playCount),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                  ),
                ),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrackArtworkImage extends StatelessWidget {
  const _TrackArtworkImage({
    required this.track,
    required this.artwork,
    super.key,
  });

  final LibraryTrack track;
  final AsyncValue<Uint8List?> artwork;

  @override
  Widget build(BuildContext context) {
    final bytes = artwork.asData?.value;
    if (bytes != null) {
      return Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
    }

    final asset = track.artworkAsset;
    if (asset != null) {
      return Image.asset(asset, fit: BoxFit.cover);
    }

    return const _MissingArtworkPlaceholder();
  }
}

class _MissingArtworkPlaceholder extends StatelessWidget {
  const _MissingArtworkPlaceholder();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLight = theme.brightness == Brightness.light;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final shortestSide = math.min(
            constraints.maxWidth,
            constraints.maxHeight,
          );
          final recordSize = (shortestSide * 1.18).clamp(58.0, 190.0);
          final holeSize = recordSize * 0.22;
          final ringWidth = (recordSize * 0.075).clamp(3.0, 12.0);
          final recordColor = isLight
              ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.20)
              : Colors.white.withValues(alpha: 0.22);
          final ringColor = isLight
              ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.08)
              : Colors.white.withValues(alpha: 0.10);
          final holeColor = theme.colorScheme.surfaceContainerHighest;

          return ClipRect(
            child: Stack(
              children: [
                Positioned(
                  right: -recordSize * 0.24,
                  bottom: -recordSize * 0.24,
                  child: SizedBox.square(
                    dimension: recordSize,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: recordColor,
                        border: Border.all(color: ringColor, width: ringWidth),
                      ),
                      child: Center(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: holeColor,
                            border: Border.all(
                              color: ringColor,
                              width: math.max(1.0, ringWidth * 0.45),
                            ),
                          ),
                          child: SizedBox.square(dimension: holeSize),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ignore: unused_element
class _NowTrackPanel extends StatelessWidget {
  const _NowTrackPanel({required this.track, required this.artwork});

  final LibraryTrack track;
  final AsyncValue<Uint8List?> artwork;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.all(16),
      radius: 32,
      tint: const Color(0x32FFFFFF),
      borderOpacity: 0.18,
      shadowOpacity: 0.24,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 680;
          final details = _NowTrackCopy(track: track);

          if (wide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(
                  width: 232,
                  child: _AlbumArtwork(track: track, artwork: artwork),
                ),
                const SizedBox(width: 22),
                Expanded(child: details),
              ],
            );
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AlbumArtwork(track: track, artwork: artwork),
              const SizedBox(height: 18),
              details,
            ],
          );
        },
      ),
    );
  }
}

class _NowTrackCopy extends StatelessWidget {
  const _NowTrackCopy({required this.track});

  final LibraryTrack track;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _TrackChip(
              icon: Icons.graphic_eq_rounded,
              label: _t(context, 'Recent play', '直近再生'),
            ),
            if (track.isCloudItem)
              _TrackChip(
                icon: Icons.cloud_rounded,
                label: _t(context, 'Cloud', 'クラウド'),
              ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          track.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineLarge?.copyWith(
            fontSize: 36,
            height: 1.05,
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          track.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          track.albumTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 18),
        _PlaybackControls(track: track),
        const SizedBox(height: 10),
        _OpenInAppleMusicButton(track: track),
        _SearchWebButton(
          query: _trackWebSearchQuery(track),
          subject: track.title,
        ),
      ],
    );
  }
}

class _TrackChip extends StatelessWidget {
  const _TrackChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.28),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 6),
            Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AlbumArtwork extends StatelessWidget {
  const _AlbumArtwork({required this.track, required this.artwork});

  final LibraryTrack track;
  final AsyncValue<Uint8List?> artwork;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = artwork.asData?.value;

    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: bytes == null
            ? const _MissingArtworkPlaceholder()
            : Image.memory(
                bytes,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stackTrace) => ColoredBox(
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: Icon(
                    Icons.album_rounded,
                    size: 72,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
      ),
    );
  }
}

String _playFromBeginningLabel(BuildContext context) {
  return _t(
    context,
    'Play from beginning',
    '最初から再生',
    zh: '从头播放',
    ko: '처음부터 재생',
  );
}

class _PlaybackControls extends ConsumerWidget {
  const _PlaybackControls({required this.track, this.compact = false});

  final LibraryTrack track;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(playbackControllerProvider);
    final busy = state.isBusy;
    final isPlaying = state.isTrackPlaying(track.id, track: track);

    Widget secondary({
      required VoidCallback? onPressed,
      required String tooltip,
      required Widget icon,
    }) => compact
        ? IconButton(onPressed: onPressed, tooltip: tooltip, icon: icon)
        : IconButton.filledTonal(
            onPressed: onPressed,
            tooltip: tooltip,
            icon: icon,
          );
    return Wrap(
      key: compact ? const ValueKey('track-detail-transport') : null,
      spacing: compact ? 2 : 10,
      runSpacing: compact ? 4 : 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        secondary(
          onPressed: busy
              ? null
              : () {
                  ref
                      .read(playbackControllerProvider.notifier)
                      .skipToPrevious();
                },
          tooltip: _t(context, 'Previous', '前へ'),
          icon: const Icon(Icons.skip_previous_rounded),
        ),
        IconButton.filled(
          style: IconButton.styleFrom(
            backgroundColor: theme.colorScheme.primary,
            foregroundColor: theme.colorScheme.onPrimary,
            minimumSize: Size.square(compact ? 48 : 56),
          ),
          onPressed: busy
              ? null
              : () {
                  ref
                      .read(playbackControllerProvider.notifier)
                      .toggleTrack(track.id);
                },
          tooltip: isPlaying
              ? _t(context, 'Pause', '一時停止')
              : _t(context, 'Play this track', 'この曲を再生'),
          icon: Icon(
            isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
            size: compact ? 24 : 32,
          ),
        ),
        secondary(
          onPressed: busy
              ? null
              : () {
                  ref
                      .read(playbackControllerProvider.notifier)
                      .restartTrack(track.id);
                },
          tooltip: _playFromBeginningLabel(context),
          icon: const Icon(Icons.replay_rounded),
        ),
        if (state.isPlaying && !isPlaying)
          secondary(
            onPressed: busy
                ? null
                : () {
                    ref.read(playbackControllerProvider.notifier).pause();
                  },
            tooltip: _t(context, 'Pause', '一時停止'),
            icon: const Icon(Icons.pause_rounded),
          ),
        secondary(
          onPressed: busy
              ? null
              : () {
                  ref.read(playbackControllerProvider.notifier).skipToNext();
                },
          tooltip: _t(context, 'Next', '次へ'),
          icon: const Icon(Icons.skip_next_rounded),
        ),
      ],
    );
  }
}

class _OpenInAppleMusicButton extends StatelessWidget {
  const _OpenInAppleMusicButton({required this.track, this.compact = false});

  final LibraryTrack track;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exactSongLink = hasAppleMusicSongLink(track);
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: compact ? 1 : null,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: theme.colorScheme.onSurface,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        ),
        onPressed: () => _openAppleMusicTrack(context, track),
        icon: const Icon(Icons.open_in_new_rounded),
        label: Text(
          exactSongLink
              ? _t(context, 'Open song in Apple Music', '曲をApple Musicで開く')
              : _t(context, 'Search in Apple Music', 'Apple Musicで検索'),
        ),
      ),
    );
  }
}

class _SearchWebButton extends StatelessWidget {
  const _SearchWebButton({
    required this.query,
    required this.subject,
    this.compact = false,
  });

  final String query;
  final String subject;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (query.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: compact ? 1 : null,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: theme.colorScheme.onSurfaceVariant,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          tapTargetSize: compact
              ? MaterialTapTargetSize.padded
              : MaterialTapTargetSize.shrinkWrap,
          visualDensity: compact
              ? VisualDensity.standard
              : VisualDensity.compact,
        ),
        onPressed: () => _openWebSearch(context, query, subject),
        icon: const Icon(Icons.travel_explore_rounded, size: 18),
        label: Text(_t(context, 'Search the web', 'Webで検索')),
      ),
    );
  }
}

class _TrackDetailsPanel extends ConsumerWidget {
  const _TrackDetailsPanel({required this.track, required this.isSupplemental});

  final LibraryTrack track;
  final bool isSupplemental;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );
    final artistTracks = overview == null
        ? const <LibraryTrack>[]
        : _tracksByArtist(overview, track.artist);
    final albumTracks = overview == null
        ? const <LibraryTrack>[]
        : _tracksByAlbum(overview, track);
    final albumArtist = track.albumArtist ?? track.artist;
    final albumArtistTracks = overview == null
        ? const <LibraryTrack>[]
        : _tracksByAlbumArtist(overview, albumArtist);
    final genreTracks = track.genre == null || overview == null
        ? const <LibraryTrack>[]
        : _tracksByGenre(overview, track.genre!);
    final playCount = _numberFormat(context).format(track.playCount);
    final VoidCallback? showRanking = isSupplemental
        ? null
        : () => _focusTrackInRanking(context, ref, track, closeAllRoutes: true);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth <
                250 * (MediaQuery.textScalerOf(context).scale(16) / 16);
            final cards = [
              _TrackStatCard(
                label: _t(context, 'Plays', '再生回数'),
                value: isSupplemental && track.playCount == 0
                    ? _replayNotRecorded(context)
                    : isSupplemental
                    ? _t(
                        context,
                        'At least $playCount',
                        '$playCount回以上',
                        zh: '至少 $playCount 次',
                        ko: '$playCount회 이상',
                        template: "At least {0}",
                        values: () => [
                          _playCountLabel(context, track.playCount),
                        ],
                      )
                    : _playCountLabel(context, track.playCount),
                onTap: () => _showSongReplayHistory(context, track),
              ),
              _TrackStatCard(
                label: _t(context, 'Skips', 'スキップ'),
                value: isSupplemental
                    ? _t(context, 'Not tracked', '未計測', zh: '未记录', ko: '측정 안 함')
                    : _skipCountLabel(context, track.skipCount),
                onTap: showRanking,
              ),
            ];

            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [cards[0], const Divider(height: 1), cards[1]],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 12),
                Expanded(child: cards[1]),
              ],
            );
          },
        ),
        const Divider(height: 16),
        _TrackDetailRow(
          label: isSupplemental && track.lastPlayedAtIsObservation
              ? _t(context, 'Date noted', '履歴で確認した日', zh: '记录确认日', ko: '기록 확인일')
              : _t(context, 'Last played', '最後に再生した日'),
          value: isSupplemental && track.lastPlayedAt == null
              ? _t(
                  context,
                  'Time unavailable',
                  '再生日時不明',
                  zh: '时间不可用',
                  ko: '시간 정보 없음',
                )
              : isSupplemental
              ? _playedAtLabel(context, track.lastPlayedAt)
              : _replayDateLabel(context, ref, track, compact: false),
        ),

        const Divider(height: 20),
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 8),
          child: Text(
            _t(context, 'Song information', '曲の情報', zh: '歌曲信息', ko: '곡 정보'),
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        _TrackDetailRow(
          label: _t(context, 'Artist', 'アーティスト'),
          value: track.artist,
          onTap: artistTracks.isEmpty
              ? null
              : () => _showTrackGroupSheet(
                  context,
                  title: track.artist,
                  subtitle: _t(context, 'Artist songs', 'アーティストの曲'),
                  icon: Icons.person_outline,
                  tracks: artistTracks,
                  rankingScope: RankingScope.artists,
                  rankingTitle: track.artist,
                  webSearchQuery: _artistWebSearchQuery(track.artist),
                  webSearchSubject: track.artist,
                ),
        ),
        const Divider(height: 1),
        _TrackDetailRow(
          label: _t(context, 'Album', 'アルバム'),
          value: track.albumTitle,
          onTap: albumTracks.isEmpty
              ? null
              : () => _showTrackGroupSheet(
                  context,
                  title: track.albumTitle,
                  subtitle: albumArtist,
                  icon: Icons.album_outlined,
                  tracks: albumTracks,
                  rankingScope: RankingScope.albums,
                  rankingTitle: _albumRankingTitle(track),
                  webSearchQuery: _albumWebSearchQuery(track),
                  webSearchSubject: track.albumTitle,
                ),
        ),
        const Divider(height: 1),
        _TrackDetailRow(
          label: _t(context, 'Album artist', 'アルバムアーティスト'),
          value: albumArtist,
          onTap: albumArtistTracks.isEmpty
              ? null
              : () => _showTrackGroupSheet(
                  context,
                  title: albumArtist,
                  subtitle: _t(context, 'Album artist songs', 'アルバムアーティストの曲'),
                  icon: Icons.mic_external_on_outlined,
                  tracks: albumArtistTracks,
                  rankingScope: RankingScope.artists,
                  rankingTitle: albumArtist,
                  webSearchQuery: _artistWebSearchQuery(albumArtist),
                  webSearchSubject: albumArtist,
                ),
        ),
        const Divider(height: 1),
        _TrackDetailRow(
          label: _t(context, 'Duration', '曲の長さ'),
          value: _durationLabel(track.duration),
        ),
        if (track.genre != null) ...[
          const Divider(height: 1),
          _TrackDetailRow(
            label: _t(context, 'Genre', 'ジャンル'),
            value: track.genre!,
            onTap: genreTracks.isEmpty
                ? null
                : () => _showTrackGroupSheet(
                    context,
                    title: track.genre!,
                    subtitle: _t(context, 'Genre songs', 'ジャンルの曲'),
                    icon: Icons.category_outlined,
                    tracks: genreTracks,
                  ),
          ),
        ],
      ],
    );
  }
}

class _TrackLibraryContextPanel extends ConsumerWidget {
  const _TrackLibraryContextPanel({required this.track});

  final LibraryTrack track;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );
    final lyricsAsync = _watchTrackLyrics(ref, track);
    final lyrics = lyricsAsync.asData?.value?.trim();
    final isLoadingLyrics = lyricsAsync.isLoading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TrackContextTitle(
          icon: Icons.playlist_play_rounded,
          title: _t(context, 'Playlists', 'プレイリスト'),
        ),
        const SizedBox(height: 12),
        if (track.playlistNames.isEmpty)
          _TrackContextEmptyText(
            text: _t(
              context,
              'No playlist membership was returned for this song.',
              'この曲が登録されているプレイリストは取得されていません。',
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final playlistName in track.playlistNames)
                _TrackMetadataChip(
                  icon: Icons.queue_music_rounded,
                  label: playlistName,
                  onTap: overview == null
                      ? null
                      : () {
                          final tracks = _tracksByPlaylist(
                            overview,
                            playlistName,
                          );
                          if (tracks.isEmpty) {
                            return;
                          }
                          _showTrackGroupSheet(
                            context,
                            title: playlistName,
                            subtitle: _t(
                              context,
                              'Playlist songs',
                              'プレイリスト内の曲',
                            ),
                            icon: Icons.playlist_play_rounded,
                            tracks: tracks,
                          );
                        },
                ),
            ],
          ),
        const Divider(height: 24),
        _TrackContextTitle(
          icon: Icons.lyrics_outlined,
          title: _t(context, 'Lyrics', '歌詞'),
        ),
        const SizedBox(height: 12),
        if (isLoadingLyrics && !lyricsAsync.hasValue)
          const _LyricsSkeleton()
        else if (lyrics == null || lyrics.isEmpty)
          _TrackContextEmptyText(
            text: _t(
              context,
              'No local lyrics were found for this song.',
              'この曲のローカル歌詞は見つかりませんでした。',
              zh: '未找到此歌曲的本地歌词。',
              ko: '이 곡의 로컬 가사를 찾을 수 없습니다.',
            ),
          )
        else
          _CollapsibleLyricsText(lyrics: lyrics),
      ],
    );
  }
}

class _CollapsibleLyricsText extends StatefulWidget {
  const _CollapsibleLyricsText({required this.lyrics});

  final String lyrics;

  @override
  State<_CollapsibleLyricsText> createState() => _CollapsibleLyricsTextState();
}

class _CollapsibleLyricsTextState extends State<_CollapsibleLyricsText> {
  static const _collapsedLineCount = 3;

  bool _expanded = false;

  String get _lyrics => _normalizeLyricsText(widget.lyrics);

  bool get _shouldCollapse {
    final lyrics = _lyrics;
    final explicitLines = lyrics.split('\n').length;
    return explicitLines > _collapsedLineCount || lyrics.length > 160;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shouldCollapse = _shouldCollapse;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SelectableText(
          _lyrics,
          maxLines: shouldCollapse && !_expanded ? _collapsedLineCount : null,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
            height: 1.55,
          ),
        ),
        if (shouldCollapse) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () {
              setState(() {
                _expanded = !_expanded;
              });
            },
            icon: Icon(
              _expanded ? Icons.expand_less_rounded : Icons.expand_more_rounded,
              size: 18,
            ),
            label: Text(
              _t(
                context,
                _expanded ? 'Show less' : 'Show all lyrics',
                _expanded ? '閉じる' : '歌詞をすべて表示',
              ),
            ),
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 6),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              textStyle: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _TrackContextTitle extends StatelessWidget {
  const _TrackContextTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: theme.textTheme.titleSmall?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      ],
    );
  }
}

class _TrackContextEmptyText extends StatelessWidget {
  const _TrackContextEmptyText({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
        height: 1.45,
      ),
    );
  }
}

class _TrackMetadataChip extends StatelessWidget {
  const _TrackMetadataChip({
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(999);
    final maxLabelWidth = (MediaQuery.sizeOf(context).width - 128)
        .clamp(96.0, 240.0)
        .toDouble();
    final content = DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: radius,
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.24),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: theme.colorScheme.primary),
            const SizedBox(width: 7),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxLabelWidth),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (onTap == null) {
      return content;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(borderRadius: radius, onTap: onTap, child: content),
    );
  }
}

class _TrackDetailRow extends StatelessWidget {
  const _TrackDetailRow({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = LayoutBuilder(
      builder: (context, bounds) {
        final stacked =
            bounds.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(16) > 23;
        final labelText = Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        );
        final valueText = Text(
          value,
          textAlign: stacked ? TextAlign.start : TextAlign.end,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurface,
            fontWeight: FontWeight.w600,
          ),
        );
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Expanded(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            labelText,
                            const SizedBox(height: 4),
                            valueText,
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(flex: 4, child: labelText),
                            const SizedBox(width: 12),
                            Expanded(flex: 6, child: valueText),
                          ],
                        ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
    return onTap == null ? content : InkWell(onTap: onTap, child: content);
  }
}

class _TrackStatCard extends StatelessWidget {
  const _TrackStatCard({required this.label, required this.value, this.onTap});

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Flexible(
                  child: Text(
                    value,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.onSurface,
                    ),
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: colors.onSurfaceVariant,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
    return onTap == null ? content : InkWell(onTap: onTap, child: content);
  }
}
