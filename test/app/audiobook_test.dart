// Audiobooks: per-book speed, chapter Previous/Next, resuming where the
// source says, progress reports, and multi-file books as one timeline.
import 'package:flutter_test/flutter_test.dart';
import 'package:heli/data.dart';
import 'package:heli/music/eq.dart';
import 'package:heli/music/models.dart' as m;
import 'package:heli/music/player.dart';
import 'package:heli/music/source.dart';
import 'package:heli/state.dart';

class _Books extends Source {
  @override
  final info = const m.SourceInfo(id: 'books', name: 'Books');

  @override
  final ops = {Op.stream, Op.progress};

  var start = 0;
  var chapters = const <m.Chapter>[];
  final streams = <String>[];
  final reports =
      <({String id, int pos, bool playing, double speed, bool finished})>[];

  @override
  Future<m.AudioStream> stream(String id, {String quality = 'high'}) async {
    streams.add(id);
    return m.AudioStream(
      url: 'https://books/$id.m4b',
      type: 'm4b',
      start: start,
      chapters: chapters,
    );
  }

  @override
  Future<void> progress(
    m.Track track, {
    required int positionMs,
    required int durationMs,
    required bool playing,
    required double speed,
    required bool finished,
  }) async => reports.add((
    id: track.id,
    pos: positionMs,
    playing: playing,
    speed: speed,
    finished: finished,
  ));
}

class _Local extends Source {
  @override
  final info = const m.SourceInfo(id: 'local', name: 'local');
  @override
  final ops = {Op.stream};
  @override
  Future<m.AudioStream> stream(String id, {String quality = 'high'}) async =>
      m.AudioStream(url: 'file:///music/$id.flac', type: 'flac');
}

class _Engine implements PlaybackEngine {
  final rates = <double>[];
  final starts = <Duration?>[];
  final seeks = <Duration>[];

  @override
  Future<void> setRate(double rate) async => rates.add(rate);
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
  Duration get duration => Duration.zero;
  @override
  Future<void> open(
    m.AudioStream s, {
    required String key,
    bool play = true,
    Duration? start,
    String rg = 'no',
    double gainDb = 0,
  }) async => starts.add(start);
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
  Future<void> seek(Duration d) async => seeks.add(d);
  @override
  Future<Duration> readDuration() async => Duration.zero;
  @override
  Future<void> setVolume(double v) async {}
  @override
  Future<void> setFade(double f) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

const _chapters = [
  m.Chapter(title: 'One', start: 0, end: 600000),
  m.Chapter(title: 'Two', start: 600000, end: 1200000),
  m.Chapter(title: 'Three', start: 1200000, end: 1800000),
];

Track _book(String id) => Track.of(
  m.Track(
    id: id,
    name: 'Book $id',
    source: 'books',
    duration: 1800000,
    kind: 'audiobook',
    chapters: _chapters,
  ),
);

Track _episode(String id, String show) => Track.of(
  m.Track(
    id: id,
    name: 'Episode $id',
    source: 'books',
    duration: 1800000,
    kind: 'podcast',
    album: m.Album(id: show, name: 'Show $show'),
  ),
);

Track _song(String id) => Track.of(
  m.Track(id: id, name: 'Song $id', source: 'local', duration: 180000),
);

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 350));

void main() {
  late AppState app;
  late _Engine eng;
  late _Books books;

  setUp(() {
    final prev = AppState.engineFactory;
    eng = _Engine();
    AppState.engineFactory = () => eng;
    addTearDown(() => AppState.engineFactory = prev);
    app = AppState();
    addTearDown(app.dispose);
    books = _Books();
    app.sources
      ..add(books)
      ..add(_Local());
  });

  // Positions arrive after a seek has finished, as from the real player
  Future<void> at(double seconds) async {
    await Future<void>.delayed(Duration.zero);
    eng.onPosition!(Duration(milliseconds: (seconds * 1000).round()));
  }

  test('chapters parse sorted, with missing ends filled in', () {
    final cs = m.Chapter.listFromJson([
      {'title': 'B', 'start': 5000},
      {'title': 'A', 'start': 0, 'end': 0},
      {'title': 'bad'},
    ]);
    expect(
      [for (final c in cs) (c.title, c.start, c.end)],
      [('A', 0, 5000), ('B', 5000, 0)],
    );
    final t = m.Track.fromJson({
      'id': 'x',
      'name': 'X',
      'kind': 'audiobook',
      'chapters': [
        {'title': 'A', 'start': 0, 'end': 10},
      ],
    });
    expect(t.isSpoken, isTrue);
    expect(m.Track.fromJson(t.toJson()).chapters.single.end, 10);
  });

  test('a book resumes where its source says, at its own speed', () async {
    books.start = 700000;
    app.playList([_book('b1')]);
    await _settle();
    expect(eng.starts.last, const Duration(seconds: 700));
    expect(app.position, 700);
    expect(app.chapterIndex, 1);
    expect(eng.rates.last, 1.0);

    app.setSpeed(1.5);
    expect(eng.rates.last, 1.5);
    expect(app.speed, 1.5);

    // Music after it plays at normal speed; the book keeps its 1.5x
    app.playList([_song('s1')]);
    await _settle();
    expect(eng.rates.last, 1.0);
    expect(app.speed, 1.0);
    app.setSpeed(2); // songs have no speed
    expect(app.speed, 1.0);
    app.playList([_book('b1')]);
    await _settle();
    expect(eng.rates.last, 1.5);
    expect(app.speedOf(_book('b2').key), 1.0);
  });

  test('a podcast episode is spoken word, with one speed per show', () async {
    app.playList([_episode('e1', 'showA')]);
    await _settle();
    expect(app.isSpoken, isTrue);
    app.setSpeed(1.25);
    expect(app.speedOf(_episode('e2', 'showA').ref!.speedKey), 1.25);
    expect(app.speedOf(_episode('e3', 'showB').ref!.speedKey), 1.0);
    app.playList([_episode('e2', 'showA')]);
    await _settle();
    expect(eng.rates.last, 1.25);
    app.setSpeed(1); // prefs persist between tests
  });

  test('Previous and Next move between chapters', () async {
    app.playList([_book('b1')]);
    await _settle();
    await at(650); // 50 s into chapter Two

    app.next();
    expect(eng.seeks.last, const Duration(seconds: 1200));
    expect(app.chapterIndex, 2);

    await at(1260);
    app.prev(); // a minute in: back to the start of Three
    expect(eng.seeks.last, const Duration(seconds: 1200));
    await at(1201);
    app.prev(); // right at the start: back to Two
    expect(eng.seeks.last, const Duration(seconds: 600));

    app.playChapter(0);
    expect(eng.seeks.last, Duration.zero);
    expect(app.chapterIndex, 0);
  });

  test(
    'progress is reported while playing, on pause, seek and switch',
    () async {
      app.playList([_book('b1'), _song('s1')]);
      await _settle();
      await at(10);
      expect(books.reports, hasLength(1), reason: 'first position reports');
      expect(books.reports.last.pos, 10000);
      await at(12);
      expect(books.reports, hasLength(1), reason: 'not again within 15 s');

      app.togglePlay(); // pause
      await Future<void>.delayed(Duration.zero);
      expect(books.reports.last.playing, isFalse);
      expect(books.reports.last.pos, 12000);

      app.togglePlay();
      app.seekTo(300);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(books.reports.last.pos, 300000);

      app.setSpeed(2);
      await at(310);
      app.playTrack(_song('s1'));
      await Future<void>.delayed(Duration.zero);
      expect(books.reports.last.pos, 310000);
      expect(books.reports.last.playing, isFalse);
      expect(books.reports.last.speed, 2);
    },
  );

  test('the progress bar covers only the current chapter', () async {
    app.playList([_book('bar')]);
    await _settle();
    await at(900); // halfway through chapter Two (600–1200 s)
    expect(app.barSpan, (start: 600.0, length: 600.0));
    expect(app.barProgress, closeTo(0.5, 1e-9));
    expect(app.barPosition, 300);
    expect(app.chapterLeft, 300);
    expect(barEndLabel(app, app.barSpan.length), '-5:00');

    // Dragging holds the chapter still, even past its end
    app.barScrub(1);
    expect(app.barSpan, (start: 600.0, length: 600.0));
    app.barSeek(0.25);
    expect(eng.seeks.last, const Duration(seconds: 750));

    // Starts over in the next chapter
    await at(1200);
    expect(app.barSpan.start, 1200);
    expect(app.barProgress, 0);

    // Time left in the book, at its speed
    expect(app.bookLeft, 600);
    app.setSpeed(2);
    expect(app.bookLeft, 300);

    // Songs keep the whole track
    app.playList([_song('s1')]);
    await _settle();
    expect(app.barSpan, (start: 0.0, length: 180.0));
    expect(app.bookLeft, 0);
    expect(app.chapterLeft, isNull);
    expect(barEndLabel(app, 180), '3:00');
  });

  test('the sleep timer can stop at the end of the chapter', () async {
    app.playList([_book('sleep')]);
    await _settle();
    await at(700); // chapter Two (600–1200 s)
    app.setSleepAfterChapter();
    expect(app.sleepOn, isTrue);
    expect(app.sleepAfterChapter, isTrue);

    // Jumping to chapter Three moves the stop to its end
    app.playChapter(2);
    await at(1250);
    await at(1199); // the old stop no longer applies (as if seeking back)
    app.seekTo(1300);
    await at(1300);
    expect(app.playing, isTrue);
    await at(1800);
    expect(app.playing, isFalse);
    expect(app.sleepOn, isFalse);

    // Another track drops the stop
    app.playList([_book('sleep')]);
    await _settle();
    await at(10);
    app.setSleepAfterChapter();
    app.playList([_song('s2')]);
    await _settle();
    await at(1);
    expect(app.sleepOn, isFalse);
    expect(app.playing, isTrue);

    // In a book, "after this track" means after this chapter too
    app.playList([_book('sleep')]);
    await _settle();
    await at(10);
    app.setSleepAfterTrack();
    expect(app.sleepAfterChapter, isTrue);
    expect(app.sleepAfterTrack, isFalse);
    app.playList([_song('s2')]);
    await _settle();
    await at(1);

    // A song has no chapters: nothing to stop at
    app.setSleepAfterChapter();
    expect(app.sleepOn, isFalse);
    await _settle();
  });

  test('reaching the end marks the book finished', () async {
    app.playList([_book('b1')]);
    await _settle();
    await at(1799);
    eng.onCompleted!();
    await Future<void>.delayed(Duration.zero);
    expect(books.reports.last.finished, isTrue);
    expect(books.reports.last.pos, 1800000);
    await _settle();
  });

  test('chapters that come with the stream are added to the book', () async {
    books.chapters = _chapters;
    final plain = Track.of(
      const m.Track(
        id: 'b9',
        name: 'Listed',
        source: 'books',
        duration: 1800000,
        kind: 'audiobook',
      ),
    );
    app.playList([plain, _song('s1'), plain]);
    await _settle();
    expect(app.chapters, hasLength(3));
    expect(app.queue[2].ref!.chapters, hasLength(3));
    expect(app.queue[1].ref!.chapters, isEmpty);
    await at(700);
    expect(app.chapterIndex, 1);
  });

  test('a book in several files plays as one mpv timeline', () {
    final edl = AudioEngine.edlTarget([
      (url: 'https://abs/a.mp3?token=x', duration: 4000),
      (url: 'https://abs/b part,1.mp3', duration: 5500),
    ]);
    expect(
      edl,
      'edl://%25%https://abs/a.mp3?token=x,0,4.000;'
      '%24%https://abs/b part,1.mp3,0,5.500',
    );
    final s = m.AudioStream.fromJson({
      'url': '',
      'type': 'mp3',
      'start': 5000,
      'parts': [
        {'url': 'https://abs/a.mp3', 'duration': 4000},
        {'url': '', 'duration': 1},
      ],
    });
    expect(s.parts, hasLength(1));
    expect(s.start, 5000);
  });
}
