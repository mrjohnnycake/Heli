import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'data.dart';
import 'playback_artwork.dart';
import 'state.dart';

/// Sends a desktop system notification when playback switches to another track,
/// and when a live station announces a new song (its ICY title, shown as the
/// song with the station underneath). Each has its own setting.
///
/// Native handlers live in:
/// - macOS: `macos/Runner/MainFlutterWindow.swift` (`UNUserNotificationCenter`)
/// - Windows: `windows/runner/notifications.cpp` (`ToastNotificationManager`)
/// - Linux: `linux/runner/my_application.cc` (`org.freedesktop.Notifications`)
class TrackNotificationService {
  TrackNotificationService(
    this.app, {
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting this.debounce = const Duration(milliseconds: 350),
    @visibleForTesting Future<String?> Function(String cover)? resolveArtwork,
    @visibleForTesting bool? supported,
  }) : _channel = channel ?? _defaultChannel,
       _resolveArtwork = resolveArtwork ?? _defaultResolveArtwork,
       _supported =
           supported ??
           (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  final AppState app;

  static const _defaultChannel = MethodChannel('yesplaymusic/notifications');
  static const notificationId = 'yesplaymusic.track_change';

  final MethodChannel _channel;
  final Duration debounce;
  final Future<String?> Function(String cover) _resolveArtwork;
  final bool _supported;

  bool _attached = false;
  String? _lastKey;

  /// The station song last seen ("key|title"), so each one notifies once.
  String? _lastSong;
  Timer? _timer;
  int _revision = 0;

  void attach() {
    if (!_supported || _attached) return;
    _attached = true;
    // Capture the restored track so startup state restoration (or resuming that
    // same restored track) does not misfire a track-change notification.
    _lastKey = identical(app.track, Track.none) ? null : app.track.key;
    _lastSong = _songKey();
    app.addListener(_onStateChanged);
  }

  void detach() {
    if (!_attached) return;
    _attached = false;
    _cancelPending();
    app.removeListener(_onStateChanged);
  }

  void _onStateChanged() {
    final t = app.track;
    if (identical(t, Track.none)) {
      _lastKey = null;
      _cancelPending();
      return;
    }
    if (!app.playing) {
      _cancelPending();
      return;
    }
    final key = t.key;
    if (key == _lastKey) {
      _onSong(t);
      return;
    }
    _lastKey = key;
    _lastSong = _songKey();
    if (!app.trackChangeNotification) {
      _cancelPending();
      return;
    }
    if (t.title.trim().isEmpty) {
      _cancelPending();
      return;
    }
    _schedule(t._asNote, () => app.trackChangeNotification);
  }

  String? _songKey() {
    final song = app.streamTitle;
    return song == null ? null : '${app.track.key}|$song';
  }

  /// Same track, new on-air song: notify with the song as the title and the
  /// station as the body. Replaces the station's own notification (same id).
  void _onSong(Track t) {
    final key = _songKey();
    if (key == null || key == _lastSong) return;
    _lastSong = key;
    if (!app.stationSongNotification) return;
    _schedule((
      title: app.streamTitle!,
      body: t.title.trim(),
      cover: t.cover,
    ), () => app.stationSongNotification);
  }

  void _cancelPending() {
    _timer?.cancel();
    _timer = null;
    _revision++;
  }

  void _schedule(_Note note, bool Function() allowed) {
    _timer?.cancel();
    final rev = ++_revision;
    if (debounce <= Duration.zero) {
      unawaited(_deliver(note, rev, allowed));
      return;
    }
    _timer = Timer(debounce, () {
      _timer = null;
      unawaited(_deliver(note, rev, allowed));
    });
  }

  Future<void> _deliver(_Note note, int rev, bool Function() allowed) async {
    if (!_attached || rev != _revision || !app.playing || !allowed()) {
      return;
    }
    String? artworkPath;
    if (note.cover.isNotEmpty) {
      try {
        artworkPath = await _resolveArtwork(note.cover)
            .timeout(const Duration(seconds: 2));
      } catch (_) {
        artworkPath = null;
      }
    }
    if (!_attached || rev != _revision || !app.playing || !allowed()) {
      return;
    }
    final title = note.title.trim();
    if (title.isEmpty) return;
    final body = note.body.trim();
    try {
      await _channel.invokeMethod<void>('show', {
        'id': notificationId,
        'title': title,
        'body': body,
        if (artworkPath != null && artworkPath.isNotEmpty)
          'artworkPath': artworkPath,
      });
    } catch (_) {
      // Notification failures (or missing handlers in tests) are non-fatal.
    }
  }

  static int _coverSlot = 0;

  static Future<String?> _defaultResolveArtwork(String cover) async {
    final uri = Uri.tryParse(cover);
    if (uri?.scheme != 'http' && uri?.scheme != 'https') {
      final file = uri?.scheme == 'file' ? File.fromUri(uri!) : File(cover);
      final lower = file.path.toLowerCase();
      if ((lower.endsWith('.jpg') ||
              lower.endsWith('.jpeg') ||
              lower.endsWith('.png')) &&
          await file.exists()) {
        return file.path;
      }
    }
    final bytes = await loadPlaybackArtwork(cover);
    if (bytes.isEmpty) return null;
    final ext = _isPng(bytes) ? '.png' : '.jpg';
    final slot = (_coverSlot++) & 1;
    final out = File(
      p.join(AppState.supportDir(), 'cache', 'notification_cover_$slot$ext'),
    );
    await out.parent.create(recursive: true);
    await out.writeAsBytes(bytes, flush: true);
    return out.path;
  }

  static bool _isPng(Uint8List bytes) =>
      bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;
}

/// What a notification says.
typedef _Note = ({String title, String body, String cover});

extension on Track {
  _Note get _asNote => (title: title, body: artist, cover: cover);
}
