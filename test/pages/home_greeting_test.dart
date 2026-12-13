// Home's greeting adds the account name unless the source opts out
// (plugin.json "greetByName": false, as the built-in Plex does).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yesplaymusic/music/models.dart' as m;
import 'package:yesplaymusic/music/source.dart';
import 'package:yesplaymusic/pages/remote.dart';
import 'package:yesplaymusic/state.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

class _Src extends Source {
  _Src(this.id, {bool greetByName = true})
    : info = m.SourceInfo.fromJson({
        'id': id,
        'name': id,
        'greetByName': greetByName,
      });
  @override
  final String id;

  @override
  final m.SourceInfo info;

  @override
  final ops = {Op.home, Op.account};

  @override
  Future<m.Browse> home() async => const m.Browse();
}

void main() {
  setUpAll(prepareEnv);

  Future<void> pump(WidgetTester t, AppState app, String id) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      appFor(
        app,
        child: RemoteHomePage(source: id, greeting: true),
        locale: const Locale('en'),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('greets by name by default', (t) async {
    final app = AppState()..pluginsLoaded = true;
    addTearDown(app.dispose);
    app.sources.add(_Src('named'));
    app.accounts['named'] = const m.Account(id: 'a', name: 'Alex');
    await pump(t, app, 'named');
    expect(find.textContaining('Alex'), findsOneWidget);
  });

  testWidgets('greetByName false leaves the name out', (t) async {
    final app = AppState()..pluginsLoaded = true;
    addTearDown(app.dispose);
    app.sources.add(_Src('plex', greetByName: false));
    app.accounts['plex'] = const m.Account(id: 'a', name: 'Alex');
    await pump(t, app, 'plex');
    expect(find.textContaining('Alex'), findsNothing);
    expect(find.textContaining(RegExp(r'^Good |^Late night')), findsWidgets);
  });
}
