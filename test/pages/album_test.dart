import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heli/data.dart';
import 'package:heli/music/models.dart' as m;
import 'package:heli/music/source.dart';
import 'package:heli/pages/album.dart';
import 'package:heli/pages/common.dart';
import 'package:heli/state.dart';
import 'package:heli/ui.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

m.Track _ep(String n, String date) => m.Track(
  id: n,
  name: 'Episode $n',
  kind: 'podcast',
  episode: n,
  published: date,
  description: n == '2' ? '' : 'Notes for episode $n. ' * 20,
  album: const m.Album(id: 'pod', name: 'Show'),
);

/// A source with one podcast (episodes out of order) and one record.
class _Pods extends Source {
  static final page = m.AlbumPage(
    album: const m.Album(id: 'pod', name: 'Show'),
    tracks: [
      _ep('3', '2026-03-01T00:00:00.000Z'),
      _ep('1', '2026-01-01T00:00:00.000Z'),
      _ep('2', '2026-02-01T00:00:00.000Z'),
    ],
  );
  static const record = m.AlbumPage(
    album: m.Album(id: 'rec', name: 'Record'),
    tracks: [m.Track(id: 's', name: 'Song')],
  );

  @override
  final info = const m.SourceInfo(id: 'pods', name: 'Pods');

  @override
  final ops = {Op.album};

  @override
  Future<m.AlbumPage> album(String id) async => id == 'pod' ? page : record;
}

void main() {
  setUpAll(prepareEnv);

  testWidgets('album info fits above the mini player at 1280×800', (t) async {
    t.view.physicalSize = const Size(1280, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final app = AppState()..clearQueue();
    addTearDown(app.dispose);
    app.libraryAlbums = const [
      Album(
        id: 'test-album',
        title: 'WWWW WWWW',
        artist: 'Test Artist',
        cover: '',
        year: 2024,
        spine: 0,
      ),
    ];
    app.open(AppState.albumRoute('test-album'));
    await t.pumpWidget(appFor(app));
    await t.pumpAndSettle();

    final album = find.byType(AlbumPage);
    final cover = find.descendant(of: album, matching: find.byType(Cover));
    final back = find.descendant(of: album, matching: find.byType(BackBtn));
    final actions = [
      find.descendant(of: album, matching: find.byType(PlayPill)),
      for (final icon in ['heart', 'more'])
        find.descendant(
          of: album,
          matching: find.byWidgetPredicate(
            (w) => w is RoundBtn && w.icon == icon,
          ),
        ),
    ];
    final initialRects = actions.map(t.getRect).toList();
    final initialCover = t.getRect(cover);
    final initialBack = t.getRect(back);
    expect(initialCover.size, const Size.square(400));

    t.view.physicalSize = const Size(1280, 800);
    await t.pumpAndSettle();
    for (final (i, action) in actions.indexed) {
      expect(t.getRect(action), initialRects[i]);
      expect(action.hitTestable(), findsOneWidget);
    }

    app.addToQueue(Track.of(const m.Track(id: 'test-song', name: 'Test Song')));
    await t.pumpAndSettle();
    // The top of the player bar's buttons (shuffle, repeat, queue)
    final playerTop = t
        .getTopLeft(find.byKey(const ValueKey('mini-seg')).first)
        .dy;
    for (final action in actions) {
      expect(t.getBottomLeft(action).dy, lessThanOrEqualTo(playerTop));
      expect(action.hitTestable(), findsOneWidget);
    }
    expect(t.getRect(back), initialBack);
    expect(back.hitTestable(), findsOneWidget);
    final compactCover = t.getRect(cover);
    expect(compactCover.topLeft, initialCover.topLeft);
    expect(compactCover.width, inExclusiveRange(160, 400));
    expect(compactCover.height, compactCover.width);
    expect(compactCover.bottom, lessThan(t.getTopLeft(actions.first).dy));

    t.view.physicalSize = const Size(1280, 1000);
    await t.pumpAndSettle();
    expect(t.getRect(cover), initialCover);
    expect(t.getRect(back), initialBack);
    for (final (i, action) in actions.indexed) {
      expect(t.getRect(action), initialRects[i]);
      expect(action.hitTestable(), findsOneWidget);
    }
  });

  testWidgets('a podcast lists episodes newest or oldest first', (t) async {
    t.view.physicalSize = const Size(1440, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);

    final app = AppState()..clearQueue();
    addTearDown(app.dispose);
    app.sources.add(_Pods());
    final id = app.putAlbum('pods', _Pods.page);
    app.setAlbumOldestFirst(id, false);
    app.open(AppState.albumRoute(id));
    await t.pumpWidget(appFor(app));
    await t.pumpAndSettle();

    double y(String name) => t.getTopLeft(find.text(name)).dy;
    expect(find.byKey(const ValueKey('episode-order')), findsOneWidget);
    // Two episodes have notes, one doesn't; long notes stop after two lines
    expect(find.byKey(const ValueKey('episode-notes')), findsNWidgets(2));
    final notes = t.getRect(find.byKey(const ValueKey('episode-notes')).first);
    expect(notes.height, lessThan(40));
    expect(notes.top, greaterThan(t.getRect(find.text('Episode 3')).bottom));
    expect(y('Episode 3'), lessThan(y('Episode 2')));
    expect(y('Episode 2'), lessThan(y('Episode 1')));

    await t.tap(find.text('最早在前'));
    await t.pumpAndSettle();
    expect(app.albumOldestFirst(id), isTrue);
    expect(y('Episode 1'), lessThan(y('Episode 2')));
    expect(y('Episode 2'), lessThan(y('Episode 3')));

    // Play follows the order shown
    app.playAlbum(id);
    expect(app.track.title, 'Episode 1');
    app.setAlbumOldestFirst(id, false); // prefs persist between tests
    app.clearQueue();
    await t.pumpAndSettle();
  });

  testWidgets('a music album has no episode order', (t) async {
    t.view.physicalSize = const Size(1440, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState()..clearQueue();
    addTearDown(app.dispose);
    app.sources.add(_Pods());
    final id = app.putAlbum('pods', _Pods.record);
    app.open(AppState.albumRoute(id));
    await t.pumpWidget(appFor(app));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('episode-order')), findsNothing);
    expect(app.isPodcastAlbum(id), isFalse);
  });
}
