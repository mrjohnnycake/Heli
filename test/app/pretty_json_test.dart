// prefs.json is written indented with keys in A–Z order, so it's readable
// by hand, and still reads back the same.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:heli/state.dart';

void main() {
  test('prettyJson indents and sorts keys at every level', () {
    final value = {
      'source': 'pinepods',
      'bookSpeeds': {'z:1': 1.5, 'a:2': 2.0},
      'oldestFirst': ['@pinepods/7'],
      'keepRunning': false,
    };
    final text = AppState.prettyJson(value);
    expect(text, '''{
  "bookSpeeds": {
    "a:2": 2.0,
    "z:1": 1.5
  },
  "keepRunning": false,
  "oldestFirst": [
    "@pinepods/7"
  ],
  "source": "pinepods"
}
''');
    expect(jsonDecode(text), value);
  });
}
