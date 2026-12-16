// The built-in Internet Radio plugin, run in the real plugin engine on saved
// favorites (no network): genre filtering, name genres and station edits.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:heli/music/source.dart';
import 'package:heli/plugin/plugin_source.dart';

Map<String, Object?> _fav(String id, String name, String tags) => {
  'id': id,
  'name': name,
  'artists': [
    {'id': '', 'name': ''},
  ],
  'album': {'id': '', 'name': 'Germany', 'imageUrl': 'https://x/$id.png'},
  'station': {
    'tags': tags,
    'places': ['Germany', 'DE'],
    'codec': 'MP3',
    'bitrate': 128,
  },
};

void main() {
  late Directory data;
  late PluginSource radio;

  setUp(() async {
    data = Directory.systemTemp.createTempSync('ypm-radio');
    final store = Directory(p.join(data.path, 'mrjohnnycake.radio'))
      ..createSync(recursive: true);
    File(p.join(store.path, 'storage.json')).writeAsStringSync(
      jsonEncode({
        'favorites': [
          _fav('a', 'Rock FM', 'rock,germany,de,64kbps,aac,metal,punk,ska'),
          _fav('b', 'Comedy Beast Radio', 'new york,usa'),
        ],
      }),
    );
    radio = await PluginSource.start('builtin/radio', dataRoot: data.path);
  });
  tearDown(() async {
    await radio.close();
    data.deleteSync(recursive: true);
  });

  Future<Map<String, (List<String>, String)>> liked() async => {
    for (final t in (await radio.liked()).tracks)
      t.id: (t.genres, t.album.imageUrl),
  };

  test('places and formats are left out; genres come from the name', () async {
    final l = await liked();
    expect(l['a']!.$1, ['Rock', 'Metal', 'Punk']);
    expect(l['b']!.$1, ['Comedy']);
    expect(radio.can(Op.trackEdit) && radio.can(Op.saveTrackEdit), isTrue);
  });

  test('edits hide genres, add genres and swap the cover', () async {
    final a = (await radio.liked()).tracks.firstWhere((t) => t.id == 'a');
    final before = await radio.trackEdit(a);
    expect(before.genres.map((g) => g.name), ['Rock', 'Metal', 'Punk', 'Ska']);
    expect(before.original, 'https://x/a.png');
    expect(before.cover, '');

    final saved = await radio.saveTrackEdit(
      a,
      cover: '/covers/a-1.png',
      hidden: ['Metal'],
      custom: ['Hard Rock'],
    );
    expect(saved!.genres, ['Hard Rock', 'Rock', 'Punk', 'Ska']);
    expect(saved.album.imageUrl, '/covers/a-1.png');
    expect(saved.source, radio.id);
    final l = await liked();
    expect(l['a']!.$1, ['Hard Rock', 'Rock', 'Punk', 'Ska']);
    expect(l['a']!.$2, '/covers/a-1.png');

    final after = await radio.trackEdit(a);
    expect(after.cover, '/covers/a-1.png');
    expect(after.custom, ['Hard Rock']);
    expect(
      [
        for (final g in after.genres)
          if (g.hidden) g.name,
      ],
      ['Metal'],
    );

    // Clearing everything goes back to the directory's values
    await radio.saveTrackEdit(a, cover: '', hidden: [], custom: []);
    final back = await liked();
    expect(back['a']!.$1, ['Rock', 'Metal', 'Punk']);
    expect(back['a']!.$2, 'https://x/a.png');

    // The plugin's storage is written indented, so it's readable by hand
    final stored = File(p.join(data.path, 'mrjohnnycake.radio', 'storage.json'))
        .readAsStringSync();
    expect(stored, startsWith('{\n  "'));
    expect(jsonDecode(stored), isA<Map<String, Object?>>());
  });
}
