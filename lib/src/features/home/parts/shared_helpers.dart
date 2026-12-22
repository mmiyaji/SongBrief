part of '../home_screen.dart';

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.label,
    required this.value,
    this.valuePlaceholder,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final Widget? valuePlaceholder;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, color: theme.colorScheme.primary, size: 20),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final valueWidth = math.min(
                  260.0,
                  math.max(156.0, constraints.maxWidth * 0.38),
                );
                final labelText = Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                );
                final valueText =
                    valuePlaceholder ??
                    _SettingsRowValue(
                      value: value,
                      showOpenIcon: onTap != null,
                    );

                if (constraints.maxWidth < 360) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [labelText, const SizedBox(height: 4), valueText],
                  );
                }

                return Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(child: labelText),
                    const SizedBox(width: 16),
                    SizedBox(width: valueWidth, child: valueText),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );

    if (onTap == null) {
      return content;
    }

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: content,
    );
  }
}

class _SettingsRowValue extends StatelessWidget {
  const _SettingsRowValue({required this.value, required this.showOpenIcon});

  final String value;
  final bool showOpenIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = showOpenIcon ? theme.colorScheme.primary : null;
    return Row(
      mainAxisSize: MainAxisSize.max,
      children: [
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.left,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (showOpenIcon) ...[
          const SizedBox(width: 6),
          Icon(Icons.open_in_new_rounded, color: color, size: 18),
        ],
      ],
    );
  }
}

class _RankingList extends StatefulWidget {
  const _RankingList({
    required this.overview,
    required this.scope,
    required this.entries,
    required this.showLastPlayedAt,
    required this.focus,
  });

  final LibraryOverview overview;
  final RankingScope scope;
  final List<RankingEntry> entries;
  final bool showLastPlayedAt;
  final RankingFocus? focus;

  @override
  State<_RankingList> createState() => _RankingListState();
}

class _RankingListState extends State<_RankingList> {
  final _focusedRowKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _scheduleFocusedScroll();
  }

  @override
  void didUpdateWidget(covariant _RankingList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focus != widget.focus ||
        oldWidget.scope != widget.scope ||
        oldWidget.entries != widget.entries) {
      _scheduleFocusedScroll();
    }
  }

  void _scheduleFocusedScroll() {
    if (_focusedIndex() < 0) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      final context = _focusedRowKey.currentContext;
      if (context == null) {
        return;
      }
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        alignment: 0.34,
      );
    });
  }

  int _focusedIndex() {
    final focus = widget.focus;
    if (focus == null || focus.scope != widget.scope) {
      return -1;
    }
    return widget.entries.indexWhere(
      (entry) => _entryMatchesFocus(entry, focus),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) {
      return const SizedBox.shrink();
    }

    final focusedIndex = _focusedIndex();
    final maxPlayCount = widget.entries
        .map((entry) => entry.playCount)
        .reduce((a, b) => a > b ? a : b);

    return Column(
      children: widget.entries.indexed
          .map(
            (indexed) => _RankingRow(
              rank: indexed.$1 + 1,
              rowKey: indexed.$1 == focusedIndex ? _focusedRowKey : null,
              overview: widget.overview,
              scope: widget.scope,
              entry: indexed.$2,
              maxPlayCount: maxPlayCount,
              showLastPlayedAt: widget.showLastPlayedAt,
              isFocused: indexed.$1 == focusedIndex,
            ),
          )
          .toList(),
    );
  }
}

class _RankingRow extends ConsumerWidget {
  const _RankingRow({
    required this.rank,
    required this.rowKey,
    required this.overview,
    required this.scope,
    required this.entry,
    required this.maxPlayCount,
    required this.showLastPlayedAt,
    required this.isFocused,
  });

  final int rank;
  final Key? rowKey;
  final LibraryOverview overview;
  final RankingScope scope;
  final RankingEntry entry;
  final int maxPlayCount;
  final bool showLastPlayedAt;
  final bool isFocused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final number = _numberFormat(context);
    final ratio = maxPlayCount == 0 ? 0.0 : entry.playCount / maxPlayCount;
    final barColor = theme.colorScheme.primary;
    final rankBadgeTextColor = rank <= 3
        ? theme.colorScheme.onSurface
        : theme.colorScheme.onSurfaceVariant;
    final track = overview.trackById(entry.representativeTrackId);
    final artwork = track == null
        ? const AsyncData<Uint8List?>(null)
        : ref.watch(trackArtworkProvider(track.id));
    final nativeOverview = ref.watch(
      musicStatsControllerProvider.select((s) => s.value?.overview),
    );
    final nativeTrack = nativeOverview?.trackById(entry.representativeTrackId);
    final onTap = nativeOverview == null
        ? null
        : _rankingEntryTapHandler(
            context,
            overview,
            entry,
            nativeTrack ?? track,
            isSupplemental:
                track != null && _isOutsideLibrary(nativeOverview, track),
          );

    return Padding(
      key: rowKey,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        decoration: BoxDecoration(
          color: isFocused
              ? theme.colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: isFocused
                ? theme.colorScheme.primary.withValues(alpha: 0.42)
                : Colors.transparent,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Column(
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      alignment: Alignment.center,
                      child: Text(
                        '$rank',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: rankBadgeTextColor,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    _RankingArtwork(
                      entry: entry,
                      track: track,
                      artwork: artwork,
                      scope: scope,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            showLastPlayedAt && entry.lastPlayedAt != null
                                ? track?.lastPlayedAtIsObservation == true
                                      ? _shortPlayedAtLabel(
                                          context,
                                          entry.lastPlayedAt,
                                          isObservation: true,
                                        )
                                      : _dateTimeFormat(
                                          context,
                                        ).format(entry.lastPlayedAt!.toLocal())
                                : entry.subtitle,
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
                    const SizedBox(width: 12),
                    Text(
                      number.format(entry.playCount),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: ColoredBox(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.36,
                    ),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: ratio.clamp(0.0, 1.0),
                        child: SizedBox(
                          height: 5,
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: barColor),
                          ),
                        ),
                      ),
                    ),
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

VoidCallback? _rankingEntryTapHandler(
  BuildContext context,
  LibraryOverview overview,
  RankingEntry entry,
  LibraryTrack? representativeTrack, {
  required bool isSupplemental,
}) {
  return switch (entry.kind) {
    RankingEntryKind.track =>
      representativeTrack == null
          ? null
          : () => _showTrackDetailSheet(
              context,
              representativeTrack,
              isSupplemental: isSupplemental,
            ),
    RankingEntryKind.artist => () {
      final tracks = _tracksByArtist(overview, entry.title);
      if (tracks.isEmpty) {
        return;
      }
      _showTrackGroupSheet(
        context,
        title: entry.title,
        subtitle: _t(context, 'Artist songs', 'アーティストの曲'),
        icon: Icons.person_pin_rounded,
        tracks: tracks,
        rankingScope: RankingScope.artists,
        rankingTitle: entry.title,
        webSearchQuery: _artistWebSearchQuery(entry.title),
        webSearchSubject: entry.title,
      );
    },
    RankingEntryKind.album =>
      representativeTrack == null
          ? null
          : () {
              final tracks = _tracksByAlbum(overview, representativeTrack);
              if (tracks.isEmpty) {
                return;
              }
              _showTrackGroupSheet(
                context,
                title: representativeTrack.albumTitle,
                subtitle: _t(context, 'Album songs', 'アルバム内の曲'),
                icon: Icons.album_rounded,
                tracks: tracks,
                rankingScope: RankingScope.albums,
                rankingTitle: _albumRankingTitle(representativeTrack),
                webSearchQuery: _albumWebSearchQuery(representativeTrack),
                webSearchSubject: representativeTrack.albumTitle,
              );
            },
  };
}

class _RankingArtwork extends StatelessWidget {
  const _RankingArtwork({
    required this.entry,
    required this.track,
    required this.artwork,
    required this.scope,
  });

  final RankingEntry entry;
  final LibraryTrack? track;
  final AsyncValue<Uint8List?> artwork;
  final RankingScope scope;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bytes = artwork.asData?.value;
    final asset = track?.artworkAsset;
    final isArtist = scope == RankingScope.artists;
    final radius = BorderRadius.circular(isArtist ? 999 : 12);

    final Widget child;
    if (bytes != null) {
      child = Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true);
    } else if (asset != null) {
      child = Image.asset(asset, fit: BoxFit.cover);
    } else {
      child = ColoredBox(
        color: theme.colorScheme.primary.withValues(alpha: 0.14),
        child: Center(
          child: Text(
            entry.title.isEmpty ? '?' : entry.title.substring(0, 1),
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.w900,
            ),
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: radius,
      child: SizedBox.square(dimension: 46, child: child),
    );
  }
}

class _EmptyLibraryPanel extends ConsumerWidget {
  const _EmptyLibraryPanel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return GlassSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.album, color: theme.colorScheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _t(
                        context,
                        'No Apple Music songs are available yet.',
                        'Apple Musicの曲をまだ利用できません。',
                        zh: '还没有可用的 Apple Music 歌曲。',
                        ko: '아직 사용할 수 있는 Apple Music 곡이 없습니다.',
                      ),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _t(
                        context,
                        'Music access or songs in your Music library are needed for real data. Until then, you can preview SongBrief with temporary demo data.',
                        '実データの表示には、ミュージックアクセスまたはミュージックライブラリ内の曲が必要です。それまでは、一時的なデモデータでSongBriefを試せます。',
                        zh: '显示真实数据需要音乐访问权限或音乐资料库中的歌曲。在此之前，你可以使用临时演示数据预览 SongBrief。',
                        ko: '실제 데이터를 표시하려면 음악 접근 권한 또는 음악 보관함의 곡이 필요합니다. 그전까지는 임시 데모 데이터로 SongBrief를 미리 볼 수 있습니다.',
                      ),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: () => _enableTemporaryDemoLibrary(context, ref),
              icon: const Icon(Icons.preview_rounded),
              label: Text(
                _t(
                  context,
                  'Show demo data',
                  'デモデータを表示',
                  zh: '显示演示数据',
                  ko: '데모 데이터 표시',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _enableTemporaryDemoLibrary(
  BuildContext context,
  WidgetRef ref,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        _t(
          context,
          'Show temporary demo data?',
          '一時的なデモデータを表示しますか？',
          zh: '显示临时演示数据？',
          ko: '임시 데모 데이터를 표시할까요?',
        ),
      ),
      content: Text(
        _t(
          context,
          'SongBrief will show sample songs and listening records so you can try the app. Demo data is not saved to your listening records or synced with iCloud. If Music access is allowed later, or songs are added to your Music library, the real library will automatically replace the demo data.',
          'SongBriefを試せるように、サンプルの曲と聴取記録を表示します。デモデータは聴取記録として保存されず、iCloudにも同期されません。あとでミュージックへのアクセスが許可された場合、またはミュージックライブラリに曲が追加された場合は、実際のライブラリに自動で置き換わります。',
          zh: 'SongBrief 将显示示例歌曲和聆听记录，方便你试用应用。演示数据不会保存为聆听记录，也不会同步到 iCloud。之后如果允许访问音乐，或向音乐资料库添加歌曲，真实资料库会自动替换演示数据。',
          ko: 'SongBrief를 시험해 볼 수 있도록 샘플 곡과 청취 기록을 표시합니다. 데모 데이터는 청취 기록으로 저장되지 않으며 iCloud와 동기화되지 않습니다. 나중에 음악 접근을 허용하거나 음악 보관함에 곡을 추가하면 실제 보관함이 데모 데이터를 자동으로 대체합니다.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(_t(context, 'Cancel', 'キャンセル')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            _t(context, 'Show demo', 'デモを表示', zh: '显示演示', ko: '데모 표시'),
          ),
        ),
      ],
    ),
  );

  if (confirmed != true || !context.mounted) {
    return;
  }

  ref.read(temporaryDemoLibraryProvider.notifier).setEnabled(true);
  await ref.read(musicStatsControllerProvider.notifier).refreshStats();
}

bool get _isIosApp => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

// Matches LaunchBackground.imageset/background.png in the iOS runner.
const _iosLaunchBackground = Color(0xFF040708);

class _LoadingState extends StatelessWidget {
  const _LoadingState();

  @override
  Widget build(BuildContext context) {
    final showIcon = _isIosApp;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showIcon) ...[
                const _AnimatedLoadingIcon(),
                const SizedBox(height: 26),
              ],
              const _LoadingStatusText(),
              if (!showIcon && !reduceMotion) ...[
                const SizedBox(height: 12),
                const SizedBox(
                  width: 64,
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AnimatedLoadingIcon extends StatefulWidget {
  const _AnimatedLoadingIcon();

  @override
  State<_AnimatedLoadingIcon> createState() => _AnimatedLoadingIconState();
}

class _AnimatedLoadingIconState extends State<_AnimatedLoadingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion && _controller.isAnimating) {
      _controller.stop();
    } else if (!reduceMotion && !_controller.isAnimating) {
      _controller.repeat();
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => _LoadingPulseLoader(
          progress: reduceMotion ? 0.62 : _controller.value,
        ),
      ),
    );
  }
}

class _LoadingStatusText extends ConsumerWidget {
  const _LoadingStatusText();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stage = ref.watch(
      libraryLoadProgressProvider.select((progress) => progress?.stage),
    );
    final label = switch (stage) {
      LibraryLoadStage.buildingOverview => _t(
        context,
        'Preparing your statistics',
        '統計を準備しています',
        zh: '正在准备统计数据',
        ko: '통계를 준비하고 있습니다',
      ),
      LibraryLoadStage.savingSnapshot => _t(
        context,
        'Saving today’s listening record',
        '今日の聴取記録を保存しています',
        zh: '正在保存今天的聆听记录',
        ko: '오늘의 감상 기록을 저장하고 있습니다',
      ),
      LibraryLoadStage.loadingHistory => _listeningHistoryLoadingLabel(context),
      _ => _libraryLoadingLabel(context),
    };

    return Semantics(
      liveRegion: true,
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.w900),
      ),
    );
  }
}

String _listeningHistoryLoadingLabel(BuildContext context) => _t(
  context,
  'Loading your listening history',
  '聴取記録を読み込んでいます',
  zh: '正在读取聆听记录',
  ko: '감상 기록을 읽고 있습니다',
);

String _libraryLoadingLabel(BuildContext context) => _t(
  context,
  'Reading your library',
  'ライブラリを読み込んでいます',
  zh: '正在读取音乐库',
  ko: '라이브러리를 읽는 중',
);

class _LoadingSkeleton extends StatefulWidget {
  const _LoadingSkeleton({
    required this.label,
    required this.child,
    this.showStatus = false,
    this.highlightOpacity = 0.34,
  });

  final String label;
  final Widget child;
  final bool showStatus;
  final double highlightOpacity;

  @override
  State<_LoadingSkeleton> createState() => _LoadingSkeletonState();
}

class _LoadingSkeletonState extends State<_LoadingSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wave;
  late final Timer _waveDelay;
  Timer? _statusDelay;
  bool _waveReady = false;
  bool _statusVisible = false;

  @override
  void initState() {
    super.initState();
    _wave = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    );
    _waveDelay = Timer(const Duration(milliseconds: 400), () {
      setState(() => _waveReady = true);
      _updateMotion();
    });
    if (widget.showStatus) {
      _statusDelay = Timer(const Duration(seconds: 2), () {
        setState(() => _statusVisible = true);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Subscribe even before the delay expires so a setting change stops motion.
    _updateMotion();
  }

  void _updateMotion() {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_waveReady && !reduceMotion) {
      if (!_wave.isAnimating) _wave.repeat();
    } else {
      _wave.reset();
    }
  }

  @override
  void dispose() {
    _waveDelay.cancel();
    _statusDelay?.cancel();
    _wave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final animate = _waveReady && !MediaQuery.disableAnimationsOf(context);
    final highlight = theme.colorScheme.onSurface;
    return Semantics(
      container: true,
      label: widget.label,
      liveRegion: widget.showStatus && _statusVisible,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showStatus)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Opacity(
                  opacity: _statusVisible ? 1 : 0,
                  child: Text(
                    widget.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            RepaintBoundary(
              child: animate
                  ? AnimatedBuilder(
                      animation: _wave,
                      child: widget.child,
                      builder: (context, child) {
                        // Start and end beyond the edges so the loop has no flash.
                        const halfBand = 0.60;
                        final center =
                            (2 + 2 * halfBand) * _wave.value - 1 - halfBand;
                        return ShaderMask(
                          blendMode: BlendMode.srcATop,
                          shaderCallback: (bounds) => LinearGradient(
                            begin: Alignment(center - halfBand, 0),
                            end: Alignment(center + halfBand, 0),
                            colors: [
                              highlight.withValues(alpha: 0),
                              highlight.withValues(
                                alpha: widget.highlightOpacity,
                              ),
                              highlight.withValues(alpha: 0),
                            ],
                          ).createShader(bounds),
                          child: child,
                        );
                      },
                    )
                  : widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({this.width, required this.height, this.radius = 4});

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outlineVariant
            .withValues(alpha: 0.44),
        borderRadius: BorderRadius.circular(radius),
      ),
      child: SizedBox(width: width, height: height),
    );
  }
}

class _SkeletonRows extends StatelessWidget {
  const _SkeletonRows({this.ranked = false, this.count = 5});

  final bool ranked;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < count; index++) ...[
          if (index > 0) const Divider(height: 1),
          Padding(
            padding: EdgeInsets.symmetric(vertical: ranked ? 12 : 9),
            child: Row(
              children: [
                if (ranked) ...[
                  const _SkeletonBlock(width: 20, height: 11),
                  const SizedBox(width: 18),
                ],
                const _SkeletonBlock(width: 42, height: 42, radius: 7),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FractionallySizedBox(
                        widthFactor: index.isEven ? 0.55 : 0.42,
                        alignment: AlignmentDirectional.centerStart,
                        child: const _SkeletonBlock(height: 11),
                      ),
                      const SizedBox(height: 8),
                      const FractionallySizedBox(
                        widthFactor: 0.3,
                        alignment: AlignmentDirectional.centerStart,
                        child: _SkeletonBlock(height: 8),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                _SkeletonBlock(
                  width: ranked ? 38 : 26,
                  height: ranked ? 10 : 26,
                  radius: ranked ? 4 : 13,
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _LoadingPulseLoader extends StatelessWidget {
  const _LoadingPulseLoader({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox.square(
      dimension: 112,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _LoadingOrbitPainter(
                progress: progress,
                primary: theme.colorScheme.primary,
                secondary: theme.colorScheme.secondary,
                outline: theme.colorScheme.outlineVariant,
              ),
            ),
          ),
          _LoadingBeatBars(progress: progress),
        ],
      ),
    );
  }
}

class _LoadingBeatBars extends StatelessWidget {
  const _LoadingBeatBars({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = [
      theme.colorScheme.tertiary,
      theme.colorScheme.primary,
      theme.colorScheme.secondary,
      theme.colorScheme.primary,
      theme.colorScheme.tertiary,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(colors.length, (index) {
        final phase = (progress + index * 0.13) % 1;
        final height =
            20 +
            Curves.easeInOut.transform(
                  (math.sin(phase * math.pi * 2) + 1) / 2,
                ) *
                34;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          // The shared controller already interpolates the height each frame.
          // A second implicit animation continually retargets and lags behind.
          child: Container(
            width: 8,
            height: height,
            decoration: BoxDecoration(
              color: colors[index].withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        );
      }),
    );
  }
}

class _LoadingOrbitPainter extends CustomPainter {
  const _LoadingOrbitPainter({
    required this.progress,
    required this.primary,
    required this.secondary,
    required this.outline,
  });

  final double progress;
  final Color primary;
  final Color secondary;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 8;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2
      ..color = outline.withValues(alpha: 0.26);
    canvas.drawCircle(center, radius, base);

    final sweep = math.pi * 0.78;
    final start = progress * math.pi * 2 - math.pi / 2;
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 4
      ..shader = SweepGradient(
        colors: [primary, secondary, primary],
        transform: GradientRotation(start),
      ).createShader(rect);
    canvas.drawArc(rect, start, sweep, false, arc);
  }

  @override
  bool shouldRepaint(covariant _LoadingOrbitPainter oldDelegate) {
    return progress != oldDelegate.progress ||
        primary != oldDelegate.primary ||
        secondary != oldDelegate.secondary ||
        outline != oldDelegate.outline;
  }
}

class _ErrorState extends ConsumerWidget {
  const _ErrorState();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: GlassSurface(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline, color: theme.colorScheme.error),
              const SizedBox(height: 12),
              Text(
                _t(
                  context,
                  'Could not load the music library.',
                  'ミュージックライブラリを読み込めませんでした。',
                ),
                style: theme.textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _t(
                  context,
                  'Try refreshing, or check Music access in Settings.',
                  '画面を更新するか、設定でミュージックアクセスを確認してください。',
                  zh: '请刷新屏幕，或在设置中确认音乐访问权限。',
                  ko: '화면을 새로 고치거나 설정에서 음악 접근 권한을 확인하세요.',
                ),
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => ref
                    .read(musicStatsControllerProvider.notifier)
                    .refreshStats(),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(
                  _t(context, 'Try again', '再試行', zh: '重试', ko: '다시 시도'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void _focusTrackInRanking(
  BuildContext context,
  WidgetRef ref,
  LibraryTrack track, {
  bool closeAllRoutes = false,
}) {
  ref.read(rankingScopeProvider.notifier).setScope(RankingScope.tracks);
  ref.read(rankingFocusProvider.notifier).focus(RankingFocus.track(track.id));
  ref.read(homeSectionProvider.notifier).setSection(HomeSection.rankings);
  if (closeAllRoutes) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

void _focusRankingEntry(
  BuildContext context,
  WidgetRef ref, {
  required RankingScope scope,
  required String title,
  bool closeAllRoutes = false,
}) {
  ref.read(rankingScopeProvider.notifier).setScope(scope);
  ref
      .read(rankingFocusProvider.notifier)
      .focus(RankingFocus.entry(scope: scope, title: title));
  ref.read(homeSectionProvider.notifier).setSection(HomeSection.rankings);
  if (closeAllRoutes) {
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

List<RankingEntry> _visibleRankingEntries(
  List<RankingEntry> entries,
  RankingFocus? focus,
  int requestedCount,
) {
  final minimumVisibleEntries = RankingVisibleCountController.initialCount;
  final baseVisibleCount = _clampInt(
    requestedCount,
    minimumVisibleEntries,
    entries.length,
  );
  if (focus == null) {
    return entries.take(baseVisibleCount).toList(growable: false);
  }

  final focusIndex = entries.indexWhere(
    (entry) => _entryMatchesFocus(entry, focus),
  );
  final visibleCount = focusIndex < 0
      ? baseVisibleCount
      : _clampInt(focusIndex + 1, baseVisibleCount, entries.length);
  return entries.take(visibleCount).toList(growable: false);
}

int _clampInt(int value, int minimum, int maximum) {
  if (value < minimum) {
    return minimum;
  }
  if (value > maximum) {
    return maximum;
  }
  return value;
}

bool _entryMatchesFocus(RankingEntry entry, RankingFocus focus) {
  if (focus.scope != RankingScope.tracks &&
      focus.scope != RankingScope.recent) {
    return entry.title == focus.title;
  }
  final trackId = focus.trackId;
  return trackId != null && entry.representativeTrackId == trackId;
}

List<LibraryTrack> _tracksByArtist(LibraryOverview overview, String artist) {
  return overview.tracksForArtist(artist);
}

List<LibraryTrack> _tracksByAlbumArtist(
  LibraryOverview overview,
  String albumArtist,
) {
  return overview.tracksForAlbumArtist(albumArtist);
}

List<LibraryTrack> _tracksByAlbum(
  LibraryOverview overview,
  LibraryTrack album,
) {
  return overview.tracksForAlbum(album);
}

List<LibraryTrack> _tracksByGenre(LibraryOverview overview, String genre) {
  return overview.tracksForGenre(genre);
}

List<LibraryTrack> _tracksByPlaylist(
  LibraryOverview overview,
  String playlistName,
) {
  return overview.tracksForPlaylist(playlistName);
}

List<LibraryTrack> _tracksByReleaseYear(LibraryOverview overview, int year) {
  return _sortedDrilldownTracks(
    overview.tracks.where((track) => _releaseYearForTrack(track) == year),
  );
}

List<LibraryTrack> _tracksByReleaseYearAndGenre(
  LibraryOverview overview, {
  required int year,
  required String genre,
}) {
  return _sortedDrilldownTracks(
    overview.tracks.where(
      (track) =>
          _releaseYearForTrack(track) == year && _genreName(track) == genre,
    ),
  );
}

List<LibraryTrack> _tracksByReleaseYearExcludingGenres(
  LibraryOverview overview, {
  required int year,
  required Set<String> excludedGenres,
}) {
  return _sortedDrilldownTracks(
    overview.tracks.where((track) {
      return _releaseYearForTrack(track) == year &&
          !excludedGenres.contains(_genreName(track));
    }),
  );
}

List<LibraryTrack> _tracksByDecade(LibraryOverview overview, int decade) {
  return _sortedDrilldownTracks(
    overview.tracks.where((track) {
      final year = _releaseYearForTrack(track);
      return year != null && year ~/ 10 * 10 == decade;
    }),
  );
}

List<LibraryTrack> _tracksByCloudStatus(
  Iterable<LibraryTrack> tracks, {
  required bool isCloud,
}) {
  return _sortedDrilldownTracks(
    tracks.where((track) => track.isCloudItem == isCloud),
  );
}

List<LibraryTrack> _recentlyPlayedTracks(
  Iterable<LibraryTrack> tracks,
  Duration window,
) {
  final threshold = DateTime.now().subtract(window);
  final recent = tracks
      .where((track) {
        final playedAt = track.lastPlayedAt;
        return playedAt != null && !playedAt.isBefore(threshold);
      })
      .toList(growable: false);
  recent.sort((a, b) => b.lastPlayedAt!.compareTo(a.lastPlayedAt!));
  return List.unmodifiable(recent);
}

List<LibraryTrack> _unplayedTracks(Iterable<LibraryTrack> tracks) {
  final unplayed = tracks.where((track) => track.playCount <= 0).toList();
  unplayed.sort(
    (a, b) =>
        _normalizeSearchText(a.title).compareTo(_normalizeSearchText(b.title)),
  );
  return List.unmodifiable(unplayed);
}

List<LibraryTrack> _aboveAveragePlayTracks(
  Iterable<LibraryTrack> tracks,
  double averagePlays,
) {
  if (averagePlays <= 0) {
    return const [];
  }
  return _sortedDrilldownTracks(
    tracks.where((track) => track.playCount >= averagePlays),
  );
}

List<LibraryTrack> _tracksByListeningTime(Iterable<LibraryTrack> tracks) {
  final sorted = tracks.toList(growable: false);
  sorted.sort((a, b) {
    final bySeconds = b.listeningSeconds.compareTo(a.listeningSeconds);
    if (bySeconds != 0) {
      return bySeconds;
    }
    final byPlays = b.playCount.compareTo(a.playCount);
    if (byPlays != 0) {
      return byPlays;
    }
    return _normalizeSearchText(a.title)
        .compareTo(_normalizeSearchText(b.title));
  });
  return List.unmodifiable(sorted);
}

int _playlistCountForTracks(Iterable<LibraryTrack> tracks) {
  final names = <String>{};
  for (final track in tracks) {
    names.addAll(track.playlistNames);
  }
  return names.length;
}

List<LibraryTrack> _sortedDrilldownTracks(Iterable<LibraryTrack> tracks) {
  final sorted = tracks.toList()
    ..sort((a, b) {
      final byPlays = b.playCount.compareTo(a.playCount);
      if (byPlays != 0) {
        return byPlays;
      }
      return a.title.compareTo(b.title);
    });
  return List.unmodifiable(sorted);
}

String _albumRankingTitle(LibraryTrack track) {
  return '${track.albumArtist ?? track.artist} - ${track.albumTitle}';
}

String _percentageDetail(BuildContext context, int value, int total) {
  if (total <= 0) {
    return _t(context, '0% of tracks', '曲の0%', zh: '0% 的歌曲', ko: '곡의 0%');
  }
  final percentage = (value / total * 100).toStringAsFixed(1);
  return _t(
    context,
    '$percentage% of tracks',
    '曲の$percentage%',
    zh: '$percentage% 的歌曲',
    ko: '곡의 $percentage%',
  );
}

List<_BreakdownValue> _rankingBreakdownRows(
  BuildContext context,
  LibraryOverview overview,
  List<RankingEntry> entries,
  Color baseColor,
) {
  final visible = entries.take(5).toList(growable: false);
  if (visible.isEmpty) {
    return const [];
  }

  final maxValue = visible
      .map((entry) => entry.playCount)
      .reduce((a, b) => a > b ? a : b);
  return visible.indexed
      .map(
        (indexed) => _BreakdownValue(
          label: indexed.$2.title,
          trailing: _playCountLabel(context, indexed.$2.playCount),
          ratio: maxValue == 0 ? 0 : indexed.$2.playCount / maxValue,
          color: Color.lerp(baseColor, Colors.white, indexed.$1 * 0.08)!,
          onTap: () {
            final tracks = _tracksByArtist(overview, indexed.$2.title);
            if (tracks.isEmpty) {
              return;
            }
            _showTrackGroupSheet(
              context,
              title: indexed.$2.title,
              subtitle: _t(context, 'Artist songs', 'アーティストの曲'),
              icon: Icons.person_pin_rounded,
              tracks: tracks,
              rankingScope: RankingScope.artists,
              rankingTitle: indexed.$2.title,
            );
          },
        ),
      )
      .toList(growable: false);
}

List<_LibraryGroupEntry> _genreBreakdownGroups(
  BuildContext context,
  List<LibraryTrack> tracks,
) {
  final groups = <String, _LibraryGroupAccumulator>{};
  for (final track in tracks) {
    final genre = track.genre;
    if (genre == null || genre.trim().isEmpty) {
      continue;
    }
    groups
        .putIfAbsent(
          genre,
          () => _LibraryGroupAccumulator(
            key: genre,
            title: genre,
            subtitle: _t(context, 'Genre', 'ジャンル'),
            icon: Icons.category_rounded,
          ),
        )
        .add(track);
  }

  return groups.values.map((group) => group.toEntry()).toList()..sort((a, b) {
    final byPlays = b.playCount.compareTo(a.playCount);
    if (byPlays != 0) {
      return byPlays;
    }
    return b.trackCount.compareTo(a.trackCount);
  });
}

List<_BreakdownValue> _genreBreakdownRows(
  BuildContext context,
  List<_LibraryGroupEntry> values,
  ThemeData theme,
) {
  final visible = values.take(5).toList(growable: false);
  if (visible.isEmpty) {
    return const [];
  }

  final maxValue = visible
      .map((entry) => entry.playCount == 0 ? entry.trackCount : entry.playCount)
      .reduce((a, b) => a > b ? a : b);
  return visible.indexed
      .map((indexed) {
        final value = indexed.$2.playCount == 0
            ? indexed.$2.trackCount
            : indexed.$2.playCount;
        return _BreakdownValue(
          label: indexed.$2.title,
          trailing: indexed.$2.playCount == 0
              ? _trackCountLabel(context, indexed.$2.trackCount)
              : _playCountLabel(context, indexed.$2.playCount),
          ratio: maxValue == 0 ? 0 : value / maxValue,
          color: Color.lerp(
            theme.colorScheme.secondary,
            Colors.white,
            indexed.$1 * 0.08,
          )!,
          onTap: () => _showTrackGroupSheet(
            context,
            title: indexed.$2.title,
            subtitle: _t(context, 'Genre songs', 'ジャンルの曲'),
            icon: Icons.category_rounded,
            tracks: indexed.$2.tracks,
          ),
        );
      })
      .toList(growable: false);
}

List<_BreakdownValue> _sourceBreakdownRows(
  BuildContext context,
  LibraryOverview overview,
  ThemeData theme,
) {
  final tracks = overview.tracks;
  if (tracks.isEmpty) {
    return const [];
  }

  final cloudCount = tracks.where((track) => track.isCloudItem).length;
  final localCount = tracks.length - cloudCount;
  final rows = [
    (_t(context, 'Local', 'ローカル'), localCount, theme.colorScheme.tertiary),
    (_t(context, 'Cloud', 'クラウド'), cloudCount, theme.colorScheme.primary),
  ].where((row) => row.$2 > 0).toList(growable: false);

  return rows
      .map((row) {
        final isCloud = row.$1 == _t(context, 'Cloud', 'クラウド');
        final sourceTracks = _tracksByCloudStatus(
          overview.tracks,
          isCloud: isCloud,
        );
        return _BreakdownValue(
          label: row.$1,
          trailing: _trackCountLabel(context, row.$2),
          ratio: row.$2 / tracks.length,
          color: row.$3,
          onTap: sourceTracks.isEmpty
              ? null
              : () => _showTrackGroupSheet(
                  context,
                  title: row.$1,
                  subtitle: isCloud
                      ? _t(context, 'Cloud library items', 'クラウド項目')
                      : _t(context, 'Local library items', 'ローカル項目'),
                  icon: isCloud ? Icons.cloud_rounded : Icons.storage_rounded,
                  tracks: sourceTracks,
                ),
        );
      })
      .toList(growable: false);
}

List<LibraryTrack> _libraryTracksForSort(
  LibraryOverview overview,
  List<LibraryTrack> tracks,
  _LibrarySortMode sort,
) {
  if (identical(tracks, overview.tracks)) {
    return switch (sort) {
      _LibrarySortMode.recent => overview.tracksByRecent,
      _LibrarySortMode.plays => overview.tracksByPlayCount,
      _LibrarySortMode.skips => overview.tracksBySkipCount,
      _LibrarySortMode.title => overview.tracksByTitle,
    };
  }
  return _sortLibraryTracks(tracks, sort);
}

List<LibraryTrack> _sortLibraryTracks(
  Iterable<LibraryTrack> tracks,
  _LibrarySortMode sort,
) {
  final sorted = tracks.toList(growable: false);
  sorted.sort((a, b) {
    final primary = switch (sort) {
      _LibrarySortMode.recent => _compareDateDesc(
        a.lastPlayedAt,
        b.lastPlayedAt,
      ),
      _LibrarySortMode.plays => b.playCount.compareTo(a.playCount),
      _LibrarySortMode.skips => b.skipCount.compareTo(a.skipCount),
      _LibrarySortMode.title => _normalizeSearchText(
        a.title,
      ).compareTo(_normalizeSearchText(b.title)),
    };
    if (primary != 0) {
      return primary;
    }
    final byTitle = _normalizeSearchText(a.title)
        .compareTo(_normalizeSearchText(b.title));
    if (byTitle != 0) {
      return byTitle;
    }
    return a.id.compareTo(b.id);
  });
  return sorted;
}

List<_LibraryGroupEntry> _libraryGroupsForMode(
  BuildContext context,
  _LibraryBrowseMode mode,
  List<LibraryTrack> tracks,
  _LibrarySortMode sort,
) {
  if (mode == _LibraryBrowseMode.songs) {
    return const [];
  }

  final groups = <String, _LibraryGroupAccumulator>{};
  for (final track in tracks) {
    switch (mode) {
      case _LibraryBrowseMode.songs:
        break;
      case _LibraryBrowseMode.artists:
        groups
            .putIfAbsent(
              track.artist,
              () => _LibraryGroupAccumulator(
                key: track.artist,
                title: track.artist,
                subtitle: _t(context, 'Artist', 'アーティスト'),
                icon: Icons.person_rounded,
                rankingScope: RankingScope.artists,
                rankingTitle: track.artist,
              ),
            )
            .add(track);
      case _LibraryBrowseMode.albums:
        final albumTitle = _albumRankingTitle(track);
        groups
            .putIfAbsent(
              albumTitle,
              () => _LibraryGroupAccumulator(
                key: albumTitle,
                title: track.albumTitle,
                subtitle: track.albumArtist ?? track.artist,
                icon: Icons.album_rounded,
                rankingScope: RankingScope.albums,
                rankingTitle: albumTitle,
              ),
            )
            .add(track);
      case _LibraryBrowseMode.genres:
        final genre = track.genre;
        if (genre == null || genre.trim().isEmpty) {
          break;
        }
        groups
            .putIfAbsent(
              genre,
              () => _LibraryGroupAccumulator(
                key: genre,
                title: genre,
                subtitle: _t(context, 'Genre', 'ジャンル'),
                icon: Icons.category_rounded,
              ),
            )
            .add(track);
      case _LibraryBrowseMode.playlists:
        for (final playlistName in track.playlistNames) {
          groups
              .putIfAbsent(
                playlistName,
                () => _LibraryGroupAccumulator(
                  key: playlistName,
                  title: playlistName,
                  subtitle: _t(context, 'Playlist', 'プレイリスト'),
                  icon: Icons.playlist_play_rounded,
                ),
              )
              .add(track);
        }
    }
  }

  final entries = groups.values.map((group) => group.toEntry()).toList();
  entries.sort((a, b) {
    final primary = switch (sort) {
      _LibrarySortMode.recent => _compareDateDesc(
        a.lastPlayedAt,
        b.lastPlayedAt,
      ),
      _LibrarySortMode.plays => b.playCount.compareTo(a.playCount),
      _LibrarySortMode.skips => b.skipCount.compareTo(a.skipCount),
      _LibrarySortMode.title => _normalizeSearchText(
        a.title,
      ).compareTo(_normalizeSearchText(b.title)),
    };
    if (primary != 0) {
      return primary;
    }
    return _normalizeSearchText(a.title)
        .compareTo(_normalizeSearchText(b.title));
  });
  return entries;
}

int _compareDateDesc(DateTime? a, DateTime? b) {
  if (a == null && b == null) {
    return 0;
  }
  if (a == null) {
    return 1;
  }
  if (b == null) {
    return -1;
  }
  return b.compareTo(a);
}

LibraryTrack? _latestPlayedTrack(List<LibraryTrack> tracks) {
  LibraryTrack? latest;
  for (final track in tracks) {
    final playedAt = track.lastPlayedAt;
    if (playedAt == null) {
      continue;
    }
    final current = latest?.lastPlayedAt;
    if (current == null || playedAt.isAfter(current)) {
      latest = track;
    }
  }
  return latest;
}

String _normalizeSearchText(String value) {
  return value.trim().toLowerCase();
}

List<_SnapshotTrendValue> _snapshotTrendValues(
  BuildContext context,
  SnapshotHistory history, {
  List<SupplementalListeningEvent> supplementalEvents = const [],
  List<ListeningEventRelocation> relocations = const [],
}) {
  final snapshots = history.snapshots;
  final dateFormat = DateFormat.Md(_localeName(context));
  final valuesByDay = <String, _SnapshotTrendValue>{};
  final start = snapshots.length < 2
      ? snapshots.length
      : _clampInt(snapshots.length - 8, 1, snapshots.length - 1);
  for (var index = start; index < snapshots.length; index++) {
    final delta = listeningActivityDelta(
      previous: snapshots[index - 1],
      current: snapshots[index],
    );
    if (delta == null) {
      continue;
    }
    valuesByDay[snapshotDateKey(
      snapshots[index].capturedAt,
    )] = _SnapshotTrendValue.fromDelta(
      label: dateFormat.format(snapshots[index].capturedAt),
      delta: delta,
    );
  }
  for (final relocation in relocations) {
    final sourceKey = snapshotDateKey(relocation.nativeCapturedAt);
    final source = valuesByDay[sourceKey];
    if (source == null || source.playDelta <= 0) continue;
    valuesByDay[sourceKey] = _SnapshotTrendValue(
      label: source.label,
      playDelta: source.playDelta - 1,
      skipDelta: source.skipDelta,
      possibleDelayedDuplicates: source.possibleDelayedDuplicates,
      uncertaintyAttributionChanged:
          source.possibleDelayedDuplicates > 0 ||
          source.uncertaintyAttributionChanged,
    );
    final eventDate = relocation.event.playedAt.toLocal();
    final eventKey = snapshotDateKey(eventDate);
    final target = valuesByDay[eventKey];
    valuesByDay[eventKey] = _SnapshotTrendValue(
      label: dateFormat.format(eventDate),
      playDelta: (target?.playDelta ?? 0) + 1,
      skipDelta: target?.skipDelta ?? 0,
      possibleDelayedDuplicates: target?.possibleDelayedDuplicates ?? 0,
      uncertaintyAttributionChanged:
          target?.uncertaintyAttributionChanged ?? false,
    );
  }
  for (final event in supplementalEvents) {
    final date = event.playedAt.toLocal();
    final key = snapshotDateKey(date);
    final current = valuesByDay[key];
    valuesByDay[key] = _SnapshotTrendValue(
      label: dateFormat.format(date),
      playDelta: (current?.playDelta ?? 0) + 1,
      skipDelta: current?.skipDelta ?? 0,
      possibleDelayedDuplicates: current?.possibleDelayedDuplicates ?? 0,
      uncertaintyAttributionChanged:
          current?.uncertaintyAttributionChanged ?? false,
    );
  }
  final values = valuesByDay.entries.toList()
    ..sort((a, b) => a.key.compareTo(b.key));
  final recent = values.reversed.take(8).toList().reversed;
  return List.unmodifiable(recent.map((entry) => entry.value));
}

class _SnapshotTrendValue {
  const _SnapshotTrendValue({
    required this.label,
    required this.playDelta,
    required this.skipDelta,
    this.possibleDelayedDuplicates = 0,
    this.uncertaintyAttributionChanged = false,
  });

  final bool uncertaintyAttributionChanged;
  final String label;
  final int playDelta;
  final int skipDelta;
  final int possibleDelayedDuplicates;

  factory _SnapshotTrendValue.fromDelta({
    required String label,
    required SnapshotDelta delta,
  }) {
    return _SnapshotTrendValue(
      label: label,
      playDelta: delta.totalPlayDelta,
      skipDelta: delta.totalSkipDelta,
      possibleDelayedDuplicates: delta.possibleDelayedDuplicatePlayCount,
    );
  }
}

List<_SmartListDefinition> _smartListsFor(
  BuildContext context,
  LibraryOverview overview,
) {
  final now = overview.generatedAt;
  final averagePlays = overview.totalTracks == 0
      ? 0
      : (overview.totalPlayCount / overview.totalTracks).ceil();
  final favoriteThreshold = averagePlays < 5 ? 5 : averagePlays;
  final sleepingFavorites =
      overview.tracks
          .where((track) {
            final lastPlayedAt = track.lastPlayedAt;
            if (lastPlayedAt == null) {
              return false;
            }
            return track.playCount >= favoriteThreshold &&
                now.difference(lastPlayedAt).inDays >= 30;
          })
          .toList(growable: false)
        ..sort((a, b) => b.playCount.compareTo(a.playCount));

  final highSkipRate =
      overview.tracks
          .where((track) {
            final interactions = track.playCount + track.skipCount;
            if (interactions < 4) {
              return false;
            }
            return track.skipCount / interactions >= 0.2;
          })
          .toList(growable: false)
        ..sort(_compareSkipPressureDesc);

  final underplayed =
      overview.tracks
          .where((track) => track.playCount <= 1)
          .toList(growable: false)
        ..sort(
          (a, b) =>
              _normalizeSearchText(a.title)
                  .compareTo(_normalizeSearchText(b.title)),
        );

  final notInPlaylists =
      overview.tracks
          .where((track) => track.playlistNames.isEmpty)
          .toList(growable: false)
        ..sort((a, b) => b.playCount.compareTo(a.playCount));

  return [
    _SmartListDefinition(
      icon: Icons.nights_stay_outlined,
      title: _t(context, 'Sleeping favorites', '眠っているお気に入り'),
      subtitle: _t(
        context,
        'Often played, not heard in 30+ days',
        'よく聴いたまま30日以上再生していない曲',
      ),
      emptyLabel: _t(context, 'No dormant favorites', '該当する曲はありません'),
      tracks: sleepingFavorites,
    ),
    _SmartListDefinition(
      icon: Icons.trending_down_rounded,
      title: _t(context, 'High skip rate', 'スキップ率が高い曲'),
      subtitle: _t(
        context,
        'Songs with repeated skips versus plays',
        '再生に対してスキップが目立つ曲',
      ),
      emptyLabel: _t(context, 'No high-skip songs', '該当する曲はありません'),
      tracks: highSkipRate,
    ),
    _SmartListDefinition(
      icon: Icons.radio_button_unchecked_rounded,
      title: _t(context, 'Underplayed', '未再生・低再生'),
      subtitle: _t(context, 'Songs with one play or less', '再生回数が1回以下の曲'),
      emptyLabel: _t(context, 'No underplayed songs', '該当する曲はありません'),
      tracks: underplayed,
    ),
    _SmartListDefinition(
      icon: Icons.playlist_remove_rounded,
      title: _t(context, 'Not in playlists', 'プレイリスト未所属'),
      subtitle: _t(
        context,
        'Songs without returned playlist membership',
        '取得できたプレイリストに含まれていない曲',
      ),
      emptyLabel: _t(context, 'All songs are in playlists', '該当する曲はありません'),
      tracks: notInPlaylists,
    ),
  ];
}

int _compareSkipPressureDesc(LibraryTrack a, LibraryTrack b) {
  final aInteractions = a.playCount + a.skipCount;
  final bInteractions = b.playCount + b.skipCount;
  final aRate = aInteractions == 0 ? 0.0 : a.skipCount / aInteractions;
  final bRate = bInteractions == 0 ? 0.0 : b.skipCount / bInteractions;
  final byRate = bRate.compareTo(aRate);
  if (byRate != 0) {
    return byRate;
  }
  final bySkips = b.skipCount.compareTo(a.skipCount);
  if (bySkips != 0) {
    return bySkips;
  }
  return _normalizeSearchText(a.title).compareTo(_normalizeSearchText(b.title));
}

class _SmartListDefinition {
  const _SmartListDefinition({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.emptyLabel,
    required this.tracks,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String emptyLabel;
  final List<LibraryTrack> tracks;
}

class _OverviewInsightValue {
  const _OverviewInsightValue({
    required this.icon,
    required this.label,
    required this.value,
    required this.detail,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String detail;
  final VoidCallback? onTap;
}

class _BreakdownValue {
  const _BreakdownValue({
    required this.label,
    required this.trailing,
    required this.ratio,
    required this.color,
    this.onTap,
  });

  final String label;
  final String trailing;
  final double ratio;
  final Color color;
  final VoidCallback? onTap;
}

class _LibraryGroupEntry {
  const _LibraryGroupEntry({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.tracks,
    required this.playCount,
    required this.skipCount,
    required this.listeningSeconds,
    required this.lastPlayedAt,
    required this.representativeTrack,
    this.rankingScope,
    this.rankingTitle,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final List<LibraryTrack> tracks;
  final int playCount;
  final int skipCount;
  final int listeningSeconds;
  final DateTime? lastPlayedAt;
  final LibraryTrack? representativeTrack;
  final RankingScope? rankingScope;
  final String? rankingTitle;

  int get trackCount => tracks.length;
}

String? _webSearchQueryForLibraryGroup(_LibraryGroupEntry group) {
  return switch (group.rankingScope) {
    RankingScope.artists => _artistWebSearchQuery(
      group.rankingTitle ?? group.title,
    ),
    RankingScope.albums =>
      group.representativeTrack == null
          ? _joinSearchTerms([group.title, group.subtitle])
          : _albumWebSearchQuery(group.representativeTrack!),
    _ => null,
  };
}

class _LibraryGroupAccumulator {
  _LibraryGroupAccumulator({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.icon,
    this.rankingScope,
    this.rankingTitle,
  });

  final String key;
  final String title;
  final String subtitle;
  final IconData icon;
  final RankingScope? rankingScope;
  final String? rankingTitle;
  final List<LibraryTrack> tracks = [];

  void add(LibraryTrack track) {
    tracks.add(track);
  }

  _LibraryGroupEntry toEntry() {
    final sortedTracks = _sortLibraryTracks(tracks, _LibrarySortMode.plays);
    final playCount = tracks.fold<int>(
      0,
      (total, track) => total + track.playCount,
    );
    final skipCount = tracks.fold<int>(
      0,
      (total, track) => total + track.skipCount,
    );
    final listeningSeconds = tracks.fold<int>(
      0,
      (total, track) => total + track.listeningSeconds,
    );
    DateTime? lastPlayedAt;
    for (final track in tracks) {
      final playedAt = track.lastPlayedAt;
      if (playedAt != null &&
          (lastPlayedAt == null || playedAt.isAfter(lastPlayedAt))) {
        lastPlayedAt = playedAt;
      }
    }

    return _LibraryGroupEntry(
      title: title,
      subtitle: subtitle,
      icon: icon,
      tracks: List.unmodifiable(sortedTracks),
      playCount: playCount,
      skipCount: skipCount,
      listeningSeconds: listeningSeconds,
      lastPlayedAt: lastPlayedAt,
      representativeTrack: sortedTracks.isEmpty ? null : sortedTracks.first,
      rankingScope: rankingScope,
      rankingTitle: rankingTitle,
    );
  }
}

class _SummaryValue {
  const _SummaryValue({
    required this.icon,
    required this.label,
    required this.value,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;
}

class _ReleaseYearBucket {
  const _ReleaseYearBucket({
    required this.year,
    required this.trackCount,
    required this.playCount,
  });

  final int year;
  final int trackCount;
  final int playCount;

  double get averagePlays => trackCount == 0 ? 0 : playCount / trackCount;
}

class _ReleaseYearAccumulator {
  _ReleaseYearAccumulator(this.year);

  final int year;
  int trackCount = 0;
  int playCount = 0;

  void add(LibraryTrack track) {
    trackCount += 1;
    playCount += track.playCount;
  }

  _ReleaseYearBucket toBucket() {
    return _ReleaseYearBucket(
      year: year,
      trackCount: trackCount,
      playCount: playCount,
    );
  }
}

class _ActivityHeatmapDay {
  const _ActivityHeatmapDay({
    required this.date,
    required this.playCount,
    this.trackDeltas = const [],
    this.hasRecord = false,
    this.estimated = false,
    this.observationPlayCount = 0,
    this.possibleDelayedDuplicates = 0,
  });

  final int possibleDelayedDuplicates;
  final DateTime date;
  final int playCount;
  final List<TrackCounterDelta> trackDeltas;
  final bool hasRecord;
  final bool estimated;

  /// Supplemental minimums recorded on this day, whose playback date is unknown.
  final int observationPlayCount;
}

class _ActivityCalendarEntry {
  const _ActivityCalendarEntry({
    required this.track,
    required this.label,
    required this.playCount,
  });

  final TrackCounterDelta track;
  final String label;
  final int playCount;
}

/// What a listening calendar day is ranked by; each shows the cover of the
/// most-played song within the winning group.
enum _ActivityCalendarMode { song, album, artist }

_ActivityCalendarEntry? _activityCalendarEntry(
  _ActivityHeatmapDay day, {
  required _ActivityCalendarMode mode,
  LibraryOverview? overview,
}) {
  if (!day.hasRecord) return null;
  // Already merged per track and sorted by _activityHeatmapDays.
  final tracks = day.trackDeltas;
  if (tracks.isEmpty) return null;
  if (mode == _ActivityCalendarMode.song) {
    final track = tracks.first;
    return _ActivityCalendarEntry(
      track: track,
      label: track.title,
      playCount: track.playDelta,
    );
  }

  String normalize(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
  // Prefer the album artist recorded with the historical snapshot. Older
  // snapshots may omit it, so fall back to today's library metadata.
  String albumArtist(TrackCounterDelta track) {
    final recordedName = track.albumArtist?.trim();
    if (recordedName != null && recordedName.isNotEmpty) return recordedName;
    final libraryTrack = overview == null
        ? null
        : _libraryTracksForDelta(overview, track).firstOrNull;
    final name = libraryTrack?.albumArtist?.trim();
    return name == null || name.isEmpty ? track.artist : name;
  }

  // Aggregate before choosing a winner: a group's many less-played songs can
  // exceed the group of the most-played individual track.
  final groups = <String, List<TrackCounterDelta>>{};
  for (final track in tracks) {
    final key = mode == _ActivityCalendarMode.artist
        ? normalize(track.artist)
        : '${normalize(track.albumTitle)}\u{1f}${normalize(albumArtist(track))}';
    groups.putIfAbsent(key, () => []).add(track);
  }
  final entries =
      groups.values.map((songs) {
        final representative = songs.first;
        return _ActivityCalendarEntry(
          track: representative,
          label: mode == _ActivityCalendarMode.artist
              ? representative.artist
              : representative.albumTitle,
          playCount: songs.fold<int>(0, (sum, song) => sum + song.playDelta),
        );
      }).toList()..sort((a, b) {
        final byPlays = b.playCount.compareTo(a.playCount);
        if (byPlays != 0) return byPlays;
        final byName = a.label.toLowerCase().compareTo(b.label.toLowerCase());
        return byName != 0 ? byName : a.track.id.compareTo(b.track.id);
      });
  return entries.first;
}

class _ActivityHeatmapSummary {
  const _ActivityHeatmapSummary({
    required this.activeDays,
    required this.currentStreak,
    required this.longestStreak,
    required this.peakDay,
    required this.bestWeekday,
  });

  final int activeDays;
  final int currentStreak;
  final int longestStreak;
  final _ActivityHeatmapDay? peakDay;
  final int? bestWeekday;
}

class _WeekdayActivityValue {
  const _WeekdayActivityValue({
    required this.weekday,
    required this.playCount,
    required this.activeDays,
  });

  final int weekday;
  final int playCount;
  final int activeDays;
}

class _GenreYearStack {
  const _GenreYearStack({
    required this.year,
    required this.segments,
    required this.playCount,
  });

  final int year;
  final List<_GenreStackSegment> segments;
  final int playCount;
}

class _GenreStackSegment {
  const _GenreStackSegment({required this.genre, required this.playCount});

  final String genre;
  final int playCount;
}

class _DecadePlayBucket {
  const _DecadePlayBucket({
    required this.decade,
    required this.label,
    required this.trackCount,
    required this.playCount,
  });

  final int decade;
  final String label;
  final int trackCount;
  final int playCount;
}

class _GroupSummaryValue {
  const _GroupSummaryValue({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;
}

const _fallbackAppVersionLabel = '1.0.1+2';

String _hoursLabel(int listeningSeconds) {
  final hours = listeningSeconds / 3600;
  if (hours >= 100) {
    return NumberFormat.decimalPattern().format(hours.round());
  }
  return hours.toStringAsFixed(1);
}

String _durationLabel(Duration duration) {
  final minutes = duration.inMinutes.remainder(60).toString();
  final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (duration.inHours > 0) {
    return '${duration.inHours}:$minutes:$seconds';
  }
  return '$minutes:$seconds';
}

String _playedAtLabel(BuildContext context, DateTime? dateTime) {
  if (dateTime == null) {
    return _t(context, 'None', 'なし');
  }
  return _dateTimeFormat(context).format(dateTime);
}

String _shortPlayedAtLabel(
  BuildContext context,
  DateTime? dateTime, {
  bool isObservation = false,
}) {
  if (dateTime == null) {
    return _t(context, 'None', 'なし');
  }
  dateTime = dateTime.toLocal();
  if (isObservation) {
    final date = DateFormat('M/d').format(dateTime);
    return _t(
      context,
      '$date Observed',
      '$date 記録確認',
      zh: '$date 记录确认',
      ko: '$date 기록 확인',
    );
  }
  final now = DateTime.now();
  if (dateTime.year == now.year &&
      dateTime.month == now.month &&
      dateTime.day == now.day) {
    return _t(
      context,
      'Today ${DateFormat('HH:mm').format(dateTime)}',
      '今日 ${DateFormat('HH:mm').format(dateTime)}',
      zh: '今天 ${DateFormat('HH:mm').format(dateTime)}',
      ko: '오늘 ${DateFormat('HH:mm').format(dateTime)}',
    );
  }
  return DateFormat('M/d').format(dateTime);
}

List<_ReleaseYearBucket> _releaseYearBuckets(List<LibraryTrack> tracks) {
  final buckets = <int, _ReleaseYearAccumulator>{};
  for (final track in tracks) {
    final year = _releaseYearForTrack(track);
    if (year == null) {
      continue;
    }
    buckets.putIfAbsent(year, () => _ReleaseYearAccumulator(year)).add(track);
  }

  final values = buckets.values.map((bucket) => bucket.toBucket()).toList()
    ..sort((a, b) => a.year.compareTo(b.year));
  return List.unmodifiable(values);
}

List<_GenreYearStack> _genreYearStacks(List<LibraryTrack> tracks) {
  final genreTotals = <String, int>{};
  final yearGenreTotals = <int, Map<String, int>>{};
  for (final track in tracks) {
    final year = _releaseYearForTrack(track);
    if (year == null) {
      continue;
    }
    final genre = _genreName(track);
    genreTotals[genre] = (genreTotals[genre] ?? 0) + track.playCount;
    final byGenre = yearGenreTotals.putIfAbsent(year, () => <String, int>{});
    byGenre[genre] = (byGenre[genre] ?? 0) + track.playCount;
  }

  if (yearGenreTotals.isEmpty) {
    return const [];
  }

  final topGenres = genreTotals.entries.toList()
    ..sort((a, b) {
      final byPlays = b.value.compareTo(a.value);
      if (byPlays != 0) {
        return byPlays;
      }
      return a.key.compareTo(b.key);
    });
  final allowedGenres = topGenres.take(4).map((entry) => entry.key).toSet();
  const otherGenre = 'Other';

  final stacks = yearGenreTotals.entries.map((entry) {
    final segmentsByGenre = <String, int>{};
    for (final genreEntry in entry.value.entries) {
      final genre = allowedGenres.contains(genreEntry.key)
          ? genreEntry.key
          : otherGenre;
      segmentsByGenre[genre] = (segmentsByGenre[genre] ?? 0) + genreEntry.value;
    }
    final segments =
        segmentsByGenre.entries
            .map(
              (segment) => _GenreStackSegment(
                genre: segment.key,
                playCount: segment.value,
              ),
            )
            .toList()
          ..sort((a, b) {
            final aIndex = _genreSortIndex(a.genre, allowedGenres);
            final bIndex = _genreSortIndex(b.genre, allowedGenres);
            final byIndex = aIndex.compareTo(bIndex);
            if (byIndex != 0) {
              return byIndex;
            }
            return b.playCount.compareTo(a.playCount);
          });
    final total = segments.fold<int>(
      0,
      (sum, segment) => sum + segment.playCount,
    );
    return _GenreYearStack(
      year: entry.key,
      segments: List.unmodifiable(segments),
      playCount: total,
    );
  }).toList()..sort((a, b) => a.year.compareTo(b.year));

  return List.unmodifiable(stacks);
}

List<String> _genreLegendItems(List<_GenreYearStack> stacks) {
  final genres = <String>[];
  for (final stack in stacks) {
    for (final segment in stack.segments) {
      if (!genres.contains(segment.genre)) {
        genres.add(segment.genre);
      }
    }
  }
  genres.sort((a, b) {
    if (a == 'Other') {
      return 1;
    }
    if (b == 'Other') {
      return -1;
    }
    return a.compareTo(b);
  });
  return List.unmodifiable(genres);
}

int _genreSortIndex(String genre, Set<String> allowedGenres) {
  final ordered = allowedGenres.toList()..sort();
  final index = ordered.indexOf(genre);
  return index < 0 ? ordered.length + 1 : index;
}

List<_DecadePlayBucket> _decadePlayBuckets(List<LibraryTrack> tracks) {
  final byDecade = <int, ({int trackCount, int playCount})>{};
  for (final track in tracks) {
    final year = _releaseYearForTrack(track);
    if (year == null) {
      continue;
    }
    final decade = year ~/ 10 * 10;
    final current = byDecade[decade] ?? (trackCount: 0, playCount: 0);
    byDecade[decade] = (
      trackCount: current.trackCount + 1,
      playCount: current.playCount + track.playCount,
    );
  }

  final buckets =
      byDecade.entries
          .map(
            (entry) => _DecadePlayBucket(
              decade: entry.key,
              label: '${entry.key}s',
              trackCount: entry.value.trackCount,
              playCount: entry.value.playCount,
            ),
          )
          .toList()
        ..sort((a, b) => a.label.compareTo(b.label));
  return List.unmodifiable(buckets);
}

int? _releaseYearForTrack(LibraryTrack track) {
  final year = track.releaseDate?.toLocal().year;
  final currentYear = DateTime.now().year + 1;
  if (year == null || year < 1900 || year > currentYear) {
    return null;
  }
  return year;
}

String _genreName(LibraryTrack track) {
  final genre = track.genre?.trim();
  return genre == null || genre.isEmpty ? 'Unknown' : genre;
}

List<Color> _analysisPalette(ThemeData theme) {
  return [
    theme.colorScheme.primary,
    theme.colorScheme.secondary,
    theme.colorScheme.tertiary,
    Color.lerp(theme.colorScheme.primary, theme.colorScheme.secondary, 0.5)!,
    Color.lerp(theme.colorScheme.secondary, theme.colorScheme.tertiary, 0.55)!,
  ];
}

List<_ActivityHeatmapDay> _activityHeatmapDays({
  required LibraryOverview overview,
  required SnapshotHistory history,
  List<SupplementalListeningEvent> supplementalEvents = const [],
  List<ListeningEventRelocation> relocations = const [],
}) {
  final today = _localDateOnly(DateTime.now());
  final rawStart = DateTime(today.year, today.month, today.day - 83);
  final start = _mondayOfWeek(rawStart);
  final valuesByDay = <String, int>{};
  final observationValuesByDay = <String, int>{};
  final possibleDuplicatesByDay = <String, int>{};
  final trackDeltasByDay = <String, List<TrackCounterDelta>>{};

  if (history.snapshots.length >= 2) {
    for (var index = 1; index < history.snapshots.length; index++) {
      // Days before the heatmap are never shown; skip comparing them.
      if (_localDateOnly(history.snapshots[index].capturedAt).isBefore(start)) {
        continue;
      }
      final delta = listeningActivityDelta(
        previous: history.snapshots[index - 1],
        current: history.snapshots[index],
      );
      if (delta == null || delta.observedDays != 1) {
        continue;
      }
      final key = snapshotDateKey(delta.current.capturedAt);
      valuesByDay[key] = (valuesByDay[key] ?? 0) + delta.totalPlayDelta;
      possibleDuplicatesByDay[key] =
          (possibleDuplicatesByDay[key] ?? 0) +
          delta.possibleDelayedDuplicatePlayCount;
      if (delta.trackDeltas.isNotEmpty) {
        trackDeltasByDay
            .putIfAbsent(key, () => <TrackCounterDelta>[])
            .addAll(delta.trackDeltas);
      }
    }
  } else if (overview.isDemo) {
    for (final track in overview.tracks) {
      final playedAt = track.lastPlayedAt;
      if (playedAt == null) {
        continue;
      }
      final day = _localDateOnly(playedAt);
      if (day.isBefore(start) || day.isAfter(today)) {
        continue;
      }
      final estimatedPlays = math.max(1, (track.playCount / 16).round());
      final key = snapshotDateKey(day);
      valuesByDay[key] = (valuesByDay[key] ?? 0) + estimatedPlays;
      trackDeltasByDay
          .putIfAbsent(key, () => <TrackCounterDelta>[])
          .add(
            TrackCounterDelta(
              id: track.id,
              title: track.title,
              artist: track.artist,
              albumTitle: track.albumTitle,
              albumArtist: track.albumArtist,
              playDelta: estimatedPlays,
              skipDelta: 0,
              listeningSecondsDelta: track.duration.inSeconds * estimatedPlays,
            ),
          );
    }
  }

  for (final relocation in relocations) {
    final sourceKey = snapshotDateKey(relocation.nativeCapturedAt);
    final nativeTrackDeltas = trackDeltasByDay[sourceKey];
    if (nativeTrackDeltas == null) continue;
    final index = nativeTrackDeltas.indexWhere(
      (delta) => delta.id == relocation.nativeTrackId && delta.playDelta > 0,
    );
    if (index < 0) continue;
    final delta = nativeTrackDeltas[index];
    valuesByDay[sourceKey] = math.max(0, (valuesByDay[sourceKey] ?? 0) - 1);
    nativeTrackDeltas[index] = TrackCounterDelta(
      id: delta.id,
      title: delta.title,
      artist: delta.artist,
      albumTitle: delta.albumTitle,
      albumArtist: delta.albumArtist,
      playDelta: delta.playDelta - 1,
      skipDelta: delta.skipDelta,
      listeningSecondsDelta: delta.listeningSecondsDelta,
    );
    final eventKey = snapshotDateKey(relocation.event.playedAt.toLocal());
    valuesByDay[eventKey] = (valuesByDay[eventKey] ?? 0) + 1;
    trackDeltasByDay
        .putIfAbsent(eventKey, () => <TrackCounterDelta>[])
        .add(
          TrackCounterDelta(
            id: relocation.event.track.id,
            title: relocation.event.track.title,
            artist: relocation.event.track.artist,
            albumTitle: relocation.event.track.albumTitle,
            albumArtist: relocation.event.track.albumArtist,
            playDelta: 1,
            skipDelta: 0,
            listeningSecondsDelta: 0,
          ),
        );
  }

  // Supplemental events never enter native snapshots. Observation events
  // contribute a confirmed minimum on the observation date, not an exact
  // playback date.
  for (final event in supplementalEvents) {
    final key = snapshotDateKey(event.playedAt.toLocal());
    valuesByDay[key] = (valuesByDay[key] ?? 0) + 1;
    if (event.isObservation) {
      observationValuesByDay[key] = (observationValuesByDay[key] ?? 0) + 1;
    }
    trackDeltasByDay
        .putIfAbsent(key, () => <TrackCounterDelta>[])
        .add(
          TrackCounterDelta(
            id: event.track.id,
            title: event.track.title,
            artist: event.track.artist,
            albumTitle: event.track.albumTitle,
            albumArtist: event.track.albumArtist,
            playDelta: 1,
            skipDelta: 0,
            listeningSecondsDelta: 0,
          ),
        );
  }
  final days = <_ActivityHeatmapDay>[];
  for (
    var day = start;
    !day.isAfter(today);
    day = DateTime(day.year, day.month, day.day + 1)
  ) {
    final key = snapshotDateKey(day);
    final trackDeltas = trackDeltasByDay[key] ?? const <TrackCounterDelta>[];
    days.add(
      _ActivityHeatmapDay(
        date: day,
        playCount: valuesByDay[key] ?? 0,
        trackDeltas: _mergedActivityTrackDeltas(trackDeltas),
        hasRecord: valuesByDay.containsKey(key),
        estimated: overview.isDemo && history.snapshots.length < 2,
        observationPlayCount: observationValuesByDay[key] ?? 0,
        possibleDelayedDuplicates: possibleDuplicatesByDay[key] ?? 0,
      ),
    );
  }
  return List.unmodifiable(days);
}

List<TrackCounterDelta> _mergedActivityTrackDeltas(
  Iterable<TrackCounterDelta> deltas,
) {
  final byId = <String, TrackCounterDelta>{};
  for (final delta in deltas) {
    if (delta.playDelta <= 0) continue;
    final previous = byId[delta.id];
    byId[delta.id] = previous == null ? delta : previous.merge(delta);
  }
  final sorted = byId.values.toList(growable: false)
    ..sort((a, b) {
      final byPlays = b.playDelta.compareTo(a.playDelta);
      if (byPlays != 0) {
        return byPlays;
      }
      final bySeconds = b.listeningSecondsDelta.compareTo(
        a.listeningSecondsDelta,
      );
      if (bySeconds != 0) {
        return bySeconds;
      }
      final byTitle = a.title.compareTo(b.title);
      return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
    });
  return List.unmodifiable(sorted);
}

_ActivityHeatmapSummary _activityHeatmapSummary(
  List<_ActivityHeatmapDay> days,
) {
  var activeDays = 0;
  var currentRun = 0;
  var longestStreak = 0;
  _ActivityHeatmapDay? peakDay;

  for (final day in days) {
    if (day.playCount > 0) {
      activeDays += 1;
      currentRun += 1;
      longestStreak = math.max(longestStreak, currentRun);
      if (peakDay == null || day.playCount > peakDay.playCount) {
        peakDay = day;
      }
    } else {
      currentRun = 0;
    }
  }

  var currentStreak = 0;
  for (final day in days.reversed) {
    if (day.playCount <= 0) {
      break;
    }
    currentStreak += 1;
  }

  final weekdays = _weekdayActivityValues(days);
  _WeekdayActivityValue? bestWeekday;
  for (final weekday in weekdays) {
    if (weekday.playCount <= 0) {
      continue;
    }
    if (bestWeekday == null || weekday.playCount > bestWeekday.playCount) {
      bestWeekday = weekday;
    }
  }

  return _ActivityHeatmapSummary(
    activeDays: activeDays,
    currentStreak: currentStreak,
    longestStreak: longestStreak,
    peakDay: peakDay,
    bestWeekday: bestWeekday?.weekday,
  );
}

List<_WeekdayActivityValue> _weekdayActivityValues(
  List<_ActivityHeatmapDay> days,
) {
  final plays = List<int>.filled(8, 0);
  final activeDays = List<int>.filled(8, 0);
  for (final day in days) {
    final weekday = day.date.weekday;
    plays[weekday] += day.playCount;
    if (day.playCount > 0) {
      activeDays[weekday] += 1;
    }
  }
  return List.unmodifiable(
    List.generate(
      7,
      (index) => _WeekdayActivityValue(
        weekday: index + 1,
        playCount: plays[index + 1],
        activeDays: activeDays[index + 1],
      ),
    ),
  );
}

_ActivityHeatmapDay? _validSelectedActivityDay(
  List<_ActivityHeatmapDay> days,
  _ActivityHeatmapDay? selectedDay,
) {
  if (selectedDay == null) {
    return null;
  }
  for (final day in days) {
    if (_sameActivityDate(day, selectedDay)) {
      return day;
    }
  }
  return null;
}

_ActivityHeatmapDay? _defaultSelectedActivityDay(
  List<_ActivityHeatmapDay> days,
) {
  if (days.isEmpty) {
    return null;
  }

  final today = _localDateOnly(DateTime.now());
  for (final day in days.reversed) {
    if (_sameLocalDate(day.date, today) && day.playCount > 0) {
      return day;
    }
  }

  for (final day in days.reversed) {
    if (day.playCount > 0) {
      return day;
    }
  }

  return days.last;
}

bool _sameActivityDate(
  _ActivityHeatmapDay? first,
  _ActivityHeatmapDay? second,
) {
  if (first == null || second == null) {
    return false;
  }
  return _sameLocalDate(first.date, second.date);
}

bool _sameLocalDate(DateTime first, DateTime second) {
  return snapshotDateKey(first) == snapshotDateKey(second);
}

String _activityHeatmapViewLabel(
  BuildContext context,
  _ActivityHeatmapView view,
) {
  return switch (view) {
    _ActivityHeatmapView.calendar => _t(context, 'Calendar', 'カレンダー'),
    _ActivityHeatmapView.weekdays => _t(context, 'Weekdays', '曜日'),
    _ActivityHeatmapView.highlights => _t(context, 'Highlights', 'ハイライト'),
  };
}

String _weekdayLabel(BuildContext context, int weekday) {
  final monday = DateTime(2026, 1, 5);
  final date = monday.add(Duration(days: weekday - 1));
  return DateFormat.E(_localeName(context)).format(date);
}

String _weekdayShortLabel(BuildContext context, int weekday) {
  final label = _weekdayLabel(context, weekday);
  final locale = _localeName(context);
  if (locale.startsWith('ja')) {
    return label.replaceAll('曜', '');
  }
  return label.length <= 2 ? label : label.substring(0, 2);
}

bool _isWeekend(int weekday) {
  return weekday == DateTime.saturday || weekday == DateTime.sunday;
}

DateTime _localDateOnly(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day);
}

DateTime _mondayOfWeek(DateTime date) {
  final localDay = _localDateOnly(date);
  return localDay.subtract(Duration(days: localDay.weekday - DateTime.monday));
}

List<_TrackTrendValue> _trackTrendValues({
  required BuildContext context,
  required String trackId,
  required SnapshotHistory history,
  DailyLibrarySnapshot? provisionalCurrentSnapshot,
  required TrendRange range,
  required Map<DailyLibrarySnapshot, TrackCounterSnapshot?> trackCounters,
}) {
  final buckets = _trackTrendBuckets(context, range);
  final values = List<int>.filled(buckets.length, 0);
  final snapshots = _snapshotsWithProvisionalCurrent(
    history,
    provisionalCurrentSnapshot,
  );

  if (snapshots.length >= 2) {
    for (var index = 1; index < snapshots.length; index++) {
      final current = snapshots[index];
      final currentDay = _localDateOnly(current.capturedAt);
      final bucketIndex = buckets.indexWhere(
        (bucket) => bucket.contains(currentDay),
      );
      if (bucketIndex < 0) {
        continue;
      }

      values[bucketIndex] += _trackPlayDeltaBetween(
        previous: snapshots[index - 1],
        current: current,
        trackId: trackId,
        trackCounters: trackCounters,
        bucket: buckets[bucketIndex],
        allowRecentFallback:
            provisionalCurrentSnapshot != null &&
            current.dateKey == provisionalCurrentSnapshot.dateKey,
      );
    }
  }

  _applyProvisionalRecentPlayFallback(
    values: values,
    buckets: buckets,
    provisionalCurrentSnapshot: provisionalCurrentSnapshot,
    trackId: trackId,
    trackCounters: trackCounters,
  );

  return [
    for (final indexed in buckets.indexed)
      _TrackTrendValue(label: indexed.$2.label, playDelta: values[indexed.$1]),
  ];
}

List<DailyLibrarySnapshot> _snapshotsWithProvisionalCurrent(
  SnapshotHistory history,
  DailyLibrarySnapshot? provisionalCurrentSnapshot,
) {
  final provisionalDateKey = provisionalCurrentSnapshot?.dateKey;
  final snapshots = <DailyLibrarySnapshot>[
    for (final snapshot in history.snapshots)
      if (snapshot.dateKey != provisionalDateKey) snapshot,
    ?provisionalCurrentSnapshot,
  ]..sort((a, b) => a.dateKey.compareTo(b.dateKey));
  return List.unmodifiable(snapshots);
}

List<_TrackTrendBucket> _trackTrendBuckets(
  BuildContext context,
  TrendRange range,
) {
  final today = _localDateOnly(DateTime.now());
  return switch (range) {
    TrendRange.week => [
      for (var offset = 6; offset >= 0; offset--)
        _TrackTrendBucket(
          start: today.subtract(Duration(days: offset)),
          end: today.subtract(Duration(days: offset)),
          label: _weekdayShortLabel(
            context,
            today.subtract(Duration(days: offset)).weekday,
          ),
        ),
    ],
    TrendRange.month => [
      for (var offset = 3; offset >= 0; offset--)
        _TrackTrendBucket(
          start: today.subtract(Duration(days: offset * 7 + 6)),
          end: today.subtract(Duration(days: offset * 7)),
          label: offset == 0
              ? _t(context, 'This week', '今週')
              : _t(
                  context,
                  '${offset + 1}w',
                  '${offset + 1}週',
                  zh: '${offset + 1}周',
                  ko: '${offset + 1}주',
                ),
        ),
    ],
    TrendRange.year => [
      for (var offset = 11; offset >= 0; offset--)
        _monthTrendBucket(
          context: context,
          monthStart: DateTime(today.year, today.month - offset),
          isCurrentMonth: offset == 0,
          today: today,
        ),
    ],
  };
}

_TrackTrendBucket _monthTrendBucket({
  required BuildContext context,
  required DateTime monthStart,
  required bool isCurrentMonth,
  required DateTime today,
}) {
  final end = isCurrentMonth
      ? today
      : DateTime(monthStart.year, monthStart.month + 1, 0);
  final label = isCurrentMonth
      ? _t(context, 'This month', '今月')
      : DateFormat.MMM(_localeName(context)).format(monthStart);
  return _TrackTrendBucket(start: monthStart, end: end, label: label);
}

int _trackPlayDeltaBetween({
  required DailyLibrarySnapshot previous,
  required DailyLibrarySnapshot current,
  required String trackId,
  required _TrackTrendBucket bucket,
  required bool allowRecentFallback,
  required Map<DailyLibrarySnapshot, TrackCounterSnapshot?> trackCounters,
}) {
  final previousTrack = _trackSnapshotById(
    previous,
    trackId,
    cache: trackCounters,
  );
  final currentTrack = _trackSnapshotById(
    current,
    trackId,
    cache: trackCounters,
  );
  if (currentTrack == null) {
    return 0;
  }
  if (previousTrack == null) {
    return allowRecentFallback
        ? _recentPlayFallbackDelta(currentTrack, bucket)
        : 0;
  }
  final delta = currentTrack.playCount - previousTrack.playCount;
  if (delta > 0) {
    return delta;
  }
  return allowRecentFallback
      ? _recentPlayFallbackDelta(currentTrack, bucket)
      : 0;
}

int _recentPlayFallbackDelta(
  TrackCounterSnapshot track,
  _TrackTrendBucket bucket,
) {
  final lastPlayedAt = track.lastPlayedAt;
  if (lastPlayedAt == null) {
    return 0;
  }
  return bucket.contains(_localDateOnly(lastPlayedAt)) ? 1 : 0;
}

void _applyProvisionalRecentPlayFallback({
  required List<int> values,
  required List<_TrackTrendBucket> buckets,
  required DailyLibrarySnapshot? provisionalCurrentSnapshot,
  required String trackId,
  required Map<DailyLibrarySnapshot, TrackCounterSnapshot?> trackCounters,
}) {
  if (provisionalCurrentSnapshot == null || values.any((value) => value > 0)) {
    return;
  }

  final track = _trackSnapshotById(
    provisionalCurrentSnapshot,
    trackId,
    cache: trackCounters,
  );
  final lastPlayedAt = track?.lastPlayedAt;
  if (lastPlayedAt == null) {
    return;
  }

  final playedDay = _localDateOnly(lastPlayedAt);
  final bucketIndex = buckets.indexWhere(
    (bucket) => bucket.contains(playedDay),
  );
  if (bucketIndex >= 0) {
    values[bucketIndex] = math.max(values[bucketIndex], 1);
  }
}

TrackCounterSnapshot? _trackSnapshotById(
  DailyLibrarySnapshot snapshot,
  String trackId, {
  Map<DailyLibrarySnapshot, TrackCounterSnapshot?>? cache,
}) {
  if (cache != null) {
    return cache.putIfAbsent(
      snapshot,
      () => _trackSnapshotById(snapshot, trackId),
    );
  }
  for (final track in snapshot.tracks) {
    if (track.id == trackId) {
      return track;
    }
  }
  return null;
}

class _TrackTrendBucket {
  const _TrackTrendBucket({
    required this.start,
    required this.end,
    required this.label,
  });

  final DateTime start;
  final DateTime end;
  final String label;

  bool contains(DateTime date) {
    return !date.isBefore(start) && !date.isAfter(end);
  }
}

class _TrackTrendValue {
  const _TrackTrendValue({required this.label, required this.playDelta});

  final String label;
  final int playDelta;
}

class _AdaptiveValueText extends StatelessWidget {
  const _AdaptiveValueText({
    required this.value,
    required this.style,
    this.tooltipMessage,
    this.triggerMode = TooltipTriggerMode.tap,
  });

  final String value;
  final TextStyle? style;
  final String? tooltipMessage;
  final TooltipTriggerMode triggerMode;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: value, style: effectiveStyle),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final needsScaling =
            constraints.maxWidth.isFinite &&
            painter.width > constraints.maxWidth;
        final text = Text(
          value,
          maxLines: 1,
          softWrap: false,
          style: effectiveStyle,
        );
        if (!needsScaling) {
          return text;
        }
        return Tooltip(
          message: tooltipMessage ?? value,
          triggerMode: triggerMode,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: text,
          ),
        );
      },
    );
  }
}

class _EllipsisTextWithTooltip extends StatelessWidget {
  const _EllipsisTextWithTooltip(
    this.text, {
    required this.style,
    this.triggerMode = TooltipTriggerMode.tap,
  });

  final String text;
  final TextStyle? style;
  final TooltipTriggerMode triggerMode;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = style ?? DefaultTextStyle.of(context).style;
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: effectiveStyle),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final isTruncated =
            constraints.maxWidth.isFinite &&
            painter.width > constraints.maxWidth;
        final child = Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: effectiveStyle,
        );
        if (!isTruncated) {
          return child;
        }
        return Tooltip(message: text, triggerMode: triggerMode, child: child);
      },
    );
  }
}

String _compactNumber(int value) {
  if (value >= 1000) {
    final compact = value / 1000;
    return '${compact.toStringAsFixed(compact >= 10 ? 0 : 1)}K';
  }
  return NumberFormat.decimalPattern().format(value);
}

String _normalizeLyricsText(String lyrics) {
  return lyrics.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
}

String _trendRangeLabel(BuildContext context, TrendRange range) {
  return switch (range) {
    TrendRange.week => _t(context, '7 days', '7日間', zh: '7天', ko: '7일'),
    TrendRange.month => _t(context, '4 weeks', '4週間', zh: '4周', ko: '4주'),
    TrendRange.year => _t(context, '1 year', '1年間', zh: '1年', ko: '1년'),
  };
}

String _trendNoPlaysLabel(BuildContext context, TrendRange range) {
  return switch (range) {
    TrendRange.week => _t(
      context,
      'No plays for this song in the last 7 days.',
      'この曲は直近7日間再生されていません。',
      zh: '这首歌在最近 7 天内没有播放记录。',
      ko: '이 곡은 최근 7일 동안 재생되지 않았습니다.',
    ),
    TrendRange.month => _t(
      context,
      'No plays for this song in the last 4 weeks.',
      'この曲は直近4週間再生されていません。',
      zh: '这首歌在最近 4 周内没有播放记录。',
      ko: '이 곡은 최근 4주 동안 재생되지 않았습니다.',
    ),
    TrendRange.year => _t(
      context,
      'This song has not been played in the last year.',
      'この曲は直近1年間再生されていません。',
      zh: '这首歌在最近 1 年内没有播放记录。',
      ko: '이 곡은 최근 1년 동안 재생되지 않았습니다.',
    ),
  };
}

String _rankingScopeLabel(BuildContext context, RankingScope scope) {
  return switch (scope) {
    RankingScope.tracks => _t(context, 'Songs', '曲'),
    RankingScope.artists => _t(context, 'Artists', 'アーティスト'),
    RankingScope.albums => _t(context, 'Albums', 'アルバム'),
    RankingScope.recent => _t(context, 'Recent', '最近'),
  };
}

String _rankingScopeCompactLabel(BuildContext context, RankingScope scope) {
  return switch (scope) {
    RankingScope.tracks => _t(context, 'Songs', '曲'),
    RankingScope.artists => _t(context, 'Artist', '歌手', zh: '艺人', ko: '가수'),
    RankingScope.albums => _t(context, 'Album', 'アルバム'),
    RankingScope.recent => _t(context, 'Recent', '最近'),
  };
}

String _libraryBrowseModeLabel(BuildContext context, _LibraryBrowseMode mode) {
  return switch (mode) {
    _LibraryBrowseMode.songs => _t(context, 'Songs', '曲'),
    _LibraryBrowseMode.artists => _t(context, 'Artists', 'アーティスト'),
    _LibraryBrowseMode.albums => _t(context, 'Albums', 'アルバム'),
    _LibraryBrowseMode.genres => _t(context, 'Genres', 'ジャンル'),
    _LibraryBrowseMode.playlists => _t(context, 'Playlists', 'プレイリスト'),
  };
}

String _librarySortModeLabel(BuildContext context, _LibrarySortMode sort) {
  return switch (sort) {
    _LibrarySortMode.recent => _t(context, 'Recently played', '最近再生'),
    _LibrarySortMode.plays => _t(context, 'Most played', '再生回数順'),
    _LibrarySortMode.skips => _t(context, 'Most skipped', 'スキップ順'),
    _LibrarySortMode.title => _t(context, 'Title', 'タイトル'),
  };
}

String _rankingTitle(BuildContext context, RankingScope scope) {
  return switch (scope) {
    RankingScope.tracks => _t(context, 'Top Songs', 'トップ曲'),
    RankingScope.artists => _t(context, 'Top Artists', 'トップアーティスト'),
    RankingScope.albums => _t(context, 'Top Albums', 'トップアルバム'),
    RankingScope.recent => _t(context, 'Recently Played', '最近再生した曲'),
  };
}

String _rankingSubtitle(BuildContext context, RankingScope scope) {
  return switch (scope) {
    RankingScope.tracks => _t(context, 'Ranked by play count', '再生回数順'),
    RankingScope.artists => _t(
      context,
      'Aggregated across each artist',
      'アーティストごとの合計',
    ),
    RankingScope.albums => _t(
      context,
      'Aggregated across each album',
      'アルバムごとの合計',
    ),
    RankingScope.recent => _t(
      context,
      'Sorted by last played date',
      '最後に再生した日時順',
    ),
  };
}

List<NavigationDestination> _navigationDestinations(
  BuildContext context, {
  required bool compact,
}) {
  return HomeSection.values
      .map(
        (section) => NavigationDestination(
          icon: Icon(_sectionIcon(section)),
          selectedIcon: Icon(_sectionSelectedIcon(section)),
          label: compact
              ? _sectionCompactLabel(context, section)
              : _sectionLabel(context, section),
        ),
      )
      .toList();
}

String _sectionCompactLabel(BuildContext context, HomeSection section) {
  return switch (section) {
    HomeSection.playing => _t(context, 'Play', '再生', zh: '播放', ko: '재생'),
    HomeSection.overview => _t(context, 'Stats', '概要', zh: '概览', ko: '개요'),
    HomeSection.rankings => _t(context, 'Rank', '順位', zh: '排行', ko: '순위'),
    HomeSection.library => _t(context, 'Music', '曲', zh: '音乐', ko: '음악'),
    HomeSection.settings => _t(context, 'Setup', '設定', zh: '设置', ko: '설정'),
  };
}

String _sectionLabel(BuildContext context, HomeSection section) {
  return switch (section) {
    HomeSection.playing => _t(context, 'Playing', '再生中'),
    HomeSection.overview => _t(context, 'Overview', '概要'),
    HomeSection.rankings => _t(context, 'Rankings', 'ランキング'),
    HomeSection.library => _t(context, 'Library', 'ライブラリ'),
    HomeSection.settings => _t(context, 'Settings', '設定'),
  };
}

IconData _sectionIcon(HomeSection section) {
  return switch (section) {
    HomeSection.playing => Icons.play_circle_outline_rounded,
    HomeSection.overview => Icons.space_dashboard_outlined,
    HomeSection.rankings => Icons.leaderboard_outlined,
    HomeSection.library => Icons.library_music_outlined,
    HomeSection.settings => Icons.tune_outlined,
  };
}

IconData _sectionSelectedIcon(HomeSection section) {
  return switch (section) {
    HomeSection.playing => Icons.play_circle_rounded,
    HomeSection.overview => Icons.space_dashboard,
    HomeSection.rankings => Icons.leaderboard,
    HomeSection.library => Icons.library_music,
    HomeSection.settings => Icons.tune,
  };
}

/// The song the player is on: the library copy when there is one, otherwise
/// the player's own description (songs streamed without being added to the
/// library never appear in the Music library query).
LibraryTrack? _playbackTrack(LibraryOverview overview, PlaybackState playback) {
  final nowPlaying = playback.nowPlaying;
  if (playback.activeTrackIdIsLibraryId || nowPlaying == null) {
    return overview.trackById(playback.activeTrackId) ?? nowPlaying;
  }
  return matchPlaybackInOverview(overview, nowPlaying) ?? nowPlaying;
}

/// Resolve only the displayed count, without rewriting library or history.
LibraryTrack? _withPlaybackCountFromHistory(
  LibraryOverview? overview,
  LibraryTrack? track,
  List<LibraryTrack> history,
) {
  if (track == null ||
      overview?.isDemo == true ||
      overview?.trackById(track.id) != null) {
    return track;
  }
  final match = _outsidePlaybackHistoryMatch(track, history);
  // Native and local counts can overlap. An unknown/zero history row must not
  // erase a native count, and the same plays must never be added twice.
  final historyCount = match?.playCount ?? 0;
  return historyCount > track.playCount
      ? track.copyWith(playCount: historyCount)
      : track;
}

LibraryTrack? _outsidePlaybackHistoryMatch(
  LibraryTrack track,
  List<LibraryTrack> history,
) {
  final storeId = validAppleMusicCatalogId(track.appleMusicStoreId);
  final matchingIdentity = history.where((candidate) {
    final candidateStoreId = validAppleMusicCatalogId(
      candidate.appleMusicStoreId,
    );
    if (storeId != null && candidateStoreId != null) {
      return storeId == candidateStoreId;
    }
    return track.id == candidate.id;
  }).firstOrNull;
  String knownAlbum(LibraryTrack row) {
    final album = row.albumTitle.trim().toLowerCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    return album == 'unknown album' ? '' : album;
  }

  final album = knownAlbum(track);
  return matchingIdentity ??
      (album.isEmpty
          ? null
          : history.where((candidate) {
              if (storeId != null &&
                  validAppleMusicCatalogId(candidate.appleMusicStoreId) !=
                      null) {
                return false;
              }
              return knownAlbum(candidate) == album &&
                  sameHistoryTrack(candidate, track);
            }).singleOrNull);
}

/// Whether [track] is outside the Music library, so its plays are not counted.
bool _isOutsideLibrary(LibraryOverview overview, LibraryTrack track) =>
    !overview.isDemo && overview.trackById(track.id) == null;

/// Whether demo data should be labelled as such in the UI.
bool _labelsDemo(LibraryOverview overview) =>
    overview.isDemo && !screenshotModeEnabled;

MusicLibraryAuthorizationStatus _displayedAuthorizationStatus(
  MusicStatsState stats,
) {
  if (stats.overview.isDemo && screenshotModeEnabled) {
    return MusicLibraryAuthorizationStatus.authorized;
  }
  return stats.authorizationStatus;
}

/// Offers [bytes] through the system share sheet, whose "Save to Files" action
/// replaces a dedicated save dialog. Returns false when the sheet is dismissed.
Future<bool> _shareFileForSaving(
  BuildContext context, {
  required Uint8List bytes,
  required String fileName,
  required String mimeType,
}) async {
  final renderObject = context.findRenderObject();
  final origin = renderObject is RenderBox && renderObject.hasSize
      ? renderObject.localToGlobal(Offset.zero) & renderObject.size
      : null;
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: mimeType, name: fileName)],
      fileNameOverrides: [fileName],
      sharePositionOrigin: origin,
    ),
  );
  if (result.status == ShareResultStatus.unavailable) {
    throw StateError('Sharing is not available on this device.');
  }
  return result.status != ShareResultStatus.dismissed;
}
