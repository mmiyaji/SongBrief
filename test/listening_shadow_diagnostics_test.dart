import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/data/listening_diagnostics.dart';
import 'package:songbrief/src/domain/library_snapshot.dart';
import 'package:songbrief/src/domain/library_track.dart';

TrackCounterSnapshot counter(
  String id,
  int n,
  DateTime time, {
  String album = 'Album',
}) => TrackCounterSnapshot(
  id: id,
  title: 'Song',
  artist: 'Artist',
  albumTitle: album,
  playCount: n,
  skipCount: 0,
  listeningSeconds: n * 180,
  lastPlayedAt: time,
);
DailyLibrarySnapshot snap(
  int day,
  List<TrackCounterSnapshot> tracks, {
  String? profile,
}) => DailyLibrarySnapshot(
  dateKey: '2026-11-$day',
  capturedAt: DateTime.utc(2026, 11, day, 23),
  source: day == 26 ? 'background' : 'foreground',
  trackCount: tracks.length,
  totalPlayCount: 0,
  totalSkipCount: 0,
  totalListeningSeconds: 0,
  tracks: tracks,
  filterSignature: profile,
);
Map<String, dynamic> report(
  List<DailyLibrarySnapshot> s, {
  bool private = true,
}) => jsonDecode(
  buildListeningDiagnostics(
    history: SnapshotHistory(snapshots: s),
    rawEvents: [],
    countedEvents: [],
    includePrivateDetails: private,
  ),
) as Map<String, dynamic>;
Map<String, dynamic> shadow(Map<String, dynamic> r) =>
    ((r['intervals'] as List).single
            as Map<String, dynamic>)['shadowComparison']
        as Map<String, dynamic>;

void main() {
  final t = DateTime.utc(2026, 11, 25);
  test('shadow pairs keep both counter models for one replica pair', () {
    // Replica IDs of one song mirror a shared counter, so the native total
    // follows the shared model. The pair still reports both hypotheses.
    final before = snap(26, [counter('a', 10, t), counter('b', 10, t)]);
    final after = snap(27, [counter('a', 11, t), counter('b', 11, t)]);
    for (final truePlays in [1, 2]) {
      final r = report([before, after]);
      final interval = (r['intervals'] as List).single as Map<String, dynamic>;
      expect(interval['previousSource'], 'background');
      expect(interval['currentSource'], 'foreground');
      expect(
        interval['previousCapturedAtEpochMillis'],
        before.capturedAt.millisecondsSinceEpoch,
      );
      expect(
        interval['currentCapturedAtEpochMillis'],
        after.capturedAt.millisecondsSinceEpoch,
      );
      expect(interval['nativePlayDelta'], 1);
      final comparison = shadow(r);
      expect(comparison['deviceProvenanceAvailable'], false);
      expect(comparison['perTrackObservationTimeAvailable'], false);
      expect(comparison['meaning'], contains('shared model'));
      expect(interval['perIdPlayDelta'], 2);
      final pair = (comparison['pairs'] as List).single as Map<String, dynamic>;
      expect(pair['status'], 'ambiguous');
      expect(pair['independentCounterModelDelta'], 2);
      expect(pair['sharedCounterModelDelta'], 1);
      expect([1, 2], contains(truePlays));
      expect(before.tracks.map((v) => v.playCount), [10, 10]);
      expect(after.tracks.map((v) => v.playCount), [11, 11]);
    }
  });
  test('late mirror is excluded from the native total', () {
    final before = snap(26, [counter('a', 11, t), counter('b', 10, t)]);
    final after = snap(27, [counter('a', 11, t), counter('b', 11, t)]);
    final r = report([before, after]);
    expect((r['intervals'] as List).single['nativePlayDelta'], 0);
    expect((r['intervals'] as List).single['perIdPlayDelta'], 1);
    final pair = (shadow(r)['pairs'] as List).single;
    expect(pair['independentCounterModelDelta'], 1);
    expect(pair['sharedCounterModelDelta'], 0);
    expect(pair['before'][1]['trackId'], 'b');
    expect(pair['after'][1]['playCount'], 11);
  });
  test('missing baseline, duplicate ID, different album and filter are never shadow-matched', () {
    final before = snap(26, [counter('a', 10, t)]);
    final after = snap(27, [counter('a', 11, t), counter('b', 11, t)]);
    expect(shadow(report([before, after]))['pairs'], isEmpty);
    final duplicateBefore = snap(26, [
      counter('a', 10, t),
      counter('a', 9, t),
      counter('b', 10, t),
    ]);
    expect(shadow(report([duplicateBefore, after]))['pairs'], isEmpty);
    final different = snap(27, [
      counter('a', 11, t),
      counter('b', 11, t, album: 'Other'),
    ]);
    final baseline = snap(26, [counter('a', 10, t), counter('b', 10, t)]);
    expect(shadow(report([baseline, different]))['pairs'], isEmpty);
    final mismatch = snap(27, [
      counter('a', 11, t),
      counter('b', 11, t),
    ], profile: 'different');
    expect(shadow(report([baseline, mismatch]))['pairs'], isEmpty);
    expect(shadow(report([baseline, mismatch]))['nativePlayDelta'], isNull);
  });
  test('private details are excluded unless explicitly requested', () {
    final r = report([
      snap(26, [counter('a', 10, t)]),
      snap(27, [counter('a', 11, t)]),
    ], private: false);
    final interval = (r['intervals'] as List).single as Map<String, dynamic>;
    expect(interval.containsKey('shadowComparison'), false);
    expect(interval.containsKey('previousSource'), false);
  });
  test('private export marks this device IDs and time zone', () {
    LibraryTrack own(String id) => LibraryTrack(
      id: id,
      title: 'Song',
      artist: 'Artist',
      albumTitle: 'Album',
      duration: const Duration(minutes: 3),
      playCount: 11,
      skipCount: 0,
      isCloudItem: false,
    );
    final generatedAt = DateTime(2026, 11, 29, 12);
    String export(List<LibraryTrack> library) => buildListeningDiagnostics(
      history: SnapshotHistory(
        snapshots: [
          snap(26, [counter('a', 10, t), counter('b', 10, t)]),
          snap(27, [counter('a', 11, t), counter('b', 10, t)]),
        ],
      ),
      rawEvents: [],
      countedEvents: [],
      generatedAt: generatedAt,
      includePrivateDetails: true,
      libraryTracks: library,
    );
    final r = jsonDecode(export([own('a')])) as Map<String, dynamic>;
    expect(r['formatVersion'], 2);
    expect(r['timeZoneOffsetMinutes'], generatedAt.timeZoneOffset.inMinutes);
    final device = r['thisDevice'] as Map<String, dynamic>;
    expect(device['libraryTrackCount'], 1);
    expect(device['libraryFingerprint'], hasLength(12));
    final other = jsonDecode(export([own('b')])) as Map<String, dynamic>;
    expect(
      (other['thisDevice'] as Map)['libraryFingerprint'],
      isNot(device['libraryFingerprint']),
    );
    final interval = (r['intervals'] as List).single as Map<String, dynamic>;
    expect(interval['previousThisDeviceTrackCount'], 1);
    expect(interval['currentThisDeviceTrackCount'], 1);
    final change = (interval['trackChanges'] as List).single as Map;
    expect(change['trackId'], 'a');
    expect(change['onThisDevice'], true);
    expect(shadow(r)['deviceProvenanceAvailable'], true);
  });
}
