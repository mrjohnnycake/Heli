// Sidebar nav icon colors: semi-transparent white/black in the dark theme,
// compositing to the opaque P.ink / P.muted tones over plain P.ground.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heli/shell.dart';
import 'package:heli/state.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

Future<void> _frames(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Finder navIco(String name) => find.descendant(
  of: find.byType(Rail),
  matching: find.byWidgetPredicate(
    (w) =>
        w is Image &&
        w.image is AssetImage &&
        (w.image as AssetImage).assetName == 'assets/icons/png/24/$name.png',
  ),
);

void main() {
  late AppState app;

  setUpAll(prepareEnv);
  setUp(() {
    app = AppState();
    app.clearQueue();
  });
  tearDown(() => app.dispose());

  testWidgets('nav icons use translucent tints in the dark theme', (t) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(appFor(app, child: const Shell()));
    await _frames(t);

    expect(t.takeException(), isNull);
    expect(find.byType(Rail), findsOneWidget);

    // On the start page the library tab is active, every other tab inactive.
    final active = t.widget<Image>(navIco('library'));
    expect(active.color, const Color(0xF2FFFFFF));
    for (final name in ['search', 'gear']) {
      final inactive = t.widget<Image>(navIco(name));
      expect(inactive.color, const Color(0xA8FFFFFF), reason: name);
    }
  });

  testWidgets('music sources sit at the bottom of the rail, above settings', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(appFor(app, child: const Shell()));
    await _frames(t);

    final local = find.byKey(const ValueKey('sidebar-source-local'));
    expect(local, findsOneWidget);
    expect(find.byKey(const ValueKey('sidebar-avatar')), findsNothing);
    final rail = t.getRect(find.byType(Rail));
    final btn = t.getRect(local);
    final gear = t.getRect(find.byKey(const ValueKey('nav-gear')));
    // Settings is last, under the sources and the separator
    expect(rail.bottom - gear.bottom, closeTo(24, 1));
    expect(gear.top, greaterThan(btn.bottom + 28));

    // Turned off, local music still shows while it's the source in use
    app.setLocalEnabled(false);
    await _frames(t);
    expect(local, findsOneWidget);
    app.setLocalEnabled(true);
    expect(t.takeException(), isNull);
  });
}
