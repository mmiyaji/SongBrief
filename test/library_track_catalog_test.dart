import 'package:flutter_test/flutter_test.dart';
import 'package:songbrief/src/data/music_stats_repository.dart';
import 'package:songbrief/src/domain/library_track.dart';

LibraryTrack _track(String id, {String? storeId, String? title}) =>
    LibraryTrack(
      id: id,
      title: title ?? 'Song $id',
      artist: 'Artist $id',
      albumTitle: 'Album $id',
      appleMusicStoreId: storeId,
      duration: const Duration(minutes: 3),
      playCount: 4,
      skipCount: 0,
      isCloudItem: true,
    );

void main() {
  test('catalog ID finds library track despite different service metadata', () {
    final libraryTrack = _track('native', storeId: ' 12345 ');
    final catalog = LibraryTrackCatalog()..replace([libraryTrack]);
    expect(
      catalog.match(_track('musickit:12345', storeId: '12345')),
      same(libraryTrack),
    );
  });

  for (final invalidId in <String?>[
    null,
    '',
    '   ',
    '0',
    ' 0 ',
    '000',
    'i.library-song',
    'musickit:123',
  ]) {
    test('invalid catalog ID "$invalidId" does not join unrelated songs', () {
      final catalog = LibraryTrackCatalog()
        ..replace([_track('native', storeId: invalidId)]);
      expect(catalog.match(_track('external', storeId: invalidId)), isNull);
    });
  }

  test('native identity takes precedence over a catalog alias', () {
    final native = _track('native', storeId: '123');
    final other = _track('other', storeId: '456');
    final catalog = LibraryTrackCatalog()..replace([native, other]);
    expect(catalog.match(_track('native', storeId: '456')), same(native));
  });

  test('replacing library clears stale catalog IDs', () {
    final catalog = LibraryTrackCatalog()
      ..replace([_track('native', storeId: '123')]);
    catalog.replace([_track('new', storeId: '456')]);
    expect(catalog.match(_track('external', storeId: '123')), isNull);
  });

  test('playback match does not override a supplied catalog ID', () {
    final album = _track('native-album', storeId: '456', title: 'Same Song');
    final catalog = LibraryTrackCatalog()..replace([album]);
    final single = LibraryTrack(
      id: 'catalog-123',
      title: 'Same Song',
      artist: album.artist,
      albumTitle: album.albumTitle,
      appleMusicStoreId: '123',
      duration: album.duration,
      playCount: 0,
      skipCount: 0,
      isCloudItem: true,
    );
    expect(catalog.matchPlaybackTrack(single), isNull);
  });

  test('playback metadata fallback requires one matching known album', () {
    final album = _track('native-album', title: 'Same Song');
    final single = LibraryTrack(
      id: 'native-single',
      title: album.title,
      artist: album.artist,
      albumTitle: 'Single',
      duration: album.duration,
      playCount: 0,
      skipCount: 0,
      isCloudItem: false,
    );
    final catalog = LibraryTrackCatalog()..replace([album, single]);
    final catalogTrack = LibraryTrack(
      id: 'catalog-track',
      title: album.title,
      artist: album.artist,
      albumTitle: album.albumTitle,
      duration: album.duration,
      playCount: 0,
      skipCount: 0,
      isCloudItem: true,
    );
    expect(catalog.matchPlaybackTrack(catalogTrack), same(album));
  });
}
