import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yesplaymusic/pages/plugin_install.dart';
import 'package:yesplaymusic/pages/plugin_settings.dart';
import 'package:yesplaymusic/pages/plugin_ui.dart';
import 'package:yesplaymusic/plugin/installer.dart';
import 'package:yesplaymusic/plugin/manifest.dart';
import 'package:yesplaymusic/state.dart';
import 'package:yesplaymusic/ui.dart';

import 'pages_smoke_test.dart' show appFor, prepareEnv;

Future<void> _frames(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
}

String _writeNavPlugin(String root) {
  final dir = p.join(root, 'nav-fixture');
  File(p.join(dir, 'plugin.json'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      jsonEncode({
        'id': 'navfixture',
        'name': 'Nav Fixture',
        'version': '1.0.0',
        'main': 'index.js',
        'navigation': [
          {'title': '排行榜', 'page': 'charts'},
        ],
      }),
    );
  File(
    p.join(dir, 'index.js'),
  ).writeAsStringSync('export function search() { return { tracks: [] }; }\n');
  return dir;
}

/// plugin.json `navigation` was never consumed by the sidebar, so a legacy
/// manifest that still has it must not advertise its entries as capabilities.
void _expectNoNavChip() {
  final chips = find
      .byType(InfoChip)
      .evaluate()
      .map((e) => e.widget as InfoChip)
      .toList();
  expect(chips.where((c) => c.label == '排行榜'), isEmpty);
  expect(chips, isNotEmpty);
}

Future<void> _closeDialog(WidgetTester t) async {
  final close = find.byWidgetPredicate(
    (w) => w is IconBtn && w.icon == 'close',
  );
  t.widget<IconBtn>(close.first).onTap?.call();
  await _frames(t);
}

Future<GlobalKey> _boot(
  WidgetTester t,
  AppState app, {
  Locale locale = const Locale('zh'),
}) async {
  t.view.physicalSize = const Size(1280, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  final probe = GlobalKey();
  await t.pumpWidget(
    appFor(
      app,
      child: SizedBox.expand(key: probe),
      locale: locale,
    ),
  );
  await _frames(t);
  return probe;
}

void main() {
  setUpAll(prepareEnv);

  testWidgets('plugin settings ignores legacy navigation entries', (t) async {
    final app = AppState();
    addTearDown(app.dispose);
    final temp = Directory.systemTemp.createTempSync('ypm_nav_chip_test_');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final dir = _writeNavPlugin(temp.path);
    final mf = PluginManifest.parse(
      File(p.join(dir, 'plugin.json')).readAsStringSync(),
    );
    final probe = await _boot(t, app);

    showPluginSettings(probe.currentContext!, mf, dir);
    await _frames(t);

    expect(t.takeException(), isNull);
    _expectNoNavChip();
    await _closeDialog(t);
  });

  testWidgets('built-in plugin settings have no version or update section', (
    t,
  ) async {
    final app = AppState();
    addTearDown(app.dispose);
    final temp = Directory.systemTemp.createTempSync('ypm_builtin_test_');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final dir = _writeNavPlugin(temp.path);
    final mf = PluginManifest.parse(
      File(p.join(dir, 'plugin.json')).readAsStringSync(),
    );
    final probe = await _boot(t, app);

    showPluginSettings(probe.currentContext!, mf, dir);
    await _frames(t);
    expect(find.text('自动更新'), findsOneWidget);
    expect(find.text('v1.0.0'), findsOneWidget);
    await _closeDialog(t);

    app.builtinPlugins = {mf.id};
    showPluginSettings(probe.currentContext!, mf, dir);
    await _frames(t);
    expect(find.text('自动更新'), findsNothing);
    expect(find.text('更新'), findsNothing);
    expect(
      find.text('v1.0.0'),
      findsNothing,
      reason: 'no version for built-ins',
    );
    expect(find.text('内置'), findsOneWidget);
    expect(t.takeException(), isNull);
    await _closeDialog(t);
  });

  testWidgets('settings footer buttons fit their English labels', (t) async {
    final app = AppState();
    addTearDown(app.dispose);
    final temp = Directory.systemTemp.createTempSync('ypm_footer_test_');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final dir = _writeNavPlugin(temp.path);
    // A setting, so the footer has Cancel and Save rather than Done
    final json = File(p.join(dir, 'plugin.json'));
    json.writeAsStringSync(
      jsonEncode({
        ...jsonDecode(json.readAsStringSync()) as Map,
        'settings': [
          {'key': 'server', 'label': 'Server'},
        ],
      }),
    );
    final mf = PluginManifest.parse(
      File(p.join(dir, 'plugin.json')).readAsStringSync(),
    );
    // Larger system text (desktop text scaling) is where "Cancel" got cut off
    t.platformDispatcher.textScaleFactorTestValue = 1.25;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final probe = await _boot(t, app, locale: const Locale('en'));

    showPluginSettings(probe.currentContext!, mf, dir);
    await _frames(t);
    for (final label in ['Cancel', 'Save']) {
      final text = t.renderObject<RenderParagraph>(find.text(label));
      expect(text.didExceedMaxLines, isFalse, reason: label);
      expect(
        text.size.width,
        greaterThanOrEqualTo(text.getMaxIntrinsicWidth(double.infinity) - 0.5),
        reason: '$label is cut off',
      );
    }
    expect(find.text('Uninstall Plugin'), findsOneWidget);

    await _closeDialog(t);
    app.builtinPlugins = {mf.id};
    showPluginSettings(probe.currentContext!, mf, dir);
    await _frames(t);
    expect(find.text('Uninstall Plugin'), findsNothing);
    await _closeDialog(t);
  });

  testWidgets('plugin install review ignores legacy navigation entries', (
    t,
  ) async {
    final app = AppState();
    addTearDown(app.dispose);
    final temp = Directory.systemTemp.createTempSync('ypm_nav_chip_test_');
    addTearDown(() {
      try {
        temp.deleteSync(recursive: true);
      } catch (_) {}
    });
    final source = _writeNavPlugin(temp.path);
    final pkg = (await t.runAsync(
      () => fetchPluginFromFolder(source, pluginsRoot: AppState.pluginsDir()),
    ))!;
    addTearDown(pkg.discard);
    final probe = await _boot(t, app);

    showInstallPlugin(probe.currentContext!, package: pkg);
    await _frames(t);

    expect(t.takeException(), isNull);
    _expectNoNavChip();
    await _closeDialog(t);
  });
}
