import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/data/library_snapshot_store_channel.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/calendar_ranking.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(MethodChannelSnapshotStore.channelName);
  const store = MethodChannelSnapshotStore(channel: channel);

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('calendar period requests old records and adjacent observations via bounded pages', () async {
    final snapshots = [_detailedSnapshot(0), _detailedSnapshot(1)];
    var requests = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'loadLocalSnapshotPeriodBytes');
          final args = call.arguments as Map;
          expect(args['startKey'], '2025-12-30');
          expect(args['endKey'], '2026-02-03');
          expect(args['offset'], requests);
          expect(args['revision'], requests == 0 ? null : 'period-r1');
          final snapshot = snapshots[requests++];
          return Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'revision': 'period-r1',
                'next': requests == 1 ? 1 : null,
                'dates': [snapshot['dateKey']],
                'snapshots': [snapshot],
              }),
            ),
          );
        });
    final history = await store.loadPeriodHistory(
      CalendarPeriod.month(DateTime(2026, 1)),
    );
    expect(requests, 2);
    expect(history.snapshotCount, 2);
    expect(history.snapshots.every((s) => s.tracks.isNotEmpty), isTrue);
  });

  test(
    'calendar read rejects changed revision without full-history fallback',
    () async {
      var requests = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'loadLocalSnapshotPeriodBytes');
            final snapshot = _detailedSnapshot(requests++);
            return Uint8List.fromList(
              utf8.encode(
                jsonEncode({
                  'revision': 'r$requests',
                  'next': requests == 1 ? 1 : null,
                  'dates': [snapshot['dateKey']],
                  'snapshots': [snapshot],
                }),
              ),
            );
          });
      await expectLater(
        store.loadPeriodHistory(CalendarPeriod.month(DateTime(2026, 1))),
        throwsFormatException,
      );
      expect(requests, 2);
    },
  );

  test(
    'period byte decoder rejects valid JSON with missing timestamp or counter',
    () async {
      for (final missing in [
        'capturedAtMillis',
        'playCount',
        'mismatchedDate',
      ]) {
        final snapshot = _detailedSnapshot(0);
        if (missing == 'capturedAtMillis') {
          snapshot.remove(missing);
        } else if (missing == 'mismatchedDate') {
          snapshot['capturedAtMillis'] = DateTime(
            2027,
            1,
            1,
          ).millisecondsSinceEpoch;
        } else {
          (snapshot['tracks'] as List).first.remove(missing);
        }
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (call) async {
              expect(call.method, 'loadLocalSnapshotPeriodBytes');
              return Uint8List.fromList(
                utf8.encode(
                  jsonEncode({
                    'revision': 'r',
                    'next': null,
                    'dates': [snapshot['dateKey']],
                    'snapshots': [snapshot],
                  }),
                ),
              );
            });
        await expectLater(
          store.loadPeriodHistory(CalendarPeriod.month(DateTime(2026, 1))),
          throwsFormatException,
        );
      }
    },
  );

  test('byte history preserves details and avoids legacy channel', () async {
    final snapshots = [_detailedSnapshot(0), _detailedSnapshot(1)];
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          expect((call.arguments as Map)['batchSize'], 16);
          return Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'revision': 'v1',
                'next': null,
                'dates': snapshots.map((e) => e['dateKey']).toList(),
                'snapshots': snapshots,
              }),
            ),
          );
        });
    final history = await store.loadHistory();
    expect(history.snapshotCount, 2);
    expect(history.latest!.tracks.single.title, '夜の音楽 🎵 1');
    expect(history.latest!.filterSignature, 'profile-日本語');
    expect(calls, ['loadLocalSnapshotHistoryBytes']);
  });

  test('byte history accepts a UTF-8 BOM and non-BMP text', () async {
    final snapshot = _detailedSnapshot(0);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final json = jsonEncode({
            'revision': 'v1',
            'next': null,
            'dates': [snapshot['dateKey']],
            'snapshots': [snapshot],
          });
          final bytes = Uint8List.fromList([
            0xef,
            0xbb,
            0xbf,
            ...utf8.encode(json),
          ]);
          expect(jsonDecode(utf8.decode(bytes)), jsonDecode(json));
          return bytes;
        });
    final history = await store.loadHistory();
    expect(history.latest!.tracks.single.title, '夜の音楽 🎵 0');
  });

  test('invalid UTF-8 falls back to native validated history', () async {
    final calls = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'loadLocalSnapshotHistoryBytes') {
            return Uint8List.fromList([
              ...utf8.encode(
                '{"revision":"v1","next":null,"dates":[],"snapshots":[],"invalid":"',
              ),
              0xff,
              ...utf8.encode('"}'),
            ]);
          }
          if (call.method == 'releaseLocalSnapshotHistoryBytes') return null;
          return [_detailedSnapshot(1)];
        });
    final history = await store.loadHistory();
    expect(history.latest!.tracks.single.title, '夜の音楽 🎵 1');
    expect(calls, [
      'loadLocalSnapshotHistoryBytes',
      'releaseLocalSnapshotHistoryBytes',
      'loadLocalSnapshotHistory',
    ]);
  });

  test(
    'invalid or stale byte history falls back to native validated history',
    () async {
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'loadLocalSnapshotHistoryBytes') {
              return Uint8List.fromList(
                utf8.encode(
                  jsonEncode({
                    'revision': 'v1',
                    'next': null,
                    'dates': ['2026-01-03'],
                    'snapshots': [_detailedSnapshot(0)],
                  }),
                ),
              );
            }
            return [_detailedSnapshot(1)];
          });
      final history = await store.loadHistory();
      expect(history.latest!.tracks.single.title, '夜の音楽 🎵 1');
      expect(calls, [
        'loadLocalSnapshotHistoryBytes',
        'releaseLocalSnapshotHistoryBytes',
        'loadLocalSnapshotHistory',
      ]);
    },
  );

  test(
    'loads summaries and recent detailed snapshots from native storage',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'loadLocalSnapshotHistoryBytes' ||
                call.method == 'releaseLocalSnapshotHistoryBytes') {
              return null;
            }
            expect(call.method, 'loadLocalSnapshotHistory');
            expect(call.arguments, {
              'detailedLimit': detailedSnapshotHistoryEntries,
            });
            return <Object?>[
              _snapshotJson(
                capturedAt: DateTime(2026, 7, 2, 8),
                playCount: 2,
                includeTracks: false,
              ),
              _snapshotJson(
                capturedAt: DateTime(2026, 7, 3, 8),
                playCount: 3,
                includeTracks: true,
              ),
            ];
          });

      final history = await store.loadHistory();

      expect(history.snapshotCount, 2);
      expect(history.snapshots.first.dateKey, '2026-07-02');
      expect(history.snapshots.first.tracks, isEmpty);
      expect(history.latest?.dateKey, '2026-07-03');
      expect(history.latest?.tracks.single.id, 'track-1');
    },
  );

  test(
    'decodes large detailed history off-isolate and preserves its data',
    () async {
      final rawSnapshots = <Object?>[
        for (var index = 79; index >= 0; index--) _detailedSnapshot(index),
      ];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => rawSnapshots);

      final history = await store.loadHistory();

      expect(history.snapshotCount, 80);
      expect(history.snapshots.first.dateKey, snapshotDateKey(DateTime(2026)));
      expect(
        history.latest?.dateKey,
        snapshotDateKey(DateTime(2026).add(const Duration(days: 79))),
      );
      expect(history.latest?.tracks.single.title, '夜の音楽 🎵 79');
      expect(history.latest?.tracks.single.artist, 'アーティスト');
      expect(history.latest?.tracks.single.playCount, 82);
      expect(history.latest?.tracks.single.skipCount, 79);
      expect(
        history.latest?.tracks.single.lastPlayedAt,
        DateTime(2026).add(const Duration(days: 79)),
      );
      expect(history.latest?.filterSignature, 'profile-日本語');
    },
  );

  test('offloads large track detail even with only two snapshots', () async {
    final rawSnapshots = <Object?>[
      _snapshotWithManyTracks(0, 350),
      _snapshotWithManyTracks(1, 350),
    ];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => rawSnapshots);

    final history = await store.loadHistory();

    expect(history.snapshotCount, 2);
    expect(history.snapshots.first.tracks, hasLength(350));
    expect(history.snapshots.last.tracks, hasLength(350));
    expect(history.snapshots.last.tracks.first.title, '曲 🎼 0');
    expect(history.snapshots.last.tracks.first.playCount, 3);
    expect(
      history.snapshots.last.tracks.first.lastPlayedAt,
      DateTime(2026, 7, 3),
    );
  });

  test(
    'delegates write, cutoff deletion, and clear to native storage',
    () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return true;
          });
      final snapshot = DailyLibrarySnapshot.fromJson(
        _snapshotJson(
          capturedAt: DateTime(2026, 7, 3, 8),
          playCount: 3,
          includeTracks: true,
        ),
      );

      await store.writeSnapshot(snapshot);
      await store.deleteSnapshotsOlderThan(DateTime(2026, 7, 2, 23));
      await store.clearHistory();

      expect(calls.map((call) => call.method), [
        'writeLocalSnapshot',
        'deleteLocalSnapshots',
        'clearLocalSnapshotHistory',
      ]);
      final writeArguments = calls[0].arguments as Map<Object?, Object?>;
      expect(
        (writeArguments['snapshot'] as Map<Object?, Object?>)['dateKey'],
        '2026-07-03',
      );
      expect(calls[1].arguments, {'olderThanDateKey': '2026-07-02'});
      expect(calls[2].arguments, isNull);
    },
  );

  test(
    'loads multiple bounded batches and falls back if their revision changes',
    () async {
      final calls = <String>[];
      var stale = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call.method);
            if (call.method == 'releaseLocalSnapshotHistoryBytes') return null;
            if (call.method == 'loadLocalSnapshotHistory') {
              return [_detailedSnapshot(5)];
            }
            final offset = (call.arguments as Map)['offset'] as int;
            final snap = _detailedSnapshot(offset);
            return Uint8List.fromList(
              utf8.encode(
                jsonEncode({
                  'revision': stale && offset > 0 ? 'v2' : 'v1',
                  'next': offset == 0 ? 1 : null,
                  'dates': [snap['dateKey']],
                  'snapshots': [snap],
                }),
              ),
            );
          });
      final history = await store.loadHistory();
      expect(history.snapshotCount, 2);
      expect(calls, [
        'loadLocalSnapshotHistoryBytes',
        'loadLocalSnapshotHistoryBytes',
      ]);
      calls.clear();
      stale = true;
      final fallback = await store.loadHistory();
      expect(fallback.snapshotCount, 1);
      expect(fallback.latest!.tracks.single.title, '夜の音楽 🎵 5');
      expect(calls, [
        'loadLocalSnapshotHistoryBytes',
        'loadLocalSnapshotHistoryBytes',
        'releaseLocalSnapshotHistoryBytes',
        'loadLocalSnapshotHistory',
      ]);
    },
  );

  test(
    'corrupt final batch discards partial history and uses legacy data',
    () async {
      var callCount = 0;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'loadLocalSnapshotHistory') {
              return [_detailedSnapshot(5)];
            }
            if (call.method == 'releaseLocalSnapshotHistoryBytes') return null;
            callCount++;
            if (callCount == 2) {
              return Uint8List.fromList(utf8.encode('{broken'));
            }
            final snap = _detailedSnapshot(0);
            return Uint8List.fromList(
              utf8.encode(
                jsonEncode({
                  'revision': 'v1',
                  'next': 1,
                  'dates': [snap['dateKey']],
                  'snapshots': [snap],
                }),
              ),
            );
          });
      final history = await store.loadHistory();
      expect(callCount, 2);
      expect(history.snapshotCount, 1);
      expect(history.latest!.tracks.single.title, '夜の音楽 🎵 5');
    },
  );

  test('reports a failed native mutation', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => false);

    await expectLater(
      store.clearHistory(),
      throwsA(
        isA<PlatformException>().having(
          (error) => error.code,
          'code',
          'snapshot_store_failed',
        ),
      ),
    );
  });
}

Map<String, Object?> _detailedSnapshot(int index) {
  final capturedAt = DateTime(2026).add(Duration(days: index));
  return <String, Object?>{
    'dateKey': snapshotDateKey(capturedAt),
    'capturedAtMillis': capturedAt.millisecondsSinceEpoch,
    'source': 'foreground',
    'trackCount': 1,
    'totalPlayCount': index + 3,
    'totalSkipCount': index,
    'totalListeningSeconds': (index + 3) * 201,
    'filterSignature': 'profile-日本語',
    'tracks': <Object?>[
      <String, Object?>{
        'id': 'track-$index',
        'title': '夜の音楽 🎵 $index',
        'artist': 'アーティスト',
        'albumTitle': 'Album 漢字',
        'playCount': index + 3,
        'skipCount': index,
        'listeningSeconds': (index + 3) * 201,
        'lastPlayedAtMillis': capturedAt.millisecondsSinceEpoch,
      },
    ],
  };
}

Map<String, Object?> _snapshotWithManyTracks(int dayOffset, int trackCount) {
  final capturedAt = DateTime(2026, 7, 2 + dayOffset);
  return <String, Object?>{
    'dateKey': snapshotDateKey(capturedAt),
    'capturedAtMillis': capturedAt.millisecondsSinceEpoch,
    'source': 'foreground',
    'trackCount': trackCount,
    'totalPlayCount': trackCount * 3,
    'totalSkipCount': 0,
    'totalListeningSeconds': trackCount * 540,
    'tracks': <Object?>[
      for (var index = 0; index < trackCount; index++)
        <String, Object?>{
          'id': 'large-$dayOffset-$index',
          'title': '曲 🎼 $index',
          'artist': '歌手',
          'albumTitle': 'アルバム',
          'playCount': 3,
          'skipCount': index,
          'listeningSeconds': 540,
          'lastPlayedAtMillis': capturedAt.millisecondsSinceEpoch,
        },
    ],
  };
}

Map<String, Object?> _snapshotJson({
  required DateTime capturedAt,
  required int playCount,
  required bool includeTracks,
}) {
  return <String, Object?>{
    'dateKey': snapshotDateKey(capturedAt),
    'capturedAtMillis': capturedAt.millisecondsSinceEpoch,
    'source': 'foreground',
    'trackCount': 1,
    'totalPlayCount': playCount,
    'totalSkipCount': 0,
    'totalListeningSeconds': playCount * 180,
    if (includeTracks)
      'tracks': <Object?>[
        <String, Object?>{
          'id': 'track-1',
          'title': 'Track',
          'artist': 'Artist',
          'albumTitle': 'Album',
          'playCount': playCount,
          'skipCount': 0,
          'listeningSeconds': playCount * 180,
        },
      ],
    'filterSignature': 'profile-a',
  };
}
