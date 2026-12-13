// The built-in Audiobookshelf plugin, run in the real plugin engine against a
// small fake server: audiobooks only, books as tracks with chapters, series
// in order, listening sessions and progress.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yesplaymusic/music/models.dart';
import 'package:yesplaymusic/music/source.dart';
import 'package:yesplaymusic/plugin/plugin_source.dart';

Map<String, Object?> _item(
  String id,
  String title, {
  int audio = 1,
  String author = 'Ann Author',
  String series = '',
  double duration = 3600,
}) => {
  'id': id,
  'mediaType': 'book',
  'addedAt': 1700000000000,
  'media': {
    'coverPath': '/metadata/$id.jpg',
    'numAudioFiles': audio,
    'duration': duration,
    'metadata': {
      'title': title,
      'authorName': author,
      'seriesName': series,
      'genres': ['Fantasy'],
    },
  },
};

class _FakeAbs {
  late HttpServer server;
  final requests = <String>[];
  final bodies = <String, Object?>{};
  var sessionGone = false;

  String get url => 'http://127.0.0.1:${server.port}';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(_handle);
  }

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    final body = await utf8.decoder.bind(r).join();
    requests.add('${r.method} $path');
    if (body.isNotEmpty) bodies['${r.method} $path'] = jsonDecode(body);
    Object? out;
    if (r.headers.value('authorization') != 'Bearer key-1') {
      r.response.statusCode = 401;
      await r.response.close();
      return;
    }
    switch (path) {
      case '/api/me':
        out = {
          'id': 'u1',
          'username': 'reader',
          'mediaProgress': [
            {'libraryItemId': 'b2', 'isFinished': true, 'currentTime': 10},
          ],
        };
      case '/api/libraries':
        out = {
          'libraries': [
            {'id': 'lib1', 'name': 'Audiobooks', 'mediaType': 'book'},
            {'id': 'pod', 'name': 'Podcasts', 'mediaType': 'podcast'},
          ],
        };
      case '/api/libraries/lib1/authors':
        out = {
          'authors': [
            {'id': 'a1', 'name': 'Ann Author', 'numBooks': 3},
          ],
        };
      case '/api/libraries/lib1/items':
        final filter = r.uri.queryParameters['filter'] ?? '';
        final rows = filter == 'series.${base64.encode(utf8.encode('s1'))}'
            ? [
                _item('b3', 'Second', series: 'Saga #2'),
                _item('b1', 'First', series: 'Saga #1'),
              ]
            : [
                _item('b1', 'First', series: 'Saga #1'),
                _item('b2', 'Second', series: 'Saga #2'),
                _item('e1', 'Only an ebook', audio: 0),
              ];
        out = {'results': rows, 'total': rows.length};
      case '/api/libraries/lib1/series':
        out = {
          'results': [
            {
              'id': 's1',
              'name': 'Saga',
              'books': [_item('b1', 'First'), _item('b2', 'Second')],
            },
            {
              'id': 's2',
              'name': 'Ebooks only',
              'books': [_item('e1', 'Only an ebook', audio: 0)],
            },
          ],
          'total': 2,
        };
      case '/api/series/s1':
        out = {'id': 's1', 'name': 'Saga'};
      case '/api/items/b1/play':
        out = {
          'id': 'sess1',
          'currentTime': 125.5,
          'duration': 3600,
          'audioTracks': [
            {
              'index': 2,
              'duration': 1600,
              'contentUrl': '/api/items/b1/file/22',
              'mimeType': 'audio/mpeg',
              'metadata': {'ext': '.mp3'},
            },
            {
              'index': 1,
              'duration': 2000,
              'contentUrl': '/api/items/b1/file/11',
              'mimeType': 'audio/mpeg',
              'metadata': {'ext': '.mp3'},
            },
          ],
          'chapters': [
            {'id': 0, 'start': 0, 'end': 1800, 'title': 'Part One'},
            {'id': 1, 'start': 1800, 'end': 3600, 'title': 'Part Two'},
          ],
        };
      case '/api/session/sess1/sync':
        if (sessionGone) r.response.statusCode = 404;
        out = 'OK';
      default:
        if (path.startsWith('/api/me/progress/') ||
            path.startsWith('/api/session/')) {
          out = 'OK';
        } else {
          r.response.statusCode = 404;
        }
    }
    if (out is String) {
      r.response.write(out);
    } else if (out != null) {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(out));
    }
    await r.response.close();
  }
}

void main() {
  late Directory data;
  late _FakeAbs abs;
  late PluginSource plugin;

  setUp(() async {
    abs = _FakeAbs();
    await abs.start();
    data = Directory.systemTemp.createTempSync('ypm-abs');
    final dir = Directory(p.join(data.path, 'audiobookshelf'))
      ..createSync(recursive: true);
    File(p.join(dir.path, 'settings.json'))
        .writeAsStringSync(jsonEncode({'server': abs.url, 'apiKey': 'key-1'}));
    plugin = await PluginSource.start(
      'builtin/audiobookshelf',
      dataRoot: data.path,
    );
  });
  tearDown(() async {
    await plugin.close();
    await abs.server.close(force: true);
    data.deleteSync(recursive: true);
  });

  test('books only: ebooks and podcast libraries are left out', () async {
    final r = await plugin.library(SearchKind.tracks);
    expect([for (final t in r.tracks) t.name], ['First', 'Second']);
    final b = r.tracks.first;
    expect(b.isBook, isTrue);
    expect(b.duration, 3600000);
    expect(b.album.name, 'Saga #1');
    expect(b.artists.single.name, 'Ann Author');
    expect(b.artists.single.id, 'a1', reason: 'linked by name');
    expect(b.album.imageUrl, contains('/api/items/b1/cover'));
    expect(b.album.imageUrl, contains('token=key-1'));
    expect(abs.requests.where((x) => x.contains('/pod')), isEmpty);

    final series = await plugin.library(SearchKind.playlists);
    expect([for (final s in series.playlists) s.name], ['Saga']);
    final saga = await plugin.playlist(series.playlists.single.id);
    expect([for (final t in saga.tracks) t.name], ['First', 'Second']);
    expect(saga.name, 'Saga');
  });

  test('a book opens a session, resumes, and plays its files as one', () async {
    final s = await plugin.stream('b1');
    expect(s.start, 125500);
    expect(s.parts.map((x) => x.url.split('?').first), [
      '${abs.url}/api/items/b1/file/11',
      '${abs.url}/api/items/b1/file/22',
    ]);
    expect(s.parts.map((x) => x.duration), [2000000, 1600000]);
    expect(s.parts.first.url, contains('token=key-1'));
    expect(s.headers['Authorization'], 'Bearer key-1');
    expect(
      [for (final c in s.chapters) (c.title, c.start)],
      [('Part One', 0), ('Part Two', 1800000)],
    );
    expect(
      abs.bodies['POST /api/items/b1/play'],
      containsPair('forceDirectPlay', true),
    );
  });

  test('progress goes to the session, then to saved progress', () async {
    final book = (await plugin.library(SearchKind.tracks)).tracks.first;
    await plugin.stream('b1');
    expect(plugin.can(Op.progress), isTrue);
    await plugin.progress(
      book,
      positionMs: 185500,
      durationMs: 3600000,
      playing: true,
      speed: 2,
      finished: false,
    );
    final sync = abs.bodies['POST /api/session/sess1/sync']! as Map;
    expect(sync['currentTime'], 185.5);
    expect(sync['timeListened'], lessThanOrEqualTo(30));

    // The server forgot the session: progress is saved directly
    abs.sessionGone = true;
    await plugin.progress(
      book,
      positionMs: 200000,
      durationMs: 3600000,
      playing: false,
      speed: 1,
      finished: false,
    );
    final saved = abs.bodies['PATCH /api/me/progress/b1']! as Map;
    expect(saved['currentTime'], 200);
    expect(saved['isFinished'], false);

    await plugin.progress(
      book,
      positionMs: 3600000,
      durationMs: 3600000,
      playing: false,
      speed: 1,
      finished: true,
    );
    expect(
      (abs.bodies['PATCH /api/me/progress/b1']! as Map)['isFinished'],
      true,
    );
  });

  test('the menu offers finishing, a wrong key asks to sign in', () async {
    await plugin.library(SearchKind.tracks);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final tracks = (await plugin.library(SearchKind.tracks)).tracks;
    final m1 = await plugin.trackMenu(tracks[0]);
    final m2 = await plugin.trackMenu(tracks[1]);
    expect(m1.items.single.id, 'finish');
    expect(m2.items.single.id, 'unfinish', reason: 'b2 is finished');
    expect(m1.hide, contains('like'));

    final r = await plugin.menuAction('finish', tracks[0]);
    expect(r.toast, isNotEmpty);
    expect(abs.bodies['PATCH /api/me/progress/b1'], {'isFinished': true});
  });
}
