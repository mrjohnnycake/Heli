import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yesplaymusic/data.dart';
import 'package:yesplaymusic/l10n/l10n.dart';
import 'package:yesplaymusic/menus.dart';
import 'package:yesplaymusic/music/models.dart' as m;
import 'package:yesplaymusic/music/source.dart';
import 'package:yesplaymusic/pages/track_edit.dart';
import 'package:yesplaymusic/state.dart';
import 'package:yesplaymusic/ui.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

class _EditSource extends Source {
  @override
  final info = const m.SourceInfo(id: 'edit', name: 'Edit');

  var opSet = {Op.trackEdit, Op.saveTrackEdit};

  @override
  Set<String> get ops => opSet;

  var edit = const m.TrackEdit(
    original: '',
    genres: [(name: 'Rock', hidden: false), (name: 'Pop', hidden: true)],
    custom: ['Mine'],
  );
  final saves = <({String cover, List<String> hidden, List<String> custom})>[];

  @override
  Future<m.TrackEdit> trackEdit(m.Track track) async => edit;

  @override
  Future<m.Track?> saveTrackEdit(
    m.Track track, {
    required String cover,
    required List<String> hidden,
    required List<String> custom,
  }) async {
    saves.add((cover: cover, hidden: hidden, custom: custom));
    return m.Track(
      id: track.id,
      name: track.name,
      source: 'edit',
      album: m.Album(id: '', name: '', imageUrl: cover),
      genres: custom,
    );
  }
}

Track _station() => Track.of(
  const m.Track(
    id: 's1',
    name: 'Station',
    source: 'edit',
    album: m.Album(id: '', name: 'Germany'),
  ),
);

List<String> _labels(MenuSpec spec) => [
  for (final group in spec.groups)
    for (final item in group) item.label,
];

Future<BuildContext> _context(WidgetTester tester, AppState app) async {
  late BuildContext ctx;
  await tester.pumpWidget(
    appFor(
      app,
      child: Builder(
        builder: (context) {
          ctx = context;
          return const SizedBox();
        },
      ),
    ),
  );
  return ctx;
}

void main() {
  setUpAll(prepareEnv);

  testWidgets('Edit shows in the song menu only when the source supports it', (
    tester,
  ) async {
    final app = AppState();
    addTearDown(app.dispose);
    final src = _EditSource();
    app.sources.add(src);
    final ctx = await _context(tester, app);
    final label = ctx.l10n.menuEditTrack;

    expect(_labels(trackMenu(ctx, _station())), contains(label));
    src.opSet = {Op.trackEdit};
    expect(_labels(trackMenu(ctx, _station())), isNot(contains(label)));
  });

  testWidgets('genre chips toggle, custom genres are saved, queue updates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = AppState();
    addTearDown(app.dispose);
    final src = _EditSource();
    app.sources.add(src);
    final t = _station();
    app.queue = [t];
    final ctx = await _context(tester, app);

    await tester.runAsync(() => showTrackEditor(ctx, t));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(TrackEditor), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Mine',
    );

    // Rock gets hidden, Pop comes back
    await tester.tap(find.byKey(const ValueKey('track-edit-genre-Rock')));
    await tester.tap(find.byKey(const ValueKey('track-edit-genre-Pop')));
    await tester.pump();
    await tester.enterText(find.byType(EditableText), 'Mine, Lounge, mine,  ');
    await tester.tap(find.byKey(const ValueKey('track-edit-save')));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pump(const Duration(milliseconds: 300));

    expect(src.saves, hasLength(1));
    expect(src.saves.single.hidden, ['Rock']);
    expect(src.saves.single.custom, ['Mine', 'Lounge']);
    expect(src.saves.single.cover, '');
    expect(find.byType(TrackEditor), findsNothing);
    expect(app.queue.single.ref!.genres, ['Mine', 'Lounge']);
  });

  test('a chosen image is copied in, and replaced or removed later', () async {
    final app = AppState();
    addTearDown(app.dispose);
    final src = _EditSource();
    app.sources.add(src);
    final t = _station();
    final tmp = Directory.systemTemp.createTempSync('ypm-cover');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final img = File(p.join(tmp.path, 'Art.PNG'))..writeAsBytesSync([1, 2, 3]);

    expect(
      await app.saveTrackEdit(t, image: img.path, hidden: [], custom: []),
      isTrue,
    );
    final first = src.saves.last.cover;
    expect(p.isWithin(AppState.supportDir(), first), isTrue);
    expect(p.extension(first), '.png');
    expect(File(first).readAsBytesSync(), [1, 2, 3]);
    expect(img.existsSync(), isTrue, reason: 'the original stays put');

    // Keeping it passes the same path back and leaves the file
    await app.saveTrackEdit(t, cover: first, hidden: ['Rock'], custom: []);
    expect(src.saves.last.cover, first);
    expect(File(first).existsSync(), isTrue);

    // A new picture replaces the old file
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await app.saveTrackEdit(t, image: img.path, hidden: [], custom: []);
    final second = src.saves.last.cover;
    expect(second, isNot(first));
    expect(File(first).existsSync(), isFalse);

    // Use Original clears it
    await app.saveTrackEdit(
      t,
      removeCover: true,
      cover: second,
      hidden: [],
      custom: [],
    );
    expect(src.saves.last.cover, '');
    expect(File(second).existsSync(), isFalse);
  });
}
