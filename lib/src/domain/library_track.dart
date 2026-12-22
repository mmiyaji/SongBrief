class LibraryTrack {
  const LibraryTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.albumTitle,
    required this.duration,
    required this.playCount,
    required this.skipCount,
    required this.isCloudItem,
    this.albumArtist,
    this.genre,
    this.artworkAsset,
    this.appleMusicStoreId,
    this.appleMusicUrl,
    this.releaseDate,
    this.lastPlayedAt,
    this.lastPlayedAtIsObservation = false,
    this.lyrics,
    this.playlistNames = const <String>[],
  });

  final String id;
  final String title;
  final String artist;
  final String albumTitle;
  final String? albumArtist;
  final String? genre;
  final String? artworkAsset;
  final String? appleMusicStoreId;
  final String? appleMusicUrl;
  final DateTime? releaseDate;
  final Duration duration;
  final int playCount;
  final int skipCount;
  final DateTime? lastPlayedAt;

  /// Display-only evidence date from an observation, not an exact playback time.
  final bool lastPlayedAtIsObservation;
  final bool isCloudItem;
  final String? lyrics;
  final List<String> playlistNames;

  int get listeningSeconds => duration.inSeconds * playCount;

  LibraryTrack copyWith({
    String? id,
    int? playCount,
    int? skipCount,
    DateTime? lastPlayedAt,
    bool clearLastPlayedAt = false,
    bool? lastPlayedAtIsObservation,
    String? appleMusicUrl,
  }) {
    return LibraryTrack(
      id: id ?? this.id,
      title: title,
      artist: artist,
      albumTitle: albumTitle,
      albumArtist: albumArtist,
      genre: genre,
      artworkAsset: artworkAsset,
      appleMusicStoreId: appleMusicStoreId,
      appleMusicUrl: appleMusicUrl ?? this.appleMusicUrl,
      releaseDate: releaseDate,
      duration: duration,
      playCount: playCount ?? this.playCount,
      skipCount: skipCount ?? this.skipCount,
      lastPlayedAt: clearLastPlayedAt
          ? null
          : lastPlayedAt ?? this.lastPlayedAt,
      lastPlayedAtIsObservation:
          !clearLastPlayedAt &&
          (lastPlayedAtIsObservation ?? this.lastPlayedAtIsObservation),
      isCloudItem: isCloudItem,
      lyrics: lyrics,
      playlistNames: playlistNames,
    );
  }

  factory LibraryTrack.fromPlatformMap(Map<Object?, Object?> map) {
    return LibraryTrack(
      id: _readString(map, 'id', fallback: 'unknown'),
      title: _readString(map, 'title', fallback: 'Untitled'),
      artist: _readString(map, 'artist', fallback: 'Unknown Artist'),
      albumTitle: _readString(map, 'albumTitle', fallback: 'Unknown Album'),
      albumArtist: _readNullableString(map, 'albumArtist'),
      genre: _readNullableString(map, 'genre'),
      appleMusicStoreId: _readNullableString(map, 'appleMusicStoreId'),
      appleMusicUrl: _readNullableString(map, 'appleMusicUrl'),
      releaseDate: _readDateTime(map, 'releaseDateMillis'),
      duration: Duration(seconds: _readInt(map, 'durationSeconds')),
      playCount: _readInt(map, 'playCount'),
      skipCount: _readInt(map, 'skipCount'),
      lastPlayedAt: _readDateTime(map, 'lastPlayedAtMillis'),
      isCloudItem: _readBool(map, 'isCloudItem'),
      lyrics: _readLyrics(map, 'lyrics'),
      playlistNames: _readStringList(map, 'playlistNames'),
    );
  }

  static String _readString(
    Map<Object?, Object?> map,
    String key, {
    required String fallback,
  }) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return fallback;
  }

  static String? _readNullableString(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is String && value.trim().isNotEmpty) {
      return value.trim();
    }
    return null;
  }

  static String? _readLyrics(Map<Object?, Object?> map, String key) {
    final value = _readNullableString(map, key);
    if (value == null) {
      return null;
    }
    final normalized = value.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final trimmed = normalized.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static int _readInt(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is int) {
      return value;
    }
    if (value is double) {
      return value.round();
    }
    return 0;
  }

  static bool _readBool(Map<Object?, Object?> map, String key) {
    final value = map[key];
    return value is bool && value;
  }

  static DateTime? _readDateTime(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is int && value > 0) {
      return DateTime.fromMillisecondsSinceEpoch(value);
    }
    if (value is double && value > 0) {
      return DateTime.fromMillisecondsSinceEpoch(value.round());
    }
    return null;
  }

  static List<String> _readStringList(Map<Object?, Object?> map, String key) {
    final value = map[key];
    if (value is! Iterable) {
      return const <String>[];
    }

    final names = <String>{};
    for (final item in value) {
      if (item is! String) {
        continue;
      }
      final trimmed = item.trim();
      if (trimmed.isNotEmpty) {
        names.add(trimmed);
      }
    }

    if (names.isEmpty) {
      return const <String>[];
    }

    final sorted = names.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return List.unmodifiable(sorted);
  }
}

/// Returns a usable numeric Apple Music catalog ID, excluding player/library IDs.
String? validAppleMusicCatalogId(String? value) {
  final id = value?.trim();
  if (id == null || !RegExp(r'^[0-9]+$').hasMatch(id)) return null;
  final numeric = BigInt.tryParse(id);
  return numeric == null || numeric == BigInt.zero ? null : numeric.toString();
}

/// Catalog and player IDs differ; compare metadata without merging distinct albums.
bool sameHistoryTrack(LibraryTrack a, LibraryTrack b) {
  if (a.id == b.id) return true;
  final storeId = validAppleMusicCatalogId(a.appleMusicStoreId);
  final otherStoreId = validAppleMusicCatalogId(b.appleMusicStoreId);
  if (storeId != null && otherStoreId != null) return storeId == otherStoreId;
  String normalized(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (normalized(a.title) != normalized(b.title) ||
      normalized(a.artist) != normalized(b.artist)) {
    return false;
  }
  final aAlbum = normalized(a.albumTitle);
  final bAlbum = normalized(b.albumTitle);
  return aAlbum.isEmpty ||
      bAlbum.isEmpty ||
      aAlbum == 'unknown album' ||
      bAlbum == 'unknown album' ||
      aAlbum == bAlbum;
}

bool isWeakNowPlayingHistoryId(String id) => id.startsWith('now-playing:');

String knownHistoryAlbum(LibraryTrack track) {
  final album = track.albumTitle.trim().toLowerCase().replaceAll(
    RegExp(r'\s+'),
    ' ',
  );
  return album == 'unknown album' ? '' : album;
}

(String, String?, String?) historyReleaseIdentity(LibraryTrack track) {
  final catalog = validAppleMusicCatalogId(track.appleMusicStoreId);
  return (
    track.id,
    catalog,
    catalog == null && isWeakNowPlayingHistoryId(track.id)
        ? knownHistoryAlbum(track)
        : null,
  );
}

bool hasSameReplayTrackId(LibraryTrack first, LibraryTrack second) {
  if (first.id != second.id) return false;
  if (!isWeakNowPlayingHistoryId(first.id)) return true;
  final album = knownHistoryAlbum(first);
  return album.isNotEmpty && album == knownHistoryAlbum(second);
}

/// Keeps the first (newest) representative without comparing every song with
/// every preceding song. Unknown albums match any album of the same song.
List<LibraryTrack> uniqueHistoryTracks(
  Iterable<LibraryTrack> tracks, {
  bool preserveVerifiedReleases = false,
}) {
  String normalize(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  final rows = preserveVerifiedReleases
      ? tracks.toList(growable: false)
      : tracks;
  final releasesByAlbum = <(String, String, String), Set<String>>{};
  if (preserveVerifiedReleases) {
    for (final row in rows) {
      final store = validAppleMusicCatalogId(row.appleMusicStoreId);
      final album = knownHistoryAlbum(row);
      if (store != null && album.isNotEmpty) {
        final key = (normalize(row.artist), normalize(row.title), album);
        releasesByAlbum.putIfAbsent(key, () => <String>{}).add(store);
      }
    }
  }
  final ids = <(String, String)>{};
  final storeIds = <String>{};
  final albumsBySong = <(String, String), Set<String>>{};
  final albumsWithoutStoreId = <(String, String), Set<String>>{};
  final result = <LibraryTrack>[];
  for (final track in rows) {
    final storeId = validAppleMusicCatalogId(track.appleMusicStoreId);
    final weak =
        preserveVerifiedReleases && isWeakNowPlayingHistoryId(track.id);
    final album = knownHistoryAlbum(track);
    final identityHint = preserveVerifiedReleases
        ? storeId ?? (weak ? album : '')
        : '';
    final idKey = (track.id, identityHint);
    if (ids.contains(idKey)) continue;
    if (storeId != null && storeIds.contains(storeId)) continue;
    final key = (normalize(track.artist), normalize(track.title));
    final albums = storeId == null
        ? albumsBySong[key]
        : albumsWithoutStoreId[key];
    final verifiedRelease = preserveVerifiedReleases && storeId != null;
    // A newer untagged row may represent a release only if its album is
    // known and this is the one independently identified release for it.
    if (verifiedRelease &&
        album.isNotEmpty &&
        releasesByAlbum[(key.$1, key.$2, album)]?.length == 1 &&
        albumsWithoutStoreId[key]?.contains(album) == true) {
      continue;
    }
    if (!verifiedRelease &&
        albums != null &&
        (album.isEmpty ||
            (!preserveVerifiedReleases && albums.contains('')) ||
            albums.contains(album))) {
      continue;
    }
    ids.add(idKey);
    if (storeId != null) storeIds.add(storeId);
    albumsBySong.putIfAbsent(key, () => <String>{}).add(album);
    if (storeId == null) {
      albumsWithoutStoreId.putIfAbsent(key, () => <String>{}).add(album);
    }
    result.add(track);
  }
  return List.unmodifiable(result);
}
