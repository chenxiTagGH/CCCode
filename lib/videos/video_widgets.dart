import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../chat/composer/composer_picker.dart';
import '../ide/ide_button.dart';
import '../ide/ide_hover.dart';
import '../kernel/kernel_types.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../theme/codicons.dart';
import '../workspace/editor_launcher.dart' show openExternal;
import '../workspace/window_controls.dart';
import 'video_creation.dart';
import 'video_renderer.dart';
import 'storyboard_editor.dart';

class VideoToolbar extends StatelessWidget {
  const VideoToolbar({
    super.key,
    required this.creation,
    required this.mode,
    required this.focusNode,
    required this.tapRegionGroupId,
    required this.onAttach,
    required this.sendButton,
    required this.onBoard,
  });
  final VideoCreation creation;
  final Widget mode;
  final FocusNode focusNode;
  final Object? tapRegionGroupId;
  final VoidCallback? onAttach;
  final Widget Function() sendButton;
  final VoidCallback onBoard;

  Widget _choice<T>(
    String title,
    IconData icon,
    Map<T, String> labels,
    T current,
    ValueChanged<T> change,
  ) {
    final options = [
      for (final entry in labels.entries)
        KernelOption('${entry.key}', entry.value, icon, ''),
    ];
    return Semantics(
      container: true,
      child: ComposerPicker(
        title: title,
        tooltip: title,
        options: options,
        describes: false,
        menuWidth: 180,
        selected: options.firstWhere((o) => o.id == '$current'),
        focusNode: focusNode,
        tapRegionGroupId: tapRegionGroupId,
        onSelected: (option) => creation.update(
          () => change(labels.keys.firstWhere((k) => '$k' == option.id)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: creation,
    builder: (context, _) {
      final l = context.l10n;
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Row(
          children: [
            Semantics(container: true, child: mode),
            const SizedBox(width: 6),
            Expanded(
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 2,
                children: [
                  IdeHover(
                    message: l.videoInfo,
                    child: Text(
                      l.videoLocal,
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _choice(
                    l.imageAspect,
                    Codicons.screenFull,
                    {
                      for (final a in ['16:9', '9:16', '1:1']) a: a,
                    },
                    creation.aspect,
                    (v) => creation.aspect = v,
                  ),
                  _choice(
                    l.videoLength,
                    Codicons.clock,
                    {
                      for (final n in [5, 10, 15, 30]) n: '${n}s',
                    },
                    creation.seconds,
                    (v) => creation.seconds = v,
                  ),
                  _choice(
                    l.videoResolution,
                    Codicons.deviceCamera,
                    {720: '720p', 1080: '1080p'},
                    creation.resolution,
                    (v) => creation.resolution = v,
                  ),
                  _choice(
                    l.videoMotion,
                    Codicons.move,
                    cameraLabels(l),
                    creation.motion,
                    (v) => creation.motion = v,
                  ),
                  _choice(
                    l.videoTransition,
                    Codicons.arrowSwap,
                    {
                      VideoTransition.light: l.videoLight,
                      VideoTransition.fade: l.videoFade,
                      VideoTransition.wipe: l.videoWipe,
                      VideoTransition.cut: l.videoCut,
                    },
                    creation.transition,
                    (v) => creation.transition = v,
                  ),
                  _choice(
                    l.videoCaptions,
                    Codicons.symbolText,
                    {
                      CaptionStyle.cinema: l.videoCinema,
                      CaptionStyle.simple: l.videoSimple,
                      CaptionStyle.none: l.videoNoCaptions,
                    },
                    creation.captions,
                    (v) => creation.captions = v,
                  ),
                  _choice(
                    l.videoMusic,
                    creation.music == MusicStyle.none
                        ? Codicons.mute
                        : Codicons.unmute,
                    {
                      MusicStyle.mountain: l.videoMountain,
                      MusicStyle.piano: l.videoPiano,
                      MusicStyle.none: l.videoSilent,
                    },
                    creation.music,
                    (v) => creation.music = v,
                  ),
                  IdeButton(
                    label: l.videoBoard,
                    secondary: true,
                    icon: Codicons.listOrdered,
                    onPressed: creation.busy ? null : onBoard,
                  ),
                ],
              ),
            ),
            if (onAttach != null)
              IdeActionButton(
                icon: Codicons.add,
                tooltip: l.videoAdd,
                onPressed: onAttach,
              ),
            const SizedBox(width: 4),
            sendButton(),
          ],
        ),
      );
    },
  );
}

class VideoResults extends StatelessWidget {
  const VideoResults({
    super.key,
    required this.creation,
    required this.maxWidth,
  });
  final VideoCreation creation;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: creation,
    builder: (context, _) {
      final l = context.l10n;
      final muted = TextStyle(color: AppColors.textMuted, fontSize: 12.5);
      return ColoredBox(
        color: AppColors.code,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
              itemCount: creation.results.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (creation.busy) ...[
                        Text(
                          '${l.videoProgress} · ${(creation.progress * 100).floor()}%',
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: creation.progress == 0
                              ? null
                              : creation.progress,
                          minHeight: 2,
                        ),
                      ] else
                        Text(l.videoInfo, style: muted),
                      if (creation.error case final error?)
                        Row(
                          children: [
                            Expanded(
                              child: SelectableText(
                                error,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ),
                            IdeActionButton(
                              icon: Codicons.close,
                              tooltip: l.commonClose,
                              onPressed: () => creation.updateError(null),
                            ),
                          ],
                        ),
                    ],
                  );
                }
                final result = creation.results[index - 1];
                final s = result.settings;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 18),
                  child: Row(
                    children: [
                      IdeActionButton(
                        icon: Codicons.playCircle,
                        iconSize: 25,
                        size: 36,
                        tooltip: l.videoPlay,
                        onPressed: () => openExternal(result.path),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.basename(result.path),
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: AppColors.text),
                            ),
                            Text(
                              '${s.width} × ${s.height} · ${s.seconds}s · ${VideoSettings.fps} FPS · ${l.queuedImages(result.images)} · ${switch (s.music) {
                                MusicStyle.none => l.videoSilent,
                                MusicStyle.piano => l.videoPiano,
                                MusicStyle.mountain => l.videoMountain,
                              }}',
                              style: muted,
                            ),
                          ],
                        ),
                      ),
                      IdeActionButton(
                        icon: Codicons.folderOpened,
                        tooltip: l.revealInFileManager,
                        onPressed: () =>
                            WindowControls.revealInFileManager(result.path),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
