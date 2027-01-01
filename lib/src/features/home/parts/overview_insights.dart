part of '../home_screen.dart';

class _OverviewInsightPanel extends StatelessWidget {
  const _OverviewInsightPanel({required this.overview, this.nativeOverview});

  final LibraryOverview overview;
  final LibraryOverview? nativeOverview;

  @override
  Widget build(BuildContext context) {
    final number = _numberFormat(context);
    final library = nativeOverview ?? overview;
    final topArtist = overview.topArtists.isEmpty
        ? null
        : overview.topArtists.first;
    final topAlbum = overview.topAlbums.isEmpty
        ? null
        : overview.topAlbums.first;
    final topArtistTracks = topArtist == null
        ? const <LibraryTrack>[]
        : _tracksByArtist(overview, topArtist.title);
    final topAlbumTrack = overview.trackById(topAlbum?.representativeTrackId);
    final topAlbumTracks = topAlbumTrack == null
        ? const <LibraryTrack>[]
        : _tracksByAlbum(overview, topAlbumTrack);
    final recentTracks = _recentlyPlayedTracks(
      overview.tracks,
      const Duration(days: 30),
    );
    final recentTrackCount = recentTracks.length;
    final unplayedTracks = _unplayedTracks(library.tracks);
    final unplayedTrackCount = unplayedTracks.length;
    final cloudTracks = _tracksByCloudStatus(library.tracks, isCloud: true);
    final cloudTrackCount = cloudTracks.length;
    final averagePlays = overview.totalTracks == 0
        ? 0.0
        : overview.totalPlayCount / overview.totalTracks;
    final aboveAverageTracks = _aboveAveragePlayTracks(
      overview.tracks,
      averagePlays,
    );

    final insights = [
      _OverviewInsightValue(
        icon: Icons.person_pin_rounded,
        label: _t(context, 'Favorite artist', 'よく聴くアーティスト'),
        value: topArtist?.title ?? _t(context, 'None', 'なし'),
        detail: topArtist == null
            ? _t(context, 'No plays yet', 'まだ再生がありません')
            : _playCountLabel(context, topArtist.playCount),
        onTap: topArtist == null || topArtistTracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: topArtist.title,
                subtitle: _t(context, 'Artist songs', 'アーティストの曲'),
                icon: Icons.person_pin_rounded,
                tracks: topArtistTracks,
                rankingScope: RankingScope.artists,
                rankingTitle: topArtist.title,
              ),
      ),
      _OverviewInsightValue(
        icon: Icons.album_rounded,
        label: _t(context, 'Favorite album', 'よく聴くアルバム'),
        value:
            topAlbumTrack?.albumTitle ??
            topAlbum?.title ??
            _t(context, 'None', 'なし'),
        detail: topAlbum == null
            ? _t(context, 'No plays yet', 'まだ再生がありません')
            : _playCountLabel(context, topAlbum.playCount),
        onTap:
            topAlbum == null || topAlbumTrack == null || topAlbumTracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: topAlbumTrack.albumTitle,
                subtitle: topAlbumTrack.albumArtist ?? topAlbumTrack.artist,
                icon: Icons.album_rounded,
                tracks: topAlbumTracks,
                rankingScope: RankingScope.albums,
                rankingTitle: _albumRankingTitle(topAlbumTrack),
              ),
      ),
      _OverviewInsightValue(
        icon: Icons.history_rounded,
        label: _t(context, 'Recent 30d', '直近30日'),
        value: number.format(recentTrackCount),
        detail: _percentageDetail(
          context,
          recentTrackCount,
          overview.totalTracks,
        ),
        onTap: recentTracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: _t(context, 'Recent 30 days', '直近30日'),
                subtitle: _t(
                  context,
                  'Songs played in the last 30 days',
                  '30日以内に再生した曲',
                ),
                icon: Icons.history_rounded,
                tracks: recentTracks,
              ),
      ),
      _OverviewInsightValue(
        icon: Icons.radio_button_unchecked_rounded,
        label: _t(context, 'Unplayed', '未再生'),
        value: number.format(unplayedTrackCount),
        detail: _percentageDetail(
          context,
          unplayedTrackCount,
          library.totalTracks,
        ),
        onTap: unplayedTracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: _t(context, 'Unplayed songs', '未再生の曲'),
                subtitle: _t(context, 'Songs with zero plays', '再生回数が0回の曲'),
                icon: Icons.radio_button_unchecked_rounded,
                tracks: unplayedTracks,
              ),
      ),
      _OverviewInsightValue(
        icon: Icons.repeat_rounded,
        label: _t(context, 'Avg plays', '平均再生'),
        value: _localizedFixed(context, averagePlays, 1),
        detail: _t(context, 'per track', '1曲あたり'),
        onTap: aboveAverageTracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: _t(context, 'Above average plays', '平均以上の再生曲'),
                subtitle: _t(
                  context,
                  'Songs at or above the library average',
                  'ライブラリ平均以上に再生された曲',
                ),
                icon: Icons.repeat_rounded,
                tracks: aboveAverageTracks,
              ),
      ),
      _OverviewInsightValue(
        icon: Icons.cloud_rounded,
        label: _t(context, 'Cloud items', 'クラウド項目'),
        value: number.format(cloudTrackCount),
        detail: _percentageDetail(
          context,
          cloudTrackCount,
          library.totalTracks,
        ),
        onTap: cloudTracks.isEmpty
            ? null
            : () => _showTrackGroupSheet(
                context,
                title: _t(context, 'Cloud items', 'クラウド項目'),
                subtitle: _t(
                  context,
                  'Songs marked as cloud library items',
                  'クラウド項目として返された曲',
                ),
                icon: Icons.cloud_rounded,
                tracks: cloudTracks,
              ),
      ),
    ];

    return LayoutBuilder(
      key: const ValueKey('overview-insights'),
      builder: (context, constraints) {
        final largeText = MediaQuery.textScalerOf(context).scale(14) > 17;
        final columns = constraints.maxWidth >= 690 && !largeText ? 2 : 1;
        final width = (constraints.maxWidth - (columns - 1) * 18) / columns;
        return Wrap(
          spacing: 18,
          runSpacing: 6,
          children: [
            for (var index = 0; index < insights.length; index++)
              SizedBox(
                width: width,
                child: _OverviewInsightTile(
                  key: ValueKey('overview-insight-$index'),
                  value: insights[index],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _OverviewBreakdownPanel extends ConsumerWidget {
  const _OverviewBreakdownPanel({required this.overview, this.nativeOverview});

  final LibraryOverview overview;
  final LibraryOverview? nativeOverview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final artistRows = _rankingBreakdownRows(
      context,
      overview,
      overview.topArtists,
      theme.colorScheme.primary,
    );
    final genres = _genreBreakdownGroups(context, overview.tracks);
    final genreRows = _genreBreakdownRows(context, genres, theme);
    final genreTitle = _t(context, 'Genres', 'ジャンル');
    final sourceRows = _sourceBreakdownRows(
      context,
      nativeOverview ?? overview,
      theme,
    );

    return GlassSurface.section(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelHeading(
            icon: Icons.bar_chart_rounded,
            title: _t(context, 'Library distribution', 'ライブラリ分布'),
            subtitle: _t(
              context,
              'Where plays and tracks are concentrated',
              '再生と曲数がどこに集中しているか',
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final sections = [
                _BreakdownSection(
                  title: _t(context, 'Top artists', '上位アーティスト'),
                  emptyLabel: _t(
                    context,
                    'No artist play data yet.',
                    'アーティスト別の再生データはまだありません。',
                  ),
                  rows: artistRows,
                  action: overview.topArtists.length > artistRows.length
                      ? TextButton(
                          onPressed: () {
                            ref.read(rankingFocusProvider.notifier).clear();
                            ref
                                .read(rankingScopeProvider.notifier)
                                .setScope(RankingScope.artists);
                            ref
                                .read(homeSectionProvider.notifier)
                                .setSection(HomeSection.rankings);
                          },
                          child: Text(
                            _t(
                              context,
                              'See all artists',
                              'すべてのアーティストを見る',
                              zh: '查看所有艺人',
                              ko: '모든 아티스트 보기',
                            ),
                          ),
                        )
                      : null,
                ),
                _BreakdownSection(
                  title: genreTitle,
                  emptyLabel: _t(
                    context,
                    'No genre metadata was returned.',
                    'ジャンル情報は取得されていません。',
                  ),
                  rows: genreRows,
                  action: genres.length > genreRows.length
                      ? TextButton(
                          onPressed: () => _showLibraryGroupListSheet(
                            context,
                            title: genreTitle,
                            subtitle: _t(
                              context,
                              'Library distribution',
                              'ライブラリ分布',
                            ),
                            icon: Icons.category_rounded,
                            groups: genres,
                          ),
                          child: Text(
                            _t(
                              context,
                              'See all genres',
                              'すべてのジャンルを見る',
                              zh: '查看所有流派',
                              ko: '모든 장르 보기',
                            ),
                          ),
                        )
                      : null,
                ),
                _BreakdownSection(
                  title: _t(
                    context,
                    'Library tracks by location',
                    'ライブラリの保存場所',
                    zh: '资料库歌曲的存储位置',
                    ko: '보관함 곡 저장 위치',
                  ),
                  emptyLabel: _t(
                    context,
                    'No library tracks to show.',
                    '表示できるライブラリ曲はありません。',
                    zh: '没有可显示的资料库歌曲。',
                    ko: '표시할 보관함 곡이 없어요.',
                  ),
                  rows: sourceRows,
                ),
              ];

              if (constraints.maxWidth >= 760) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: sections
                      .map(
                        (section) => Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: section,
                          ),
                        ),
                      )
                      .toList(),
                );
              }

              return Column(
                children: sections
                    .map(
                      (section) => Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: section,
                      ),
                    )
                    .toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _PanelHeading extends StatelessWidget {
  const _PanelHeading({
    required this.icon,
    required this.title,
    this.subtitle,
    this.subtitlePlaceholder,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? subtitlePlaceholder;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, color: theme.colorScheme.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleLarge),
              if (subtitle != null || subtitlePlaceholder != null) ...[
                const SizedBox(height: 2),
                subtitlePlaceholder ??
                    Text(
                      subtitle!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 10), trailing!],
      ],
    );
  }
}

class _OverviewInsightTile extends StatelessWidget {
  const _OverviewInsightTile({required this.value, super.key});

  final _OverviewInsightValue value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(8);
    final content = DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 3),
              child: Icon(
                value.icon,
                color: theme.colorScheme.primary,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value.value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    value.detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (value.onTap != null)
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
    if (value.onTap == null) return content;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(borderRadius: radius, onTap: value.onTap, child: content),
    );
  }
}

class _SmartListsPanel extends StatelessWidget {
  const _SmartListsPanel({required this.overview});

  final LibraryOverview overview;

  @override
  Widget build(BuildContext context) {
    final lists = _smartListsFor(context, overview);
    return GlassSurface.section(
      key: const ValueKey('overview-smart-lists'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _PanelHeading(
            icon: Icons.auto_awesome_motion_rounded,
            title: _t(context, 'Smart lists', 'スマートリスト'),
            subtitle: _t(
              context,
              'Auto-generated views from library play counts and metadata',
              '登録曲の再生回数とメタデータから自動で作る切り口',
              zh: '根据媒体库歌曲的播放次数和元数据自动生成',
              ko: '보관함 곡의 재생 횟수와 메타데이터로 자동 생성합니다.',
            ),
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final largeText = MediaQuery.textScalerOf(context).scale(14) > 17;
              final columns = constraints.maxWidth >= 690 && !largeText ? 2 : 1;
              final width =
                  (constraints.maxWidth - (columns - 1) * 18) / columns;
              return Wrap(
                spacing: 18,
                runSpacing: 4,
                children: [
                  for (var index = 0; index < lists.length; index++)
                    SizedBox(
                      width: width,
                      child: _SmartListCard(
                        key: ValueKey('overview-smart-list-$index'),
                        list: lists[index],
                        onTap: lists[index].tracks.isEmpty
                            ? null
                            : () => _showTrackGroupSheet(
                                context,
                                title: lists[index].title,
                                subtitle: lists[index].subtitle,
                                icon: lists[index].icon,
                                tracks: lists[index].tracks,
                              ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SmartListCard extends StatelessWidget {
  const _SmartListCard({required this.list, required this.onTap, super.key});

  final _SmartListDefinition list;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = list.tracks.take(2).map((track) => track.title).join(', ');
    final radius = BorderRadius.circular(8);
    final count = _numberFormat(context).format(list.tracks.length);
    final content = DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                list.icon,
                size: 20,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    list.title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    list.subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (preview.isNotEmpty)
                    _EllipsisTextWithTooltip(
                      preview,
                      triggerMode: TooltipTriggerMode.longPress,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else
                    Text(
                      list.emptyLabel,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              count,
              style: theme.textTheme.titleSmall?.copyWith(
                color: onTap == null
                    ? theme.colorScheme.onSurfaceVariant
                    : theme.colorScheme.primary,
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(
              width: 20,
              child: onTap == null
                  ? null
                  : Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
            ),
          ],
        ),
      ),
    );
    if (onTap == null) return content;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(borderRadius: radius, onTap: onTap, child: content),
    );
  }
}

class _BreakdownSection extends StatelessWidget {
  const _BreakdownSection({
    required this.title,
    required this.emptyLabel,
    required this.rows,
    this.action,
  });

  final String title;
  final String emptyLabel;
  final List<_BreakdownValue> rows;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w900,
          ),
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          Text(
            emptyLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
            ),
          )
        else
          ...rows.map(
            (row) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ProportionalBarRow(value: row),
            ),
          ),
        ?action,
      ],
    );
  }
}

class _ProportionalBarRow extends StatelessWidget {
  const _ProportionalBarRow({required this.value});

  final _BreakdownValue value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                value.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              value.trailing,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (value.onTap != null) ...[
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: ColoredBox(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.34),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: value.ratio.clamp(0.04, 1.0),
                child: SizedBox(
                  height: 7,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: value.color),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );

    if (value.onTap == null) {
      return content;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: value.onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: content,
        ),
      ),
    );
  }
}
