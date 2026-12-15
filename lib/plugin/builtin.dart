// Built-in plugins: Plex, Internet Radio, Audiobookshelf and PinePods ship
// inside the app (the repo's builtin/ folder, bundled as Flutter assets)
// instead of being installed, so they don't depend on anyone else keeping a
// plugin repo alive. They load like any plugin and can be disabled, but
// can't be uninstalled, updated or replaced by an installed plugin with the
// same id.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

/// Official catalog entries that a built-in plugin replaces, so the catalog
/// doesn't offer to install them on top.
const builtinReplacesOfficial = {'yesplaymusic.plex'};

/// Where the built-in plugins are at run time: Flutter copies assets next to
/// the executable (`data/flutter_assets` on Linux and Windows, the App
/// framework's resources on macOS). Tests point it elsewhere.
String builtinPluginsDir() {
  if (builtinPluginsDirOverride case final d?) return d;
  final exe = p.dirname(Platform.resolvedExecutable);
  if (Platform.isMacOS) {
    return p.join(
      exe,
      '..',
      'Frameworks',
      'App.framework',
      'Resources',
      'flutter_assets',
      'builtin',
    );
  }
  return p.join(exe, 'data', 'flutter_assets', 'builtin');
}

@visibleForTesting
String? builtinPluginsDirOverride;
