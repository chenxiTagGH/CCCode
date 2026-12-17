import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../chat/chat_models.dart';
import '../chat/widgets/image_thumbnails.dart';
import '../ide/ide_hover.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../theme/codicons.dart';
import '../workspace/window_controls.dart';
import 'image_creation.dart';
import 'image_tools.dart';

/// Show local results in the conversation area without appending artificial
/// messages to the agent's transcript or resetting its scroll position.
class ImageResults extends StatelessWidget {
  const ImageResults({
    super.key,
    required this.creation,
    required this.maxWidth,
    required this.onEdit,
    required this.onVideo,
    required this.onReuse,
  });

  final ImageCreation creation;
  final double maxWidth;
  final ValueChanged<String> onEdit;
  final ValueChanged<ImageAttachment> onVideo;
  final ValueChanged<String> onReuse;

  static Future<ImageAttachment?> _load(String path) async {
    try {
      final input = await ImageHost('.').readImage(path);
      return ImageAttachment(
        bytes: input.bytes,
        mediaType: input.mediaType,
        name: input.name,
      );
    } on ImageToolError {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: creation,
    builder: (context, _) {
      if (creation.batches.isEmpty &&
          !creation.busy &&
          creation.error == null) {
        return const SizedBox.shrink();
      }
      return ColoredBox(
        color: AppColors.code,
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: ListView.builder(
              reverse: true,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              itemCount: creation.batches.length + 1,
              itemBuilder: (context, i) {
                if (i > 0) return _batch(context, creation.batches[i - 1]);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (creation.busy) ...[
                      Text(context.l10n.toolGeneratingImage),
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(minHeight: 2),
                    ],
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
                            tooltip: MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                            onPressed: () => creation.updateError(null),
                          ),
                        ],
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );

  Widget _batch(BuildContext context, ImageBatch batch) {
    final l = context.l10n;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: SelectableText(batch.prompt)),
              IdeActionButton(
                icon: Codicons.copy,
                tooltip: l.imageCopyPrompt,
                onPressed: () =>
                    Clipboard.setData(ClipboardData(text: batch.prompt)),
              ),
            ],
          ),
          Row(
            children: [
              Flexible(
                child: Text(
                  '${batch.model} · ${batch.aspect}',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                ),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                icon: const Icon(Codicons.settingsGear, size: 14),
                label: Text(l.imageReuse),
                onPressed: () {
                  creation.reuse(batch);
                  onReuse(batch.prompt);
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final (i, path) in batch.paths.indexed)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: batch.paths.length == 1 ? 480 : 300,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      InkWell(
                        onTap: () => showImageGallery(
                          context,
                          count: batch.paths.length,
                          index: i,
                          load: (index) => _load(batch.paths[index]),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.file(
                            File(path),
                            cacheWidth: 960,
                            fit: BoxFit.contain,
                            errorBuilder: (context, _, _) =>
                                const Icon(Icons.broken_image_outlined),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Flexible(
                            child: TextButton.icon(
                              icon: const Icon(Codicons.edit, size: 14),
                              label: Text(
                                l.imageContinue,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: () => onEdit(path),
                            ),
                          ),
                          Flexible(
                            child: TextButton.icon(
                              icon: const Icon(
                                Codicons.deviceCameraVideo,
                                size: 14,
                              ),
                              label: Text(
                                l.videoFromImage,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: () async {
                                final frame = await _load(path);
                                if (!context.mounted) return;
                                if (frame == null) {
                                  creation.updateError(l.imageFilesOnly);
                                } else {
                                  onVideo(frame);
                                }
                              },
                            ),
                          ),
                          IdeActionButton(
                            icon: Codicons.folderOpened,
                            tooltip: l.revealInFileManager,
                            onPressed: () =>
                                WindowControls.revealInFileManager(path),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
