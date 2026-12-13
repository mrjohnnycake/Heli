// The plugins shipped in builtin/ are real, parse, and are bundled as assets.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:yesplaymusic/pages/plugin_ui.dart' show shownOfficialPlugins;
import 'package:yesplaymusic/plugin/manifest.dart';
import 'package:yesplaymusic/state.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dirs = [
    for (final e in Directory('builtin').listSync())
      if (e is Directory) e.path,
  ]..sort();

  test('Plex, Internet Radio and Audiobookshelf ship built in', () {
    final ids = {
      for (final d in dirs)
        PluginManifest.parse(File(p.join(d, 'plugin.json')).readAsStringSync())
            .id,
    };
    expect(ids, {'plex', 'mrjohnnycake.radio', 'audiobookshelf'});
  });

  test('every built-in folder is bundled as an asset', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    for (final d in dirs) {
      for (final sub in [
        d,
        for (final e in Directory(d).listSync(recursive: true))
          if (e is Directory) e.path,
      ]) {
        expect(pubspec, contains('- ${p.posix.joinAll(p.split(sub))}/'));
      }
    }
  });

  test('the catalog no longer offers Plex', () {
    expect(
      shownOfficialPlugins.map((o) => o.id),
      isNot(contains('yesplaymusic.plex')),
    );
  });

  test('built-in plugins are never checked for updates', () {
    final app = AppState();
    addTearDown(app.dispose);
    app.builtinPlugins = {'plex'};
    expect(app.isBuiltinPlugin('plex'), isTrue);
    expect(app.canCheckPluginUpdate('plex'), isFalse);
  });
}
