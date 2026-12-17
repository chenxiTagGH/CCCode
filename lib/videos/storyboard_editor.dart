import 'dart:async';

import 'package:flutter/material.dart';

import '../chat/chat_models.dart';
import '../ide/ide_button.dart';
import '../ide/ide_dialog.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../theme/codicons.dart';
import 'storyboard_writer.dart';
import 'video_creation.dart';
import 'video_storyboard.dart';

Map<CameraMotion, String> cameraLabels(AppLocalizations l) => {
  CameraMotion.smart: l.videoSmart,
  CameraMotion.alternate: l.videoAlternate,
  CameraMotion.push: l.videoPush,
  CameraMotion.pull: l.videoPull,
  CameraMotion.pan: l.videoPan,
  CameraMotion.rise: l.videoRise,
  CameraMotion.still: l.videoStill,
};

Future<void> showStoryboard(
  BuildContext context,
  VideoCreation creation,
  List<ImageAttachment> images,
  String script,
  String? model,
) async {
  if (images.isEmpty) {
    creation.updateError(context.l10n.videoNoShots);
    return;
  }
  if (!creation.acceptsReferences(images.length, context.l10n)) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _StoryboardEditor(creation, images, script, model),
  );
}

class _StoryboardEditor extends StatefulWidget {
  const _StoryboardEditor(this.creation, this.images, this.script, this.model);
  final VideoCreation creation;
  final List<ImageAttachment> images;
  final String script;
  final String? model;

  @override
  State<_StoryboardEditor> createState() => _StoryboardEditorState();
}

class _StoryboardEditorState extends State<_StoryboardEditor> {
  final _stats = <PictureStats>[];
  late final List<PictureEdits?> _edits;
  late double _gain;
  bool _loading = true;
  bool _editedMotion = false;
  bool _editedText = false;
  String? _error;
  int _revision = 0;
  Completer<void>? _writing;

  @override
  void initState() {
    super.initState();
    _gain = widget.creation.volume;
    _edits = widget.creation.pictureEdits(widget.images);
    _inspect();
  }

  Future<void> _inspect() async {
    try {
      for (final (i, image) in widget.images.indexed) {
        final stats = await PictureStats.read(image.bytes, i);
        if (!mounted) return;
        _stats.add(stats);
      }
      setState(() => _loading = false);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = context.l10n.videoReadFailed;
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _writing?.complete();
    super.dispose();
  }

  void _edit(
    VideoShot shot, {
    String? label,
    String? caption,
    CameraMotion? motion,
  }) {
    if (motion != null) _editedMotion = true;
    if (label != null || caption != null) _editedText = true;
    final scene = shot.scene;
    final prev = _edits[scene.source];
    final old = prev?.copies[scene.part] ?? shot.copy;
    _edits[scene.source] = PictureEdits(
      split: prev?.split,
      copies: {
        ...?prev?.copies,
        scene.part: (
          label: label ?? old.label,
          caption: caption ?? old.caption,
          motion: motion ?? old.motion,
        ),
      },
    );
  }

  Future<void> _write(VideoBoard board) async {
    final l = context.l10n;
    final choice = await showIdeDialog(
      context,
      message: l.videoSendTitle,
      detail: l.videoSendDetail,
      buttons: [l.videoSend],
      type: IdeDialogType.question,
    );
    if (!mounted || choice != 0) return;
    final stop = Completer<void>();
    setState(() {
      _writing = stop;
      _error = null;
    });
    try {
      final copies = await writeStoryboard(
        widget.images,
        board,
        l.localeName.startsWith('zh'),
        widget.model,
        stop,
      );
      if (!mounted || stop.isCompleted) return;
      for (final (i, copy) in copies.indexed) {
        _edit(
          board.shots[i],
          label: copy.label,
          caption: copy.caption,
          motion: copy.motion,
        );
      }
      _revision++;
    } on FormatException {
      _error = l.videoInvalid;
    } catch (_) {
      _error = l.videoWriteFailed;
    } finally {
      if (mounted) setState(() => _writing = null);
    }
  }

  Widget _field(String name, String value, ValueChanged<String> change) =>
      TextFormField(
        initialValue: value,
        enabled: _writing == null,
        style: TextStyle(fontSize: 13, color: AppColors.text),
        decoration: InputDecoration(
          isDense: true,
          labelText: name,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 9,
            vertical: 10,
          ),
          labelStyle: TextStyle(color: AppColors.textMuted),
          border: const OutlineInputBorder(),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: AppColors.border),
          ),
          filled: true,
          fillColor: AppColors.code,
        ),
        onChanged: (text) => setState(() => change(text)),
      );

  Widget _row(VideoBoard board, int index) {
    final l = context.l10n;
    final shot = board.shots[index], labels = cameraLabels(l);
    final scene = shot.scene, source = scene.source;
    final split = scene.part != ShotPart.whole;
    final camera = _editedMotion || widget.creation.motion == CameraMotion.smart
        ? shot.copy.motion
        : shot.motion;
    final side = switch (scene.part) {
      ShotPart.left => l.videoLeft,
      ShotPart.right => l.videoRight,
      ShotPart.whole => '',
    };
    String time(double n) => (n / VideoSettings.fps).toStringAsFixed(1);
    final start = time(shot.start + (index == 0 ? 0 : board.overlap / 2));
    final end = time(
      shot.end - (index == board.shots.length - 1 ? 0 : board.overlap / 2),
    );
    return Padding(
      key: ValueKey((_revision, source, scene.part)),
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 72,
              height: 96,
              child: FittedBox(
                fit: BoxFit.cover,
                child: ClipRect(
                  child: Align(
                    widthFactor: split ? 0.5 : 1,
                    heightFactor: 1,
                    alignment: scene.part == ShotPart.right
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Image.memory(
                      widget.images[source].bytes,
                      cacheWidth: 256,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      '${(index + 1).toString().padLeft(2, '0')}   $start – ${end}s  $side',
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<CameraMotion>(
                        isDense: true,
                        value: camera,
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: AppColors.text, fontSize: 12),
                        dropdownColor: AppColors.surfaceRaised,
                        items: [
                          for (final motion in labels.keys)
                            if (motion != CameraMotion.alternate)
                              DropdownMenuItem(
                                value: motion,
                                child: Text(
                                  motion == CameraMotion.smart &&
                                          camera == CameraMotion.smart
                                      ? '${l.videoSmart} · ${labels[shot.motion]}'
                                      : labels[motion]!,
                                ),
                              ),
                        ],
                        onChanged: _writing != null
                            ? null
                            : (motion) =>
                                  setState(() => _edit(shot, motion: motion)),
                      ),
                    ),
                    if (scene.part != ShotPart.right)
                      IdeButton(
                        label: split ? l.videoFull : l.videoSplit,
                        secondary: true,
                        icon: Codicons.splitHorizontal,
                        onPressed: _writing != null
                            ? null
                            : () => setState(() {
                                _edits[source] = PictureEdits(
                                  split: !split,
                                  copies: _edits[source]?.copies ?? const {},
                                );
                                _revision++;
                              }),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    if (widget.creation.captions != CaptionStyle.simple) ...[
                      Expanded(
                        flex: 2,
                        child: _field(
                          l.videoLabel,
                          shot.copy.label,
                          (text) => _edit(shot, label: text),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      flex: 4,
                      child: _field(
                        shot.title.isEmpty ? l.videoLine : l.videoTagline,
                        shot.copy.caption,
                        (text) => _edit(shot, caption: text),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final creation = widget.creation;
    final draft = creation.settingsFor(
      widget.images,
      l,
      draft: _edits,
      editedMotion: _editedMotion,
      editedText: _editedText,
    );
    final board = _stats.length != widget.images.length
        ? null
        : VideoBoard.plan(_stats, widget.script, draft);
    final busy = _writing != null;
    final hint = TextStyle(fontSize: 12, color: AppColors.textMuted);
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: AppColors.border),
      ),
      backgroundColor: AppColors.surface,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720, maxHeight: 810),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l.videoSmart,
                      style: TextStyle(
                        color: AppColors.text,
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    '${creation.aspect}   ·   ${creation.seconds}s   ·   ${creation.resolution}p',
                    style: hint,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(l.videoBoardHelp, style: hint),
              if (board != null && board.shots.last.title.isNotEmpty)
                Text(
                  '${l.videoEndTitle}  ·  ${board.shots.last.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: hint,
                ),
              const SizedBox(height: 8),
              if (_loading || busy) const LinearProgressIndicator(minHeight: 2),
              if (board != null)
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: board.shots.length,
                    separatorBuilder: (_, index) =>
                        Divider(height: 1, color: AppColors.border),
                    itemBuilder: (_, i) => _row(board, i),
                  ),
                ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (board != null && creation.music != MusicStyle.none)
                Row(
                  children: [
                    Text(l.videoVolume, style: hint),
                    Expanded(
                      child: Slider(
                        value: _gain,
                        divisions: 20,
                        onChanged: busy
                            ? null
                            : (v) => setState(() => _gain = v),
                      ),
                    ),
                    Text('${(_gain * 100).round()}%', style: hint),
                  ],
                ),
              if (creation.motion != CameraMotion.smart ||
                  creation.captions == CaptionStyle.none)
                Text(l.videoEnable, style: hint),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (board != null) ...[
                      IdeButton(
                        label: busy ? l.videoWriting : l.videoWrite,
                        icon: Codicons.sparkle,
                        secondary: true,
                        spinning: busy,
                        onPressed: busy ? null : () => _write(board),
                      ),
                      IdeButton(
                        label: l.videoReset,
                        secondary: true,
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                _edits.fillRange(0, _edits.length, null);
                                _editedMotion = true;
                                _editedText = true;
                                _error = null;
                                _revision++;
                              }),
                      ),
                    ],
                    IdeButton(
                      label: l.commonCancel,
                      secondary: true,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                    IdeButton(
                      label: l.commonSave,
                      onPressed: board == null || busy
                          ? null
                          : () {
                              creation.saveBoard(widget.images, draft, _gain);
                              Navigator.of(context).pop();
                            },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
