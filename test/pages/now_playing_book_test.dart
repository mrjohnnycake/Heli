// Now Playing for an audiobook: its chapter list, the current chapter, and
// the speed button in place of shuffle.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heli/shell.dart';
import 'package:heli/data.dart';
import 'package:heli/music/models.dart' as m;
import 'package:heli/pages/now_playing.dart';
import 'package:heli/state.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

void main() {
  setUpAll(prepareEnv);

  testWidgets('chapters list, current chapter and speed', (t) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState();
    addTearDown(app.dispose);
    app.clearQueue();
    app.playList([
      Track.of(
        const m.Track(
          id: 'b1',
          name: 'The Book',
          source: 'nobooks',
          duration: 3600000,
          kind: 'audiobook',
          chapters: [
            m.Chapter(title: 'Opening', start: 0),
            m.Chapter(title: '', start: 1200000),
            m.Chapter(title: 'Ending', start: 2400000),
          ],
        ),
      ),
    ]);
    await t.pumpWidget(appFor(app));
    await t.pump(const Duration(milliseconds: 300));
    // The player bar on the main pages: time left, no shuffle/repeat/queue
    expect(find.text('剩余 1 小时 0 分'), findsWidgets);
    expect(find.byKey(const ValueKey('mini-book-left')), findsOneWidget);
    expect(find.byKey(const ValueKey('mini-seg')), findsNothing);
    // The player bar has no volume control, for any source
    expect(
      find.descendant(
        of: find.byType(MiniPlayer),
        matching: find.byType(VolumeSeg),
      ),
      findsNothing,
    );
    // ... and the speed, which opens the same speed menu
    final mini = find.byKey(const ValueKey('mini-speed'));
    expect(
      find.descendant(of: mini, matching: find.text('1×')),
      findsOneWidget,
    );
    await t.tap(mini);
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('1.25×').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(app.speed, 1.25);
    expect(
      find.descendant(of: mini, matching: find.text('1.25×')),
      findsOneWidget,
    );
    app.setSpeed(1);
    await t.pump();
    app.openNowPlaying(NpTab.lyrics);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('Opening'), findsWidgets);
    expect(find.byKey(const ValueKey('np-chapter-2')), findsOneWidget);
    expect(find.text('剩余 1 小时 0 分'), findsWidgets);
    expect(find.byKey(const ValueKey('np-shuffle')), findsNothing);
    expect(find.byKey(const ValueKey('np-seg-shuffle')), findsNothing);
    // No repeat or like for a book
    expect(find.byKey(const ValueKey('np-seg-repeat')), findsNothing);
    expect(find.byKey(const ValueKey('np-seg-heart')), findsNothing);
    // Nor More: its only item, the sleep timer, has its own button
    expect(find.byKey(const ValueKey('np-seg-more')), findsNothing);

    // The sleep timer has its own button; for a book it offers the end of
    // the chapter instead of the end of the track
    final sleep = find.byKey(const ValueKey('np-sleep'));
    expect(sleep, findsOneWidget);
    expect(find.byKey(const ValueKey('np-sleep-left')), findsNothing);
    await t.tap(sleep);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('放完这首'), findsNothing);
    await t.tap(find.text('放完本章'));
    await t.pump(const Duration(milliseconds: 300));
    expect(app.sleepAfterChapter, isTrue);
    app.setSleepTimer(const Duration(minutes: 15));
    await t.pump(const Duration(milliseconds: 300));
    final left = t.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('np-sleep-left')),
        matching: find.byType(Text),
      ),
    );
    expect(left.data ?? left.textSpan?.toPlainText(), anyOf('15:00', '14:59'));
    app.setSleepTimer(null);
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('np-sleep-left')), findsNothing);

    // Untitled chapters get a number; tapping one jumps there
    await t.tap(find.byKey(const ValueKey('np-chapter-1')));
    await t.pump(const Duration(milliseconds: 100));
    expect(app.position, 1200);
    expect(app.chapterIndex, 1);
    final now = t.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('np-chapter-now')),
        matching: find.byType(Text),
      ),
    );
    expect(now.data ?? now.textSpan?.toPlainText(), isNot('Opening'));

    await t.tap(find.byKey(const ValueKey('np-speed')));
    await t.pump(const Duration(milliseconds: 300));
    await t.tap(find.text('1.5×').last);
    await t.pump(const Duration(milliseconds: 300));
    expect(app.speed, 1.5);
    // 40 minutes left at 1.5x = 26.67 min, shown rounded up
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('np-book-left')),
        matching: find.text('剩余 27 分'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('np-speed')),
        matching: find.text('1.5×'),
      ),
      findsOneWidget,
    );
    expect(fmtSpeed(1), '1×');
    expect(fmtSpeed(1.25), '1.25×');
    await t.pump(const Duration(seconds: 2));
  });

  testWidgets('a podcast episode shows its notes in place of lyrics', (
    t,
  ) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final app = AppState();
    addTearDown(app.dispose);
    app.clearQueue();
    final long = List.filled(60, 'A paragraph of show notes.').join(' ');
    app.playList([
      Track.of(
        m.Track(
          id: 'e1',
          name: 'An Episode',
          source: 'nopods',
          duration: 1800000,
          kind: 'podcast',
          description: 'First paragraph.\n\n$long',
        ),
      ),
    ]);
    await t.pumpWidget(appFor(app));
    app.openNowPlaying(NpTab.lyrics);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('节目简介'), findsOneWidget);
    final notes = find.byKey(const ValueKey('np-notes'));
    expect(notes, findsOneWidget);
    expect(
      find.descendant(
        of: notes,
        matching: find.textContaining('First paragraph.'),
      ),
      findsOneWidget,
    );
    // Long notes scroll inside the panel
    expect(t.getRect(notes).bottom, lessThanOrEqualTo(900));
    expect(t.takeException(), isNull);
  });

  testWidgets('the saved queue keeps only the current notes', (t) async {
    final app = AppState();
    addTearDown(app.dispose);
    app.clearQueue();
    m.Track ep(String id) => m.Track(
      id: id,
      name: 'Episode $id',
      source: 'nopods',
      kind: 'podcast',
      description: 'Notes $id',
    );
    app.playList([Track.of(ep('a')), Track.of(ep('b'))], start: 1);
    await t.pump();
    expect(
      [for (final x in app.playerSnapshotForTest().tracks) x.description],
      ['', 'Notes b'],
    );
    app.clearQueue();
  });
}
