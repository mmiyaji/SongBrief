part of '../home_screen.dart';

// Stable across display-only copies of the current player item.
typedef _ReplayIdentity = (
  String,
  String?,
  String,
  String,
  String,
  DateTime?,
  bool,
);

class _ReplaySelection {
  _ReplaySelection(this.track);

  final LibraryTrack track;
  late final _ReplayIdentity identity = (
    track.id,
    validAppleMusicCatalogId(track.appleMusicStoreId),
    track.title,
    track.artist,
    track.albumTitle,
    track.lastPlayedAt,
    track.lastPlayedAtIsObservation,
  );

  @override
  bool operator ==(Object other) =>
      other is _ReplaySelection && other.identity == identity;
  @override
  int get hashCode => identity.hashCode;
}

final _replayCatalogCopies = Expando<Map<String, Set<String>>>(
  'replayCatalogCopies',
);

class _SongReplayProjectionCache {
  _SongReplayProjectionCache(this.overview, this.history, this.events);

  final LibraryOverview? overview;
  final SnapshotHistory history;
  final List<SupplementalListeningEvent> events;
  final _recent = <_ReplayIdentity, SongReplayHistory>{};

  SongReplayHistory forTrack(_ReplaySelection selection) {
    final key = selection.identity;
    final previous = _recent.remove(key);
    if (previous != null) {
      _recent[key] = previous;
      return previous;
    }
    final library = overview;
    final catalogId = key.$2;
    final copies = library == null || library.isDemo || catalogId == null
        ? const <String>{}
        : (_replayCatalogCopies[library] ??= () {
                final index = <String, Set<String>>{};
                for (final track in library.tracks) {
                  final id = validAppleMusicCatalogId(track.appleMusicStoreId);
                  if (id != null) (index[id] ??= <String>{}).add(track.id);
                }
                return index;
              }())[catalogId] ??
              const <String>{};
    final projection = projectSongReplayHistory(
      track: selection.track,
      history: library?.isDemo == true ? SnapshotHistory.empty : history,
      events: library?.isDemo == true ? const [] : events,
      inLibraryCopies: copies,
    );
    if (_recent.length >= 24) _recent.remove(_recent.keys.first);
    _recent[key] = projection;
    return projection;
  }
}

final _replayProjectionCacheProvider = Provider<_SongReplayProjectionCache>((
  ref,
) {
  final source = ref.watch(
    musicStatsControllerProvider.select(
      (state) => (state.value?.overview, state.value?.snapshotHistory),
    ),
  );
  final events = ref.watch(supplementalHistoryIncludedProvider)
      ? ref.watch(supplementalHistoryProvider).calendarEvents
      : const <SupplementalListeningEvent>[];
  return _SongReplayProjectionCache(
    source.$1,
    source.$2 ?? SnapshotHistory.empty,
    events,
  );
});

final _songReplayHistoryProvider = Provider.autoDispose
    .family<SongReplayHistory, _ReplaySelection>((ref, selection) {
      return ref.watch(_replayProjectionCacheProvider).forTrack(selection);
    });

String _replayDateLabel(
  BuildContext context,
  WidgetRef ref,
  LibraryTrack track, {
  required bool compact,
}) {
  final demo = ref.watch(
    musicStatsControllerProvider.select(
      (state) => state.value?.overview.isDemo,
    ),
  );
  final date = demo == true
      ? track.lastPlayedAt
      : ref
            .watch(_songReplayHistoryProvider(_ReplaySelection(track)))
            .exact
            .lastOrNull
            ?.playedAt;
  if (date == null && demo != true) {
    return _t(
      context,
      'Date not recorded',
      '日時の記録なし',
      zh: '未记录日期',
      ko: '날짜 기록 없음',
    );
  }
  return compact
      ? _shortPlayedAtLabel(context, date)
      : date == null
      ? _playedAtLabel(context, null)
      : _playedAtLabel(context, date.toLocal());
}

class _SongReplayPreview extends ConsumerWidget {
  const _SongReplayPreview({required this.track, this.historyPending = false});

  final LibraryTrack track;
  final bool historyPending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(
      _songReplayHistoryProvider(_ReplaySelection(track)),
    );
    final now = DateTime.now();
    final months = List.generate(12, (index) {
      final month = DateTime(now.year, now.month - 11 + index);
      final end = DateTime(month.year, month.month + 1);
      return (month, history.countFor(month, end));
    });
    final recorded = months.any((bin) => bin.$2 != null);
    final colors = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final maxCount = months.fold<int>(
      1,
      (max, bin) => math.max(max, bin.$2 ?? 0),
    );
    final title = _t(context, 'Play history', '再生履歴', zh: '播放历史', ko: '재생 기록');
    final subtitle = _t(
      context,
      'Dated plays · Last 12 months',
      '日時が確認できた再生 · 過去12か月',
      zh: '有日期的播放 · 最近12个月',
      ko: '날짜가 확인된 재생 · 최근 12개월',
    );
    final unavailable = _t(
      context,
      'No dated plays recorded',
      '日時つきの再生記録はまだありません',
      zh: '暂无带日期的播放记录',
      ko: '날짜가 있는 재생 기록이 없습니다',
    );
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Semantics(
      container: true,
      label: [title, track.title].join(' · '),
      child: Card(
        key: const ValueKey('song-replay-preview'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.bar_chart_rounded,
                    size: 18,
                    color: colors.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _showSongReplayHistory(context, track),
                    child: Text(
                      _t(context, 'View all', 'すべて見る', zh: '查看全部', ko: '모두 보기'),
                    ),
                  ),
                ],
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              if (!recorded)
                Text(
                  historyPending
                      ? _t(
                          context,
                          'Loading play history…',
                          '再生履歴を読み込み中…',
                          zh: '正在加载播放历史…',
                          ko: '재생 기록 불러오는 중…',
                        )
                      : unavailable,
                  style: theme.textTheme.bodySmall,
                )
              else ...[
                SizedBox(
                  height: 48,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final (month, count) in months)
                        Expanded(
                          child: _ReplayMonthBar(
                            month: month,
                            count: count,
                            maximum: maxCount,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final month in [
                      months.first.$1,
                      months[5].$1,
                      months.last.$1,
                    ])
                      Text(
                        DateFormat.MMM(locale).format(month),
                        style: theme.textTheme.labelSmall,
                      ),
                  ],
                ),
                if (months.any((bin) => bin.$2 == null))
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      _t(
                        context,
                        '— Not recorded',
                        '— 記録なし',
                        zh: '— 无记录',
                        ko: '— 기록 없음',
                      ),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReplayMonthBar extends StatelessWidget {
  const _ReplayMonthBar({
    required this.month,
    required this.count,
    required this.maximum,
  });
  final DateTime month;
  final int? count;
  final int maximum;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final monthLabel = DateFormat.yMMM(locale).format(month);
    final binCount = count;
    final countLabel = binCount == null
        ? _t(context, 'Not recorded', '記録なし', zh: '无记录', ko: '기록 없음')
        : _playCountLabel(context, binCount);
    return Semantics(
      label: '$monthLabel: $countLabel',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: DecoratedBox(
          key: ValueKey(
            'song-replay-month-${month.year}-${month.month}-${binCount ?? 'missing'}',
          ),
          decoration: BoxDecoration(
            color: binCount == null
                ? colors.outlineVariant
                : binCount == 0
                ? colors.onSurfaceVariant
                : colors.primary,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          ),
          child: SizedBox(
            height: binCount == null
                ? 1
                : binCount == 0
                ? 3
                : 8 + 38 * binCount / maximum,
          ),
        ),
      ),
    );
  }
}
