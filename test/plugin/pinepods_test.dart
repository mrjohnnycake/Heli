// The built-in PinePods plugin, run in the real plugin engine against a small
// fake server: subscriptions as albums, Queue/Saved/History as lists,
// episodes resuming from the server and progress reported back.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:heli/music/models.dart';
import 'package:heli/music/source.dart';
import 'package:heli/plugin/plugin_source.dart';

Map<String, Object?> _ep(
  int id, {
  int podcast = 7,
  String title = 'Episode',
  int listen = 0,
  bool completed = false,
  bool downloaded = false,
  bool saved = false,
  bool youtube = false,
  int? queuePosition,
}) => {
  'podcastid': podcast,
  'podcastname': 'Tree Talk',
  'episodetitle': title,
  'episodepubdate': '2026-12-0${id % 9 + 1}T08:00:00',
  'episodedescription': '<p>About $title &amp; <b>more</b></p>',
  'episodeartwork': 'https://img.example/$id.jpg',
  'episodeurl': 'https://cdn.example/$id.mp3',
  'episodeduration': 1800,
  'listenduration': listen,
  'episodeid': id,
  'completed': completed,
  'saved': saved,
  'queued': queuePosition != null,
  'downloaded': downloaded,
  'is_youtube': youtube,
  'is_video': false,
  'queueposition': ?queuePosition,
};

// Per-podcast lists capitalize most of their field names and leave out the
// podcast id.
Map<String, Object?> _capitalized(Map<String, Object?> e) => {
  'podcastname': e['podcastname'],
  'Episodetitle': e['episodetitle'],
  'Episodepubdate': e['episodepubdate'],
  'Episodedescription': e['episodedescription'],
  'Episodeartwork': e['episodeartwork'],
  'Episodeurl': e['episodeurl'],
  'Episodeduration': e['episodeduration'],
  'Listenduration': e['listenduration'],
  'Episodeid': e['episodeid'],
  'Completed': e['completed'],
  'saved': e['saved'],
  'queued': e['queued'],
  'downloaded': e['downloaded'],
  'is_youtube': e['is_youtube'],
  'is_video': false,
};

class _FakePinePods {
  late HttpServer server;
  final requests = <String>[];
  final bodies = <String, Object?>{};
  var noProgressEndpoint = false;

  /// Episodes of podcast 7, as the server knows them now.
  final pod7 = [
    _ep(101, title: '763 - Newest', listen: 300),
    _ep(102, title: 'Downloaded one', downloaded: true),
    _ep(103, title: 'Done', listen: 1800, completed: true),
  ];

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
    if (r.headers.value('api-key') != 'key-1') {
      r.response.statusCode = 401;
      await r.response.close();
      return;
    }
    Object? out;
    switch (path) {
      case '/api/data/get_user':
        out = {'status': 'success', 'retrieved_id': 2};
      case '/api/data/user_details_id/2':
        out = {'UserID': 2, 'Fullname': 'Pat Listener', 'Username': 'pat'};
      case '/api/data/return_pods/2':
        out = {
          'pods': [
            {
              'podcastid': 9,
              'podcastname': 'Zebra Hour',
              'artworkurl': 'https://img.example/z.jpg',
              'episodecount': 0,
              'feedurl': 'https://z.example/feed',
              'author': 'Zed',
              'explicit': false,
            },
            {
              'podcastid': 7,
              'podcastname': 'Tree Talk',
              'artworkurl': 'https://img.example/t.jpg',
              'episodecount': 3,
              'feedurl': 'https://t.example/feed',
              'author': 'Ash Wood',
              'description': 'Trees, mostly.',
              'explicit': false,
            },
          ],
        };
      case '/api/data/podcast_episodes':
        expect(r.uri.queryParameters['user_id'], '2');
        out = {
          'episodes': r.uri.queryParameters['podcast_id'] == '7'
              ? pod7.map(_capitalized).toList()
              : [],
          'total': 3,
        };
      case '/api/data/return_episodes/2':
        out = {
          'episodes': [pod7[0], pod7[1]],
          'total': 2,
        };
      case '/api/data/get_queued_episodes':
        out = {
          'data': [
            _ep(102, title: 'Downloaded one', queuePosition: 2),
            _ep(101, title: 'Newest', queuePosition: 1),
          ],
        };
      case '/api/data/saved_episode_list/2':
        out = {
          'saved_episodes': [_ep(103, title: 'Done', saved: true)],
          'total': 1,
        };
      case '/api/data/user_history/2':
        out = {
          'data': [
            _ep(101, title: 'Newest', listen: 300),
            _ep(103, title: 'Done', listen: 1800, completed: true),
          ],
          'total': 2,
        };
      case '/api/data/progress':
        if (noProgressEndpoint) {
          r.response.statusCode = 404;
        } else {
          out = {'results': []};
        }
      default:
        if (r.method == 'POST' && path.startsWith('/api/data/')) {
          out = {'detail': 'ok'};
        } else {
          r.response.statusCode = 404;
        }
    }
    if (out != null) {
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(out));
    }
    await r.response.close();
  }
}

void main() {
  late Directory data;
  late _FakePinePods pine;
  late PluginSource plugin;

  Future<PluginSource> start({String key = 'key-1'}) async {
    final dir = Directory(p.join(data.path, 'pinepods'))
      ..createSync(recursive: true);
    File(p.join(dir.path, 'settings.json'))
        .writeAsStringSync(jsonEncode({'server': pine.url, 'apiKey': key}));
    return PluginSource.start('builtin/pinepods', dataRoot: data.path);
  }

  setUp(() async {
    pine = _FakePinePods();
    await pine.start();
    data = Directory.systemTemp.createTempSync('heli-pinepods');
    plugin = await start();
  });
  tearDown(() async {
    await plugin.close();
    await pine.server.close(force: true);
    data.deleteSync(recursive: true);
  });

  test('subscriptions are albums with their episodes', () async {
    expect((await plugin.account())?.name, 'Pat Listener');
    final pods = await plugin.library(SearchKind.albums);
    expect([for (final a in pods.albums) a.name], ['Tree Talk', 'Zebra Hour']);
    expect(pods.albums.first.id, '7');

    final page = await plugin.album('7');
    expect(page.album.name, 'Tree Talk');
    expect(
      [for (final t in page.tracks) t.name],
      ['Newest', 'Downloaded one', 'Done'],
    );
    final t = page.tracks.first;
    expect(t.episode, '763', reason: 'the number is split off the title');
    expect(page.tracks[1].episode, '');
    expect(t.id, '7-101');
    expect(t.kind, 'podcast');
    expect(t.isSpoken, isTrue);
    expect(t.duration, 1800000);
    expect(t.album.id, '7', reason: 'speed is remembered per podcast');
    expect(t.speedKey, 'pinepods:podcast:7');
    expect(t.artists.single.name, 'Ash Wood');
    expect(t.published, startsWith('2026-12-03'));
    expect(t.description, 'About 763 - Newest & more', reason: 'plain text');
  });

  test('Episodes, Queue, Saved and History', () async {
    final eps = await plugin.library(SearchKind.tracks);
    expect([for (final t in eps.tracks) t.id], ['7-101', '7-102']);
    expect(eps.tracks.first.album.name, 'Tree Talk');

    final lists = await plugin.library(SearchKind.playlists);
    expect(
      [for (final l in lists.playlists) l.id],
      ['queue', 'saved', 'history'],
    );
    final queue = await plugin.playlist('queue');
    expect(
      [for (final t in queue.tracks) t.name],
      ['Newest', 'Downloaded one'],
      reason: 'in queue order',
    );
    expect((await plugin.playlist('saved')).tracks.single.name, 'Done');
    expect((await plugin.playlist('history')).tracks.length, 2);

    final home = await plugin.home();
    expect(
      [for (final s in home.sections) s.title],
      ['Continue Listening', 'Up Next', 'New Episodes', 'Your Podcasts'],
    );
    expect(
      [for (final t in home.sections.first.tracks) t.name],
      ['Newest'],
      reason: 'finished episodes are not continued',
    );
  });

  test('an episode resumes from the server and joins the history', () async {
    final s = await plugin.stream('7-101');
    expect(s.url, 'https://cdn.example/101.mp3');
    expect(s.start, 300000);
    expect(s.type, 'mp3');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(pine.bodies['POST /api/data/record_podcast_history'], {
      'episode_id': 101,
      'episode_pos': 300,
      'user_id': 2,
      'is_youtube': false,
    });

    // Downloaded: from the server itself, with the key on the URL
    final d = await plugin.stream('7-102');
    final u = Uri.parse(d.url);
    expect(u.path, '/api/data/stream/102');
    expect(u.queryParameters['api_key'], 'key-1');
    expect(u.queryParameters['user_id'], '2');
    expect(d.start, 0);

    // Finished: starts over
    expect((await plugin.stream('7-103')).start, 0);
  });

  test('progress goes to /progress, or the older calls', () async {
    final t = (await plugin.album('7')).tracks.first;
    await plugin.stream(t.id);
    expect(plugin.can(Op.progress), isTrue);
    await plugin.progress(
      t,
      positionMs: 330000,
      durationMs: 1800000,
      playing: true,
      speed: 1.5,
      finished: false,
    );
    final sent = pine.bodies['POST /api/data/progress']! as Map;
    expect(sent['client'], 'desktop');
    final u = (sent['updates'] as List).single as Map;
    expect(u['episode_id'], 101);
    expect(u['position'], 330);
    expect(u['finished'], false);
    expect(u['listened'], lessThanOrEqualTo(20));

    pine.noProgressEndpoint = true;
    await plugin.progress(
      t,
      positionMs: 1800000,
      durationMs: 1800000,
      playing: false,
      speed: 1,
      finished: true,
    );
    expect(
      (pine.bodies['POST /api/data/record_listen_duration']!
          as Map)['listen_duration'],
      1800,
    );
    expect(pine.bodies['POST /api/data/mark_episode_completed'], {
      'episode_id': 101,
      'user_id': 2,
      'is_youtube': false,
    });
  });

  test('the menu marks, saves and queues episodes', () async {
    final tracks = (await plugin.album('7')).tracks;
    final m1 = await plugin.trackMenu(tracks[0]);
    expect([for (final i in m1.items) i.id], ['played', 'save', 'queue']);
    expect(m1.hide, containsAll(['like', 'artist']));
    final m3 = await plugin.trackMenu(tracks[2]);
    expect(m3.items.first.id, 'unplayed');

    final r = await plugin.menuAction('queue', tracks[0]);
    expect(r.toast, isNotEmpty);
    expect(pine.bodies['POST /api/data/queue_pod'], {
      'episode_id': 101,
      'user_id': 2,
      'is_youtube': false,
    });
    final again = await plugin.trackMenu(tracks[0]);
    expect(again.items.last.id, 'unqueue');
  });

  test('Test Connection and a wrong key', () async {
    expect(
      await plugin.testConnection({'server': pine.url, 'apiKey': 'key-1'}),
      contains('PinePods'),
    );
    await expectLater(
      plugin.testConnection({'server': pine.url, 'apiKey': 'nope'}),
      throwsA(anything),
    );
    await plugin.close();
    plugin = await start(key: 'nope');
    await expectLater(
      plugin.library(SearchKind.albums),
      throwsA(isA<SourceError>()),
    );
  });
}
