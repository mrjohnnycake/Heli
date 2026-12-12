import 'package:flutter_test/flutter_test.dart';
import 'package:yesplaymusic/cache/audio_cache.dart';
import 'package:yesplaymusic/music/models.dart';
import 'package:yesplaymusic/music/source.dart';

class _Plugin extends Source {
  _Plugin(this.ops, [Map<String, Object?> manifest = const {}])
    : info = SourceInfo.fromJson({'id': 'p', 'name': 'P', ...manifest});

  @override
  final SourceInfo info;

  @override
  final Set<String> ops;
}

void main() {
  group('libraryKinds', () {
    test('inferred from the exported functions', () {
      expect(_Plugin({Op.search}).libraryKinds, isEmpty);
      expect(_Plugin({Op.library}).libraryKinds, {
        SearchKind.tracks,
        SearchKind.albums,
        SearchKind.artists,
      });
      expect(_Plugin({Op.liked}).libraryKinds, {
        SearchKind.tracks,
        SearchKind.artists,
      });
      expect(_Plugin({Op.savedAlbums, Op.playlists}).libraryKinds, {
        SearchKind.albums,
        SearchKind.artists,
        SearchKind.playlists,
      });
    });

    test('a declared list narrows the inferred tabs', () {
      expect(
        _Plugin(
          {Op.liked},
          {
            'libraryKinds': ['tracks'],
          },
        ).libraryKinds,
        {SearchKind.tracks},
      );
      // Declaring a tab the plugin can't fill doesn't show it
      expect(
        _Plugin(
          {Op.liked},
          {
            'libraryKinds': ['tracks', 'playlists', 'nonsense'],
          },
        ).libraryKinds,
        {SearchKind.tracks},
      );
      // An empty list hides the library
      expect(
        _Plugin({Op.library}, {'libraryKinds': <String>[]}).libraryKinds,
        isEmpty,
      );
    });
  });

  test('live streams are never cached', () {
    final json = {'url': 'https://radio.example/stream', 'type': 'mp3'};
    expect(AudioDiskCache.isCacheable(AudioStream.fromJson(json)), isTrue);
    final live = AudioStream.fromJson({...json, 'live': true});
    expect(live.live, isTrue);
    expect(AudioDiskCache.isCacheable(live), isFalse);
  });
}
