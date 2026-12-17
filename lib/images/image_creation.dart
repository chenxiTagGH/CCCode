import 'dart:async';

import '../chat/chat_models.dart';
import '../l10n/l10n.dart';
import '../models/image_api.dart';
import '../models/model_provider.dart';
import '../models/model_providers.dart';
import '../models/model_runtime.dart';
import 'image_tools.dart';
import 'media_creation.dart';

/// The controls exposed by the selected image transport. In particular, a
/// chat image endpoint takes an aspect ratio, but no Images API options.
extension ImageCapabilities on ImageModel {
  String get ref => modelRef(provider.id, model.id);
  bool get chat =>
      model.kind == ModelKind.imageChat &&
      provider.protocol != ProviderProtocol.codex;
  bool get gpt => !chat && imageEditField(model.id) == 'image[]';
  bool get dalle => model.id.toLowerCase().split('/').last.startsWith('dall-e');
  bool get multiple => !chat && !dalle;
  int get maxReferences => dalle
      ? 0
      : gpt ||
            chat ||
            referencesInBody(Uri.tryParse(provider.baseUrl)?.host ?? '')
      ? 8
      : 1;

  List<String> get aspects {
    if (chat) return const ['1:1', '3:2', '2:3', '4:3', '3:4', '16:9', '9:16'];
    if (dalle) {
      return model.id.toLowerCase().split('/').last.startsWith('dall-e-3')
          ? const ['1:1', '7:4', '4:7']
          : const ['1:1'];
    }
    if (usesFixedGptImageSizes(model.id)) return const ['1:1', '3:2', '2:3'];
    return const ['1:1', '3:2', '2:3', '4:3', '3:4', '16:9', '9:16'];
  }
}

typedef ImageRun = Future<List<GeneratedImage>> Function(
  ModelProvider provider,
  ProviderModel model,
  ImageRequest request, {
  String? session,
  Future<void>? cancelled,
});

/// Store paths only. The original files outlive the view, while reference
/// bytes and model credentials are never kept in the results list.
typedef ImageBatch = ({
  String prompt,
  String model,
  String modelRef,
  String aspect,
  String quality,
  String format,
  int count,
  List<String> paths,
});

/// Local to one conversation. It never sends a turn or changes kernel choices.
class ImageCreation extends MediaCreation {
  ImageCreation({this._generate = generateImages});

  final ImageRun _generate;
  final ImageHost _host = ImageHost('.');
  final List<ImageBatch> batches = [];
  String? modelRef;
  String aspect = '1:1';
  String quality = 'auto';
  String format = 'png';
  int count = 1;
  Completer<void>? _cancel;
  @override
  bool get busy => _cancel != null;
  bool _disposed = false;

  ImageModel? get selected {
    final models = ModelProviders.current.imageModels;
    if (modelRef == null) return models.firstOrNull;
    return models.where((m) => m.ref == modelRef).firstOrNull;
  }

  String aspectFor(ImageModel m) =>
      m.aspects.contains(aspect) ? aspect : m.aspects.first;

  @override
  int get referenceLimit => selected?.maxReferences ?? 8;

  void reuse(ImageBatch batch) => update(() {
    modelRef = batch.modelRef;
    aspect = batch.aspect;
    quality = batch.quality;
    format = batch.format;
    count = batch.count;
  });

  @override
  void cancel() {
    _cancel?.complete();
    _cancel = null;
    notifyListeners();
  }

  Future<void> submit({
    required String prompt,
    required List<ImageAttachment> references,
    required String? session,
    required AppLocalizations l10n,
  }) async {
    if (busy || _disposed || prompt.trim().isEmpty) return;
    final m = selected;
    if (m == null) {
      updateError(l10n.imagePickTitle);
      return;
    }
    if (!acceptsReferences(references.length, l10n)) return;
    if (references.any(
      (ref) =>
          ref.bytes.length > ImageHost.maxReferenceBytes ||
          imageMediaType(ref.bytes) == null,
    )) {
      updateError(l10n.imageFilesOnly);
      return;
    }
    final request = ImageRequest(
      prompt: prompt.trim(),
      aspectRatio: aspectFor(m),
      quality: m.gpt ? quality : null,
      outputFormat: m.gpt ? (format == 'transparent' ? 'png' : format) : null,
      background: m.gpt && format == 'transparent' ? 'transparent' : null,
      count: m.multiple ? count : 1,
      references: [
        for (final ref in references)
          ImageInput(ref.bytes, mediaType: ref.mediaType, name: ref.name),
      ],
    );
    final token = _cancel = Completer<void>();
    error = null;
    notifyListeners();
    final paths = <String>[];
    try {
      final images = await _generate(
        m.provider,
        m.model,
        request,
        session: session,
        cancelled: token.future,
      );
      if (images.isEmpty) throw ImageToolError(l10n.toolImageFailed);
      for (final (index, image) in images.indexed) {
        if (token.isCompleted) return;
        final bytes = image.bytes;
        if (bytes == null || imageMediaType(bytes) == null) {
          throw ImageToolError(l10n.toolImageFailed);
        }
        final saved = await _host.save(
          bytes,
          prompt: request.prompt,
          index: images.length > 1 ? index + 1 : null,
        );
        paths.add(saved.path);
      }
    } on Object catch (failure) {
      if (!token.isCompleted) error = failure.toString();
    } finally {
      if (!_disposed && _cancel == token) {
        _cancel = null;
        if (paths.isNotEmpty) {
          batches.insert(0, (
            prompt: request.prompt,
            model: m.model.displayName,
            modelRef: m.ref,
            aspect: request.aspectRatio!,
            count: request.count,
            quality: request.quality ?? 'auto',
            format: request.background == 'transparent'
                ? 'transparent'
                : request.outputFormat ?? 'png',
            paths: paths,
          ));
        }
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel?.complete();
    _cancel = null;
    super.dispose();
  }
}
