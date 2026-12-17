import 'dart:async';

import '../chat/chat_models.dart';
import '../images/image_tools.dart';
import '../images/media_creation.dart';
import '../l10n/l10n.dart';
import '../models/image_api.dart';
import 'video_renderer.dart';

typedef VideoResult = ({String path, VideoSettings settings, int images});

class VideoCreation extends MediaCreation {
  VideoCreation({this._render = renderVideo});
  final VideoRun _render;
  String aspect = '9:16';
  int seconds = 15;
  int resolution = 1080;
  CameraMotion motion = CameraMotion.smart;
  VideoTransition transition = VideoTransition.light;
  CaptionStyle captions = CaptionStyle.cinema;
  MusicStyle music = MusicStyle.mountain;
  double volume = .8;

  // Picture identity survives reordering and undo. Do not keep deleted
  // pictures alive just to remember their captions.
  final _edits = Expando<PictureEdits>();

  List<PictureEdits?> pictureEdits(List<ImageAttachment> images) => [
    for (final image in images) _edits[image],
  ];

  VideoSettings settingsFor(
    List<ImageAttachment> images,
    AppLocalizations l, {
    List<PictureEdits?>? draft,
    bool editedMotion = false,
    bool editedText = false,
  }) => VideoSettings(
    aspect: aspect,
    seconds: seconds,
    resolution: resolution,
    motion: editedMotion ? CameraMotion.smart : motion,
    transition: transition,
    captions: editedText && captions == CaptionStyle.none
        ? CaptionStyle.cinema
        : captions,
    music: music,
    volume: volume,
    chinese: l.localeName.startsWith('zh'),
    edits: draft ?? pictureEdits(images),
  );

  void saveBoard(
    List<ImageAttachment> images,
    VideoSettings draft,
    double gain,
  ) {
    if (_disposed) return;
    update(() {
      for (final (i, image) in images.indexed) {
        _edits[image] = draft.edits[i];
      }
      volume = gain;
      motion = draft.motion;
      captions = draft.captions;
    });
  }

  double progress = 0;
  final List<VideoResult> results = [];
  Completer<void>? _active;
  bool _disposed = false;

  @override
  int get referenceLimit => 8;
  @override
  String limitMessage(AppLocalizations l10n, int limit) => l10n.videoLimit;
  @override
  bool get busy => _active != null;

  @override
  void cancel() {
    _active?.complete();
    _active = null;
    notifyListeners();
  }

  Future<void> submit(
    List<ImageAttachment> images,
    String name,
    AppLocalizations l10n,
  ) async {
    if (_disposed || busy) return;
    if (images.isEmpty) {
      updateError(l10n.videoNeedsImage);
      return;
    }
    if (!acceptsReferences(images.length, l10n)) return;
    if (images.any(
      (image) =>
          image.bytes.length > ImageHost.maxReferenceBytes ||
          imageMediaType(image.bytes) == null,
    )) {
      updateError(l10n.imageFilesOnly);
      return;
    }
    final settings = settingsFor(images, l10n);
    final token = _active = Completer<void>();
    progress = 0;
    updateError(null);
    try {
      final path = await _render(
        images,
        name,
        settings,
        cancelled: token.future,
        progress: (value) {
          if (_active != token) return;
          progress = value;
          notifyListeners();
        },
      );
      if (_active == token && path != null) {
        results.insert(0, (
          path: path,
          settings: settings,
          images: images.length,
        ));
      }
    } on FFmpegMissing {
      if (_active == token) error = l10n.videoFFmpegMissing;
    } catch (e) {
      if (_active == token) error = '${l10n.videoFailed}\n$e';
    } finally {
      if (_active == token) {
        _active = null;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _active?.complete();
    _active = null;
    super.dispose();
  }
}
