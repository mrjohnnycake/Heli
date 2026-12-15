import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:heli/data.dart';
import 'package:heli/music/eq.dart';
import 'package:heli/music/models.dart' as m;
import 'package:heli/music/player.dart';
import 'package:heli/music/source.dart';
import 'package:heli/plugin/plugin_source.dart';
import 'package:heli/state.dart';

class _Music extends Source {
  @override
  final info = const m.SourceInfo(id: 'music', name: 'Music');
  @override
  final ops = {Op.stream, Op.lyrics};

  Completer<m.Lyrics>? lyricsCompleter;
  m.Lyrics lyricsResult = const m.Lyrics();
  var failLyrics = false;

  @override
  Future<m.AudioStream> stream(String id, {String quality = 'high'}) async =>
      m.AudioStream(url: 'file:///music/$id.flac', type: 'flac');

  @override
  Future<m.Lyrics> lyrics(String id) {
    if (failLyrics) return Future.error(StateError('lyrics failed'));
    return lyricsCompleter?.future ?? Future.value(lyricsResult);
  }
}

class _Engine implements PlaybackEngine {
  @override
  Future<void> setRate(double rate) async {}
  @override
  void Function(Duration)? onPosition, onDuration;
  @override
  void Function(bool)? onPlaying;
  @override
  void Function()? onCompleted;
  @override
  void Function(String)? onError;
  @override
  void Function(String key)? onAdvanced;
  @override
  void Function(String key, String? title)? onStreamTitle;
  @override
  String? queuedKey;
  @override
  Duration duration = Duration.zero;

  void at(double seconds) {
    onDuration?.call(const Duration(seconds: 213));
    onPosition?.call(Duration(milliseconds: (seconds * 1000).round()));
  }

  @override
  Future<void> open(
    m.AudioStream s, {
    required String key,
    bool play = true,
    Duration? start,
    String rg = 'no',
    double gainDb = 0,
  }) async {}
  @override
  Future<void> queueNext(
    m.AudioStream s, {
    required String key,
    String rg = 'no',
    double gainDb = 0,
  }) async {}
  @override
  Future<void> dropQueued() async {}
  @override
  Future<void> setReplayGain(String rg, double gainDb) async {}
  @override
  Future<void> setEq(EqSettings s) async {}
  @override
  Future<void> play() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> seek(Duration d) async {}
  @override
  Future<Duration> readDuration() async => duration;
  @override
  Future<void> setVolume(double v) async {}
  @override
  Future<void> setFade(double f) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

Track _track(String id) => Track.of(
  m.Track(
    id: id,
    name: 'Song $id',
    source: 'music',
    artists: const [m.Artist(id: 'a', name: 'Artist')],
    album: const m.Album(
      id: 'al',
      name: 'Album',
      imageUrl: 'https://example.com/cover.jpg',
    ),
    duration: 213000,
    url: 'https://example.com/track',
  ),
);

Future<void> _tick([int ms = 360]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

Future<void> _until(bool Function() done, {String? why}) async {
  for (var i = 0; i < 200; i++) {
    if (done()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail(why ?? 'condition was not reached');
}

void _expectJsonSafe(Object? value) {
  expect(() => jsonEncode(value), returnsNormally);
  if (value is Map) {
    for (final e in value.entries) {
      expect(
        '${e.key}'.toLowerCase(),
        isNot(
          anyOf(
            'cookie',
            'cookies',
            'credentials',
            'settings',
            'storage',
            'queue',
          ),
        ),
      );
      _expectJsonSafe(e.value);
    }
  } else if (value is List) {
    for (final x in value) {
      _expectJsonSafe(x);
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState app;
  late _Music music;
  late _Engine engine;

  setUp(() {
    engine = _Engine();
    AppState.engineFactory = () => engine;
    app = AppState();
    app.clearQueue();
    music = _Music();
    app.sources.add(music);
  });

  tearDown(() async {
    await _tick(30);
    app.dispose();
    AppState.engineFactory = AudioEngine.new;
  });

  test(
    'playerStateSnapshot reports playing, paused and stopped state in ms',
    () {
      app.playList([_track('1')]);
      app.position = 62.34;
      final before = DateTime.now().millisecondsSinceEpoch;
      final playing = app.playerStateSnapshot();
      final after = DateTime.now().millisecondsSinceEpoch;

      expect(playing['playing'], true);
      expect(playing['position'], 62340);
      expect(playing['duration'], 213000);
      expect(playing['updatedAt'], inInclusiveRange(before, after));
      final track = playing['track'] as Map;
      expect(track['source'], 'music');
      expect(track['id'], '1');
      expect(track['duration'], 213000);
      expect((track['artists'] as List).single['name'], 'Artist');
      expect((track['album'] as Map)['name'], 'Album');
      _expectJsonSafe(playing);

      app.pause();
      final paused = app.playerStateSnapshot();
      expect(paused['playing'], false);
      expect(paused['position'], 62340);

      app.clearQueue();
      final stopped = app.playerStateSnapshot();
      expect(stopped['track'], isNull);
      expect(stopped['playing'], false);
      expect(stopped['position'], 0);
      expect(stopped.containsKey('duration'), isFalse);
      _expectJsonSafe(stopped);
    },
  );

  test(
    'streamTitle shows what a live stream has on air, for its track only',
    () async {
      app.playList([_track('1'), _track('2')]);
      await _until(() => engine.onStreamTitle != null, why: 'engine opened');
      final key = app.track.key;
      expect(app.streamTitle, isNull);

      engine.onStreamTitle!(key, 'Geese - Trinidad');
      expect(app.streamTitle, 'Geese - Trinidad');

      // A station that only repeats its own name adds nothing
      engine.onStreamTitle!(key, 'song 1');
      expect(app.streamTitle, isNull);

      engine.onStreamTitle!(key, 'Geese - Trinidad');
      app.next();
      expect(app.streamTitle, isNull, reason: 'the title belongs to track 1');
      await _tick(); // let the next track's load finish before teardown
    },
  );

  test('cleanStreamTitle trims stray separators and empty titles', () {
    expect(cleanStreamTitle('Trinidad - Geese - '), 'Trinidad - Geese');
    expect(cleanStreamTitle('  Artist - Song  '), 'Artist - Song');
    expect(cleanStreamTitle(' - '), isNull);
    expect(cleanStreamTitle(''), isNull);
  });

  test('cleanStreamTitle unpacks iHeart titles and drops their ads', () {
    expect(
      cleanStreamTitle(
        'Tlc - text="Waterfalls" song_spot="M" spotInstanceId="-1" '
        'length="00:04:16" MediaBaseId="1154802" TAID="0" '
        'amgArtworkURL="http://image.iheart.com/x.jpg" ',
      ),
      'Tlc - Waterfalls',
    );
    expect(
      cleanStreamTitle(
        ' - text="BGRIMES-KPRR-HD2-RBCH-LINER A-1" song_spot="T" '
        'spotInstanceId="-1" length="00:00:02" MediaBaseId="" TAID="0" ',
      ),
      isNull,
    );
  });

  test('cleanStreamTitle unpacks Mediaset tilde titles', () {
    String at(String ts, String pos) =>
        'Woman~John Lennon~~1981~USTO18800003~196~2026-12-14T23:56:40~'
        '$ts~Virgin Radio Rock 80~$pos~174f3496-f846-415b-a747-f8b6aa687499';
    expect(
      cleanStreamTitle(at('2026-12-14T23:57:11', '31.49')),
      'John Lennon - Woman',
    );
    // The same song re-sent later reads the same, so it notifies once.
    expect(
      cleanStreamTitle(at('2026-12-14T23:57:41', '61.49')),
      cleanStreamTitle(at('2026-12-14T23:57:11', '31.49')),
    );
    expect(cleanStreamTitle('A~B~C'), 'A~B~C');
  });

  test(
    'playerLyricsSnapshot exposes loading, raw and structured lyrics',
    () async {
      final loading = Completer<m.Lyrics>();
      music.lyricsCompleter = loading;
      app.playList([_track('1')]);
      await _tick();
      await _until(
        () => app.playerLyricsSnapshot()['loading'] == true,
        why: 'lyrics fetch did not start',
      );

      var snapshot = app.playerLyricsSnapshot();
      expect((snapshot['track'] as Map)['id'], '1');
      expect(snapshot['loading'], true);
      expect(snapshot['lyrics'], isNull);

      loading.complete(
        const m.Lyrics(
          lrc: '[00:12.00]第一句\n[00:15.50]第二句',
          translation: '[00:12.00]translation',
          lines: [
            m.LyricLine(
              start: 12000,
              end: 15500,
              text: '第一句',
              translation: 'translation',
              words: [m.LyricWord(start: 12000, end: 12400, text: '第')],
            ),
          ],
        ),
      );
      await _until(
        () => app.playerLyricsSnapshot()['loading'] == false,
        why: 'lyrics fetch did not settle',
      );

      snapshot = app.playerLyricsSnapshot();
      expect(snapshot.keys.toSet(), {'track', 'loading', 'lyrics'});
      final lyrics = snapshot['lyrics'] as Map;
      expect(lyrics['lrc'], contains('[00:12.00]第一句'));
      expect(lyrics['translation'], contains('translation'));
      final line = (lyrics['lines'] as List).single as Map;
      expect(line['start'], 12000);
      expect(line['end'], 15500);
      expect(line['text'], '第一句');
      expect(line['translation'], 'translation');
      expect((line['words'] as List).single, {
        'start': 12000,
        'end': 12400,
        'text': '第',
      });
      _expectJsonSafe(snapshot);
    },
  );

  test('lyrics failure is a null snapshot rather than a hanging API', () async {
    music.failLyrics = true;
    app.playList([_track('1')]);
    await _tick();
    await _until(
      () =>
          app.playerLyricsSnapshot()['loading'] == false &&
          app.track.ref != null,
      why: 'failed lyrics did not settle',
    );
    final snapshot = app.playerLyricsSnapshot();
    expect(snapshot['lyrics'], isNull);
    expect(snapshot['loading'], false);
    expect(app.playing, isTrue);
    _expectJsonSafe(snapshot);
  });

  group('lyricsChanged broadcast', () {
    late Directory tmp;
    late String pluginsRoot, dataRoot;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ypm_bridge_event_');
      pluginsRoot = p.join(tmp.path, 'plugins');
      dataRoot = p.join(tmp.path, 'data');
    });
    tearDown(() => tmp.delete(recursive: true));

    String writePlugin(String id, {required bool permission}) {
      final dir = p.join(pluginsRoot, id);
      Directory(dir).createSync(recursive: true);
      File(p.join(dir, 'plugin.json')).writeAsStringSync(
        jsonEncode({
          'id': id,
          'name': id,
          'permissions': {
            if (permission) 'player': ['lyrics'],
          },
        }),
      );
      File(p.join(dir, 'index.js')).writeAsStringSync('''
export function lyricsChanged(payload) {
  const n = (host.storage.get("n") ?? 0) + 1;
  host.storage.set("n", n);
  host.storage.set("payload", payload);
  throw new Error("bridge receiver failed");
}
export function playback(args) {
  host.storage.set("playbackN", (host.storage.get("playbackN") ?? 0) + 1);
}
export function read() {
  return {
    n: host.storage.get("n") ?? 0,
    playbackN: host.storage.get("playbackN") ?? 0,
    payload: host.storage.get("payload") ?? null,
  };
}
''');
      return dir;
    }

    Future<Map<String, Object?>> read(PluginSource s) async =>
        ((await s.invoke('read')) as Map).cast<String, Object?>();

    Future<Map<String, Object?>> readWhen(
      PluginSource s,
      bool Function(Map<String, Object?>) done, {
      required String why,
    }) async {
      for (var i = 0; i < 200; i++) {
        final got = await read(s);
        if (done(got)) return got;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      fail(why);
    }

    test('is permission-gated, low-frequency, and failures do not affect playback', () async {
      music.lyricsResult = const m.Lyrics(
        lines: [m.LyricLine(start: 12000, text: '第一句')],
      );
      final permitted = await PluginSource.start(
        writePlugin('bridge.permitted', permission: true),
        dataRoot: dataRoot,
      );
      final denied = await PluginSource.start(
        writePlugin('bridge.denied', permission: false),
        dataRoot: dataRoot,
      );
      app.sources.add(permitted);
      app.sources.add(denied);

      app.playList([_track('1')]);
      await _tick();
      await _until(
        () => app.playerLyricsSnapshot()['loading'] == false,
        why: 'lyrics did not settle',
      );
      Map<String, Object?> got = const {};
      for (var i = 0; i < 200; i++) {
        got = await read(permitted);
        if (got['n'] == 1) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(got['n'], 1);
      final payload = got['payload'] as Map;
      expect((payload['track'] as Map)['id'], '1');
      expect(payload['loading'], false);
      expect((payload['lyrics'] as Map)['lines'], hasLength(1));
      _expectJsonSafe(payload);

      final deniedGot = await read(denied);
      expect(deniedGot['n'], 0);
      expect(deniedGot['payload'], isNull);

      // Position frames do not produce lyric events. The receiver throws every
      // time; playback continues because broadcast errors are ignored.
      engine.at(3);
      engine.at(8);
      app.pause();
      await _tick(450);
      expect((await read(permitted))['n'], 1);
      expect(app.playing, isFalse);
      expect((await read(denied))['playbackN'], greaterThanOrEqualTo(1));
    }, timeout: const Timeout(Duration(seconds: 20)));

    test(
      'stop then restarting the same track emits current lyrics again',
      () async {
        music.lyricsResult = const m.Lyrics(
          lines: [m.LyricLine(start: 12000, text: 'Restarted line')],
        );
        final permitted = await PluginSource.start(
          writePlugin('bridge.restart', permission: true),
          dataRoot: dataRoot,
        );
        app.sources.add(permitted);

        app.playList([_track('restart')]);
        await _tick();
        await _until(
          () => app.playerLyricsSnapshot()['loading'] == false,
          why: 'initial lyrics did not settle',
        );
        final first = await readWhen(
          permitted,
          (got) => got['n'] == 1,
          why: 'initial lyricsChanged was not received',
        );
        expect(
          ((first['payload'] as Map)['lyrics'] as Map)['lines'],
          hasLength(1),
        );

        app.clearQueue();
        final stopped = await readWhen(
          permitted,
          (got) => got['n'] == 2,
          why: 'stop lyricsChanged was not received',
        );
        expect((stopped['payload'] as Map)['track'], isNull);
        expect((stopped['payload'] as Map)['lyrics'], isNull);

        app.playList([_track('restart')]);
        await _until(
          () => app.playerLyricsSnapshot()['loading'] == false,
          why: 'restarted lyrics did not settle',
        );
        final restarted = await readWhen(
          permitted,
          (got) => got['n'] == 3,
          why: 'restart lyricsChanged was not received',
        );
        final payload = restarted['payload'] as Map;
        expect((payload['track'] as Map)['id'], 'restart');
        expect(payload['loading'], false);
        final lines = (payload['lyrics'] as Map)['lines'] as List;
        expect((lines.single as Map)['text'], 'Restarted line');

        final snapshot = app.playerLyricsSnapshot();
        expect((snapshot['track'] as Map)['id'], 'restart');
        expect(
          (((snapshot['lyrics'] as Map)['lines'] as List).single
              as Map)['text'],
          'Restarted line',
        );
      },
      timeout: const Timeout(Duration(seconds: 20)),
    );
  });
}
