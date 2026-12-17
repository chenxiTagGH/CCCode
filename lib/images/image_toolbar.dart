import 'package:flutter/material.dart';

import '../chat/composer/composer_picker.dart';
import '../ide/ide_hover.dart';
import '../kernel/kernel_types.dart';
import '../l10n/l10n.dart';
import '../models/image_api.dart';
import '../models/model_providers.dart';
import '../settings/settings_dialog.dart' show SettingsOpener, SettingsSection;
import '../theme/codicons.dart';
import 'image_creation.dart';
import 'image_steps.dart' show imageModelOptions;

/// Keep the mode and send controls reachable even in a narrow IDE pane.
class ImageToolbar extends StatelessWidget {
  const ImageToolbar({
    super.key,
    required this.creation,
    required this.mode,
    required this.modelKey,
    required this.focusNode,
    required this.tapRegionGroupId,
    required this.onAttach,
    required this.sendButton,
  });

  final ImageCreation creation;
  final Widget mode;
  final GlobalKey<ComposerPickerState> modelKey;
  final FocusNode focusNode;
  final Object? tapRegionGroupId;
  final VoidCallback? onAttach;
  final Widget Function() sendButton;

  Widget _choice(
    String title,
    IconData icon,
    Map<String, String> labels,
    String selected,
    ValueChanged<String> change, {
    String? Function(String)? detail,
  }) {
    final options = [
      for (final entry in labels.entries)
        KernelOption(
          entry.key,
          entry.value,
          icon,
          detail?.call(entry.key) ?? '',
        ),
    ];
    return ComposerPicker(
      options: options,
      selected: options.firstWhere((o) => o.id == selected),
      title: title,
      tooltip: title,
      describes: detail != null,
      descriptionAside: true,
      menuWidth: detail == null ? 168 : 210,
      tapRegionGroupId: tapRegionGroupId,
      focusNode: focusNode,
      onSelected: (option) => creation.update(() => change(option.id)),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([creation, ModelProviders.current]),
    builder: (context, _) {
      final l = context.l10n;
      final options = imageModelOptions(ModelProviders.current.imageModels);
      final m = creation.selected;
      final open = SettingsOpener.maybeOf(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
        child: Row(
          children: [
            // Keep the floating menu attached to its own accessibility node
            // when a running request or error changes the results list.
            Semantics(container: true, child: mode),
            const SizedBox(width: 4),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (options.isEmpty)
                      TextButton.icon(
                        onPressed: open == null
                            ? null
                            : () => open(SettingsSection.models),
                        icon: const Icon(Codicons.settingsGear, size: 14),
                        label: Text(
                          l.modelsImageNone +
                              (open == null ? '' : ' · ${l.modelsManage}'),
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: ComposerPicker(
                          key: modelKey,
                          options: options,
                          selected: m == null
                              ? KernelOption(
                                  '',
                                  l.imagePickTitle,
                                  Codicons.fileMedia,
                                  '',
                                )
                              : options.firstWhere((o) => o.id == m.ref),
                          describes: false,
                          tooltip: l.imagePickTitle,
                          searchPlaceholder: l.modelsSearch,
                          tapRegionGroupId: tapRegionGroupId,
                          focusNode: focusNode,
                          onSelected: (option) => creation.update(
                            () => creation.modelRef = option.id,
                          ),
                          footer: open == null
                              ? null
                              : (
                                  label: l.modelsManage,
                                  icon: Icons.tune_rounded,
                                  onTap: () => open(SettingsSection.models),
                                ),
                        ),
                      ),
                    if (m != null) ...[
                      _choice(
                        l.imageAspect,
                        Codicons.screenFull,
                        {for (final a in m.aspects) a: a},
                        creation.aspectFor(m),
                        (a) => creation.aspect = a,
                        detail: m.chat
                            ? null
                            : (a) => imageSizeFor(
                                m.model.id,
                                ImageRequest(prompt: '', aspectRatio: a),
                              ),
                      ),
                      if (m.gpt)
                        _choice(
                          l.imageQuality,
                          Codicons.symbolColor,
                          {
                            'auto': l.imageQualityAuto,
                            'low': l.imageQualityLow,
                            'medium': l.imageQualityMedium,
                            'high': l.imageQualityHigh,
                          },
                          creation.quality,
                          (q) => creation.quality = q,
                        ),
                      if (m.multiple)
                        _choice(
                          l.imageCount,
                          Codicons.multipleWindows,
                          {for (var i = 1; i <= 4; i++) '$i': '×$i'},
                          '${creation.count}',
                          (n) => creation.count = int.parse(n),
                        ),
                      if (m.gpt)
                        _choice(
                          l.imageFormat,
                          Codicons.settingsGear,
                          {
                            'png': 'PNG',
                            'jpeg': 'JPEG',
                            'webp': 'WebP',
                            'transparent': l.imageTransparent,
                          },
                          creation.format,
                          (f) => creation.format = f,
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (onAttach != null && (m == null || m.maxReferences > 0))
              IdeActionButton(
                icon: Codicons.add,
                tooltip: l.imageAttach,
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
