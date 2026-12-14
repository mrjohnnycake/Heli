// Heli was YesPlayMusic: its data folder moves over on first launch.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:heli/rename_migration.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('heli-move'));
  tearDown(() => root.deleteSync(recursive: true));

  String path(String rel) => p.join(root.path, rel);
  void write(String rel, String text) => File(path(rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  test('old names map to new ones', () {
    expect(oldDirName('Heli'), 'YesPlayMusic');
    expect(oldDirName('Heli-dev'), 'YesPlayMusic-dev');
    expect(
      oldPathFor('/home/u/.cache/Heli', 'Heli'),
      '/home/u/.cache/YesPlayMusic',
    );
    expect(oldPathFor('/mnt/big/cache', 'Heli'), isNull);
  });

  test('the whole folder moves and paths inside follow', () {
    final oldCover = path(
      'share/YesPlayMusic/plugin-data/radio/covers/a-1.png',
    );
    write('share/YesPlayMusic/prefs.json', '{"localMusic":false}');
    write(
      'share/YesPlayMusic/plugin-data/radio/storage.json',
      '{"edits":{"a":{"cover":"$oldCover"}}}',
    );
    write('share/YesPlayMusic/plugin-data/radio/covers/a-1.png', 'png');

    migrateFromYesPlayMusic(
      supportDir: path('share/Heli'),
      caches: [path('share/Heli/cache')],
    );

    expect(Directory(path('share/YesPlayMusic')).existsSync(), isFalse);
    expect(
      File(path('share/Heli/prefs.json')).readAsStringSync(),
      '{"localMusic":false}',
    );
    final storage = File(path('share/Heli/plugin-data/radio/storage.json'))
        .readAsStringSync();
    expect(
      storage,
      contains(path('share/Heli/plugin-data/radio/covers/a-1.png')),
    );
    expect(storage, isNot(contains('YesPlayMusic')));
    expect(
      File(path('share/Heli/plugin-data/radio/covers/a-1.png')).existsSync(),
      isTrue,
    );
  });

  test('merges into a folder that already exists, keeping its files', () {
    write('share/YesPlayMusic/prefs.json', 'old prefs');
    write('share/YesPlayMusic/window.json', 'old window');
    write('share/YesPlayMusic/plugin-data/radio/storage.json', 'favorites');
    write('share/Heli/window.json', 'new window');
    write('share/Heli/plugin-data/plex/storage.json', 'plex');
    write('cache/YesPlayMusic/index.json', 'index');

    migrateFromYesPlayMusic(
      supportDir: path('share/Heli'),
      caches: [path('cache/Heli')],
    );

    expect(File(path('share/Heli/prefs.json')).readAsStringSync(), 'old prefs');
    expect(
      File(path('share/Heli/window.json')).readAsStringSync(),
      'new window',
    );
    expect(
      File(path('share/Heli/plugin-data/radio/storage.json'))
          .readAsStringSync(),
      'favorites',
    );
    expect(
      File(path('share/Heli/plugin-data/plex/storage.json')).existsSync(),
      isTrue,
    );
    expect(Directory(path('share/YesPlayMusic')).existsSync(), isFalse);
    expect(File(path('cache/Heli/index.json')).existsSync(), isTrue);
  });

  test('moves only once: a later YesPlayMusic folder stays put', () {
    write('share/YesPlayMusic/prefs.json', 'first');
    migrateFromYesPlayMusic(supportDir: path('share/Heli'), caches: []);
    // The original app, still installed, makes its folder again
    write('share/YesPlayMusic/prefs.json', 'original app');
    write('share/YesPlayMusic/plugins.json', 'original app');
    migrateFromYesPlayMusic(supportDir: path('share/Heli'), caches: []);

    expect(File(path('share/Heli/prefs.json')).readAsStringSync(), 'first');
    expect(File(path('share/Heli/plugins.json')).existsSync(), isFalse);
    expect(
      File(path('share/YesPlayMusic/prefs.json')).readAsStringSync(),
      'original app',
    );
  });

  test('nothing to do on a fresh install or after moving', () {
    expect(
      moveAppData(from: path('share/YesPlayMusic'), to: path('share/Heli')),
      isFalse,
    );
  });
}
