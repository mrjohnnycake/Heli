// Heli used to be called YesPlayMusic. On first launch under the new name,
// the old data folder (settings, plugin data, favorites…) and cache folder
// move to the new names, so nothing is lost.

import 'dart:io';

import 'package:path/path.dart' as p;

/// The data folder name before the rename, for [newName] ("Heli" or
/// "Heli-dev").
String oldDirName(String newName) =>
    newName.replaceFirst(RegExp('^Heli'), 'YesPlayMusic');

/// [path] with the folder called [newName] in it renamed to its old name;
/// null when no part of [path] is called [newName] (a custom cache folder).
String? oldPathFor(String path, String newName) {
  final parts = p.split(path);
  final i = parts.lastIndexOf(newName);
  if (i < 0) return null;
  parts[i] = oldDirName(newName);
  return p.joinAll(parts);
}

/// Moves the old folder [from] to [to]. When [to] already exists (the window
/// may have saved its size there first), the two are merged: what's only in
/// the old folder moves in, and where both have a file the new one is kept.
/// Absolute paths into the old folder inside JSON files (a station's own
/// artwork) are rewritten. Returns whether anything moved.
bool moveAppData({required String from, required String to}) {
  final old = Directory(from);
  if (!old.existsSync() || p.equals(from, to)) return false;
  final target = Directory(to);
  if (!target.existsSync()) {
    target.parent.createSync(recursive: true);
    old.renameSync(to);
  } else {
    _merge(old, to);
  }
  _rewritePaths(target, from, to);
  return true;
}

void _merge(Directory old, String to) {
  for (final e in old.listSync(followLinks: false)) {
    final dest = p.join(to, p.basename(e.path));
    final there = FileSystemEntity.typeSync(dest, followLinks: false);
    if (there == FileSystemEntityType.notFound) {
      e.renameSync(dest);
    } else if (e is Directory && there == FileSystemEntityType.directory) {
      _merge(e, dest);
    } else {
      e.deleteSync(recursive: true); // the new one wins
    }
  }
  old.deleteSync();
}

void _rewritePaths(Directory root, String from, String to) {
  // JSON escapes backslashes, so Windows paths appear doubled in the files
  final pairs = {
    from: to,
    from.replaceAll(r'\', r'\\'): to.replaceAll(r'\', r'\\'),
  };
  for (final e in root.listSync(recursive: true, followLinks: false)) {
    if (e is! File || !e.path.endsWith('.json')) continue;
    try {
      var s = e.readAsStringSync();
      var changed = false;
      for (final MapEntry(:key, :value) in pairs.entries) {
        if (s.contains(key)) {
          s = s.replaceAll(key, value);
          changed = true;
        }
      }
      if (changed) e.writeAsStringSync(s);
    } on FileSystemException {
      // unreadable: leave it
    }
  }
}

/// Marks [supportDir] as done, so a YesPlayMusic folder made later (the
/// original app is still installed) is left alone.
const movedMarker = '.moved-from-yesplaymusic';

/// Moves YesPlayMusic's data and cache folders to Heli's, once.
void migrateFromYesPlayMusic({
  required String supportDir,
  required List<String> caches,
}) {
  final marker = File(p.join(supportDir, movedMarker));
  if (marker.existsSync()) return;
  final name = p.basename(supportDir);
  for (final dir in [supportDir, ...caches]) {
    try {
      final old = oldPathFor(dir, name);
      if (old != null) moveAppData(from: old, to: dir);
    } on FileSystemException catch (e) {
      stderr.writeln('Moving YesPlayMusic data to Heli failed: $e');
    }
  }
  try {
    marker
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('');
  } on FileSystemException {
    // read-only home: try again next launch
  }
}
