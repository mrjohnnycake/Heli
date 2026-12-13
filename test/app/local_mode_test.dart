import 'package:flutter_test/flutter_test.dart';
import 'package:yesplaymusic/data.dart';
import 'package:yesplaymusic/music/models.dart' as m;
import 'package:yesplaymusic/music/source.dart';
import 'package:yesplaymusic/state.dart';

class _Remote extends Source {
  _Remote(String id, this.ops) : info = m.SourceInfo(id: id, name: id);

  @override
  final m.SourceInfo info;

  @override
  final Set<String> ops;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppState app;
  setUp(() {
    app = AppState();
    app.sources.add(
      _Remote('remote', {Op.home, Op.browse, Op.library, Op.playlists}),
    );
    app.sources.add(_Remote('homeOnly', {Op.home, Op.liked}));
    app.sources.add(_Remote('noLibrary', {Op.home, Op.search}));
    app.sources.add(_Remote('bare', {}));
    app.pluginsLoaded = true;
  });
  tearDown(() => app.dispose());

  test(
    'local music can be turned off and back on, and is remembered',
    () async {
      expect(app.localEnabled, isTrue);
      app.setSource('remote');
      app.setLocalEnabled(false);
      expect(app.localEnabled, isFalse);
      expect(app.sourceId, 'remote', reason: 'a plugin source stays put');

      final again = AppState();
      addTearDown(again.dispose);
      expect(again.localEnabled, isFalse);
      await again.initLocalLibrary();
      expect(again.local, isNull, reason: 'turned off: no index, no scan');

      app.setLocalEnabled(true);
      expect(app.localEnabled, isTrue);
      final back = AppState();
      addTearDown(back.dispose);
      expect(back.localEnabled, isTrue);
    },
  );

  test('turning local music off while it plays as the source keeps it as the fallback', () {
    app.setSource('local');
    // No plugin music source is loaded here, so local stands in
    app.setLocalEnabled(false);
    expect(app.sourceId, 'local');
    app.setLocalEnabled(true);
  });

  test('本地模式：没有首页和发现，⌘1～4 只对应音乐库和搜索', () {
    app.setSource('local');
    expect(app.localMode, isTrue);
    expect(app.visibleTabs, [2, 3]);
    app.goTab(0);
    expect(app.path, '/library/albums');
    app.goTab(1);
    expect(app.path, '/library/albums');
  });

  test('换成本地时停在首页：换到音乐库', () {
    app.setSource('remote');
    expect(app.localMode, isFalse);
    expect(app.visibleTabs, [0, 1, 2, 3]);
    app.goTab(0);
    expect(app.path, '/home');
    app.setSource('local');
    expect(app.path, '/library/albums');
  });

  test('插件不提供 browse：没有发现，换过去回到首页', () {
    app.setSource('remote');
    app.goTab(1);
    expect(app.path, '/discover');
    app.setSource('homeOnly');
    expect(app.hasHome, isTrue);
    expect(app.hasDiscover, isFalse);
    expect(app.visibleTabs, [0, 2, 3]);
    expect(app.path, '/home');
    // Liked songs fill only the Songs and Artists tabs
    expect(app.libraryTabs, ['artists', 'songs']);
    app.goTab(1);
    expect(app.path, '/library/artists');
  });

  test(
    'a source with no library tabs hides Library and falls back to home',
    () {
      app.setSource('noLibrary');
      expect(app.libraryTabs, isEmpty);
      expect(app.showLibrary, isFalse);
      expect(app.visibleTabs, [0, 3]);
      expect(app.path, '/home');
      app.goTab(1);
      expect(app.path, '/home');
      app.goTab(2);
      expect(app.path, '/home');
    },
  );

  test('a source with nothing at all still shows Library', () {
    app.setSource('bare');
    expect(app.showLibrary, isTrue);
    expect(app.visibleTabs, [2, 3]);
  });

  test('换源时回到新源的起始页，清掉历史', () {
    app.setSource('remote');
    expect(app.path, '/home');
    app.go('/album/x');
    app.setSource('bare');
    expect(app.path, '/library/albums');
    expect(app.canBack, isFalse);
    expect(app.canForward, isFalse);
  });

  test('在设置里换源：留在设置，后退回到起始页', () {
    app.setSource('bare');
    app.go('/settings');
    app.setSource('remote');
    expect(app.path, '/settings');
    app.back();
    expect(app.path, '/home');
    expect(app.canBack, isFalse);
  });

  test('插件两个都不提供：和本地模式一样', () {
    app.setSource('bare');
    expect(app.visibleTabs, [2, 3]);
  });

  test('插件还没加载完：先当作有首页和发现', () {
    app.pluginsLoaded = false;
    app.setSource('notLoaded');
    expect(app.pendingPluginSource, isTrue);
    expect(app.effectiveSourceId, 'notLoaded');
    expect(app.localMode, isFalse);
    expect(app.hasHome, isTrue);
    expect(app.hasDiscover, isTrue);
    expect(app.library, isNull);
  });

  test('纯本地模式启动：pluginsLoaded 为 false 时不进入 pendingPluginSource', () {
    app.setSource('local');
    app.pluginsLoaded = false;
    expect(app.pendingPluginSource, isFalse);
    expect(app.effectiveSourceId, 'local');
    expect(app.localMode, isTrue);
  });

  test('插件加载完成前手动切回本地：立即退出 pending 状态', () {
    app.pluginsLoaded = false;
    app.setSource('notLoaded');
    expect(app.pendingPluginSource, isTrue);
    app.setSource('local');
    expect(app.pendingPluginSource, isFalse);
    expect(app.chosenSource, 'local');
    expect(app.effectiveSourceId, 'local');
    expect(app.localMode, isTrue);
  });

  test('插件缺失：pluginsLoaded 为 true 后回退本地', () {
    app.pluginsLoaded = false;
    app.setSource('missing');
    expect(app.pendingPluginSource, isTrue);
    expect(app.effectiveSourceId, 'missing');

    app.pluginsLoaded = true;
    expect(app.pendingPluginSource, isFalse);
    expect(app.effectiveSourceId, 'local');
    expect(app.localMode, isTrue);
  });

  test('switching sources keeps the queue and closes Now Playing', () async {
    app.setSource('remote');
    app.playList([
      Track.of(
        const m.Track(id: '1', name: 'A', source: 'nosrc', duration: 1000),
      ),
    ]);
    app.openNowPlaying();
    expect(app.queue, isNotEmpty);
    final queueFrom = app.queueFrom;
    app.setSource('homeOnly');
    expect(app.queue, hasLength(1));
    expect(app.queue.single.ref?.source, 'nosrc');
    expect(app.npOpen, isFalse);
    expect(app.queueFrom, queueFrom);
    // Wait for _sync to fail fetching the URL, then dispose
    await Future<void>.delayed(const Duration(milliseconds: 350));
  });
}
