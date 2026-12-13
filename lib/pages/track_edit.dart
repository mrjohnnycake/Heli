import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../data.dart';
import '../l10n/l10n.dart';
import '../music/models.dart' as m;
import '../state.dart';
import '../theme.dart';
import '../ui.dart';
import 'common.dart' show InputBox;

// The Edit dialog for a song from a source that supports it (radio stations):
// pick your own artwork, hide genres you don't want and add your own.

/// Opens the Edit dialog for [t] after asking its source for the current values.
Future<void> showTrackEditor(BuildContext context, Track t) async {
  final r = t.ref;
  final app = context.appRead;
  final s = r == null ? null : app.sources[r.source];
  if (r == null || s == null) return;
  final l = context.l10n;
  final m.TrackEdit info;
  try {
    info = await s.trackEdit(r);
  } catch (_) {
    showToast(l.toastActionFailed(l.menuEditTrack));
    return;
  }
  if (!context.mounted) return;
  showDialogCard(
    context,
    title: t.title,
    width: 520,
    body: (close) => TrackEditor(track: t, info: info, close: close),
  );
}

@visibleForTesting
class TrackEditor extends StatefulWidget {
  const TrackEditor({
    super.key,
    required this.track,
    required this.info,
    required this.close,
  });
  final Track track;
  final m.TrackEdit info;
  final VoidCallback close;

  @override
  State<TrackEditor> createState() => _TrackEditorState();
}

class _TrackEditorState extends State<TrackEditor> {
  late final _custom = TextEditingController(
    text: widget.info.custom.join(', '),
  );
  final _focus = FocusNode();
  late final _hidden = {
    for (final g in widget.info.genres)
      if (g.hidden) g.name,
  };
  String? _picked;
  bool _original = false;
  bool _saving = false;

  @override
  void dispose() {
    _custom.dispose();
    _focus.dispose();
    super.dispose();
  }

  String get _cover {
    final i = widget.info;
    if (_picked != null) return _picked!;
    if (_original || i.cover.isEmpty) return i.original;
    return i.cover;
  }

  bool get _hasOwnCover =>
      _picked != null || (!_original && widget.info.cover.isNotEmpty);

  Future<void> _pick() async {
    final f = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Images',
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'],
        ),
      ],
      confirmButtonText: context.l10n.actionSelect,
    );
    if (f == null || !mounted) return;
    setState(() {
      _picked = f.path;
      _original = false;
    });
  }

  List<String> get _customList {
    final seen = <String>{};
    return [
      for (final g in _custom.text.split(','))
        if (g.trim().isNotEmpty && seen.add(g.trim().toLowerCase())) g.trim(),
    ];
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final ok = await context.appRead.saveTrackEdit(
      widget.track,
      image: _picked,
      removeCover: _original && _picked == null,
      cover: widget.info.cover,
      hidden: _hidden.toList(),
      custom: _customList,
    );
    if (!mounted) return;
    if (ok) {
      widget.close();
    } else {
      setState(() => _saving = false);
    }
  }

  Widget _label(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: tx(s, 13, w: w700, c: P.muted),
  );

  Widget _chip(String name) {
    final hidden = _hidden.contains(name);
    return Tap(
      key: ValueKey('track-edit-genre-$name'),
      toggled: !hidden,
      semanticLabel: name,
      onTap: () => setState(() {
        if (!_hidden.remove(name)) _hidden.add(name);
      }),
      builder: (_, h, _) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: squircle(
          16,
          color: hidden ? null : (h ? P.hover : P.raised),
          side: hidden ? BorderSide(color: h ? P.muted : P.faint) : null,
        ),
        child: Text(
          name,
          style: ts(13, w: w600, c: hidden ? P.faint : P.ink).copyWith(
            decoration: hidden ? TextDecoration.lineThrough : null,
            decorationColor: P.faint,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final genres = widget.info.genres;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(
          child: ScrollEdgeFade(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _label(l.editTrackCover),
                  Row(
                    children: [
                      Cover(
                        _cover,
                        key: const ValueKey('track-edit-cover'),
                        w: 88,
                        h: 88,
                        r: 12,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            Btn(
                              key: const ValueKey('track-edit-pick'),
                              label: l.editTrackChooseImage,
                              icon: 'plus',
                              size: BtnSize.s,
                              onTap: _pick,
                            ),
                            if (_hasOwnCover)
                              Btn(
                                key: const ValueKey('track-edit-original'),
                                label: l.editTrackOriginalImage,
                                size: BtnSize.s,
                                onTap: () => setState(() {
                                  _picked = null;
                                  _original = true;
                                }),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  _label(l.editTrackGenres),
                  if (genres.isEmpty)
                    tx(l.editTrackNoGenres, 12, w: w500, c: P.faint)
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [for (final g in genres) _chip(g.name)],
                    ),
                    const SizedBox(height: 8),
                    tx(
                      l.editTrackGenresHint,
                      12,
                      w: w500,
                      c: P.faint,
                      lines: 2,
                    ),
                  ],
                  const SizedBox(height: 22),
                  _label(l.editTrackCustom),
                  Container(
                    height: 44,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    decoration: squircle(22, color: P.raised),
                    child: InputBox(
                      key: const ValueKey('track-edit-custom'),
                      controller: _custom,
                      focusNode: _focus,
                      placeholder: l.editTrackCustomPlaceholder,
                      size: 14,
                      maxLength: 200,
                      onSubmitted: (_) => _save(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 24),
        Row(
          children: [
            Expanded(
              child: Btn(
                label: l.actionCancel,
                size: BtnSize.l,
                expand: true,
                onTap: widget.close,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Btn(
                key: const ValueKey('track-edit-save'),
                label: l.actionSave,
                size: BtnSize.l,
                kind: BtnKind.primary,
                expand: true,
                enabled: !_saving,
                onTap: _save,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
