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

  test('libraryLabels keeps known tabs and trims the wording', () {
    final info = SourceInfo.fromJson({
      'id': 'p',
      'name': 'P',
      'libraryLabels': {
        'tracks': {
          'title': ' My Stations ',
          'empty': 'No stations yet',
          'hint': 'Tap the heart',
        },
        'albums': {'title': 'Shows'},
        'nonsense': {'title': 'Ignored'},
        'artists': 'not a map',
      },
    });
    expect(info.libraryLabels.keys, unorderedEquals(['tracks', 'albums']));
    final tracks = info.libraryLabels['tracks']!;
    expect(tracks.title, 'My Stations');
    expect(tracks.empty, 'No stations yet');
    expect(tracks.hint, 'Tap the heart');
    expect(info.libraryLabels['albums']!.empty, '');
    expect(SourceInfo.fromJson({'id': 'p', 'name': 'P'}).libraryLabels, {});
  });

  test('libraryLabels sorts keeps the chosen options and their names', () {
    final info = SourceInfo.fromJson({
      'id': 'p',
      'name': 'P',
      'libraryLabels': {
        'tracks': {
          'sorts': {'added': '', 'title': null, 'album': ' Country '},
        },
        'albums': {'title': 'Shows'},
      },
    });
    expect(info.libraryLabels['tracks']!.sorts, {
      'added': '',
      'title': '',
      'album': 'Country',
    });
    expect(info.libraryLabels['albums']!.sorts, isNull);
  });

  test('queue defaults to shown and only false hides it', () {
    SourceInfo info(Object? v) =>
        SourceInfo.fromJson({'id': 'p', 'name': 'P', 'queue': v});
    expect(SourceInfo.fromJson({'id': 'p', 'name': 'P'}).queue, isTrue);
    expect(info(true).queue, isTrue);
    expect(info('no').queue, isTrue);
    expect(info(false).queue, isFalse);
  });

  test('live streams are never cached', () {
    final json = {'url': 'https://radio.example/stream', 'type': 'mp3'};
    expect(AudioDiskCache.isCacheable(AudioStream.fromJson(json)), isTrue);
    final live = AudioStream.fromJson({...json, 'live': true});
    expect(live.live, isTrue);
    expect(AudioDiskCache.isCacheable(live), isFalse);
  });
}
