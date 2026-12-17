import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../chat/chat_models.dart';

enum CameraMotion { smart, alternate, push, pull, pan, rise, still }

enum VideoTransition { light, fade, wipe, cut }

enum CaptionStyle { cinema, simple, none }

enum ShotPart { whole, left, right }

enum MusicStyle { mountain, piano, none }

/// The words and direction a user may override for one picture. These are
/// plain text throughout, never commands or fragments of an FFmpeg filter.
typedef ShotCopy = ({String label, String caption, CameraMotion motion});

class PictureEdits {
  const PictureEdits({this.split, this.copies = const {}});
  final bool? split;
  final Map<ShotPart, ShotCopy> copies;
}

class VideoSettings {
  const VideoSettings({
    required this.aspect,
    required this.seconds,
    required this.resolution,
    required this.motion,
    required this.transition,
    this.captions = CaptionStyle.none,
    this.music = MusicStyle.none,
    this.chinese = false,
    this.edits = const [],
    this.volume = .8,
  });

  final String aspect;
  final int seconds;
  final int resolution;
  final CameraMotion motion;
  final VideoTransition transition;
  final CaptionStyle captions;
  final MusicStyle music;
  final bool chinese;
  final List<PictureEdits?> edits;
  final double volume;

  static const fps = 30;
  int get frames => fps * seconds;
  int get width => aspect == '16:9' ? resolution * 16 ~/ 9 : resolution;
  int get height => aspect == '9:16' ? resolution * 16 ~/ 9 : resolution;
}

/// Compute the centre of contrast on a small image. Edges near the border
/// are downweighted so a bright sky or black frame can't drag the crop away.
class SceneStats {
  const SceneStats({
    this.x = .5,
    this.y = .5,
    this.detail = 0,
    this.light = .5,
    this.warmth = 0,
    this.aspect = 1,
    this.source = 0,
    this.part = ShotPart.whole,
  });
  final double x, y, detail, light, warmth, aspect;

  final int source;
  final ShotPart part;

  static SceneStats measure(
    Uint8List rgba,
    double aspect,
    int source,
    ShotPart part,
  ) {
    final width = part == ShotPart.whole ? 128 : 64;
    final offset = part == ShotPart.right ? 64 : 0;
    var light = 0.0, warmth = 0.0, total = 0.0, sx = 0.0, sy = 0.0;
    double luma(int p) =>
        (rgba[p] * .21 + rgba[p + 1] * .72 + rgba[p + 2] * .07) / 255;
    for (var row = 0; row < 64; row++) {
      for (var col = 0; col < width; col++) {
        final i = 4 * (row * 128 + col + offset);
        final l = luma(i);
        light += l;
        warmth += (rgba[i] - rgba[i + 2]) / 255;
        if (col == 0 || row == 0) continue;
        final x = col / width, y = row / 64;
        final edge = (l - luma(i - 4)).abs() + (l - luma(i - 512)).abs();
        final weight = edge * 16 * x * (1 - x) * y * (1 - y);
        total += weight;
        sx += x * weight;
        sy += y * weight;
      }
    }
    return SceneStats(
      source: source,
      part: part,
      x: (sx + 2) / (total + 4),
      y: (sy + 2) / (total + 4),
      detail: (total / (width * 5)).clamp(0, 1),
      light: light / (width * 64),
      warmth: warmth / (width * 64),
      aspect: aspect * width / 128,
    );
  }
}

/// Measure a whole picture and its two potential panels in one decode.
class PictureStats {
  const PictureStats(this.whole, this.left, this.right, this.split);
  final SceneStats whole, left, right;
  final bool split;

  static Future<PictureStats> read(Uint8List bytes, int source) async {
    final sample = await _decode(bytes, thumbnail: false);
    return measure(sample.bytes, sample.aspect, source);
  }

  /// Strip file metadata and bound both dimensions before any optional
  /// model request. The local analyser instead uses a fixed 128×64 grid.
  static Future<ImageAttachment> thumbnail(ImageAttachment image) async {
    final sample = await _decode(image.bytes, thumbnail: true);
    return ImageAttachment(bytes: sample.bytes, mediaType: 'image/png');
  }

  static Future<({Uint8List bytes, double aspect})> _decode(
    Uint8List bytes, {
    required bool thumbnail,
  }) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final scale = math.min(
          1,
          480 / math.max(descriptor.width, descriptor.height),
        );
        final codec = await descriptor.instantiateCodec(
          targetWidth: thumbnail
              ? math.max(1, (descriptor.width * scale).round())
              : 128,
          targetHeight: thumbnail
              ? math.max(1, (descriptor.height * scale).round())
              : 64,
        );
        try {
          final image = (await codec.getNextFrame()).image;
          try {
            final data = (await image.toByteData(
              format: thumbnail
                  ? ui.ImageByteFormat.png
                  : ui.ImageByteFormat.rawRgba,
            ))!;
            return (
              bytes: data.buffer.asUint8List(
                data.offsetInBytes,
                data.lengthInBytes,
              ),
              aspect: descriptor.width / descriptor.height,
            );
          } finally {
            image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  // A diptych has a sharp discontinuity down most of the centre column,
  // much stronger than neighbouring vertical edges. Avoid splitting portraits.
  static PictureStats measure(Uint8List rgba, double aspect, int source) {
    int difference(int row, int col) {
      final p = (row * 128 + col) * 4;
      return (rgba[p] - rgba[p - 4]).abs() +
          (rgba[p + 1] - rgba[p - 3]).abs() +
          (rgba[p + 2] - rgba[p - 2]).abs();
    }

    var strong = 0, seam = 0, nearby = 0;
    for (var row = 0; row < 64; row++) {
      final delta = difference(row, 64);
      if (delta > 60) strong++;
      seam += delta;
      for (var dx = 3; dx <= 14; dx++) {
        nearby += difference(row, 64 - dx) + difference(row, 64 + dx);
      }
    }
    SceneStats scene(ShotPart part) =>
        SceneStats.measure(rgba, aspect, source, part);
    return PictureStats(
      scene(ShotPart.whole),
      scene(ShotPart.left),
      scene(ShotPart.right),
      aspect >= .88 &&
          strong >= 40 &&
          seam > 64 * 92 &&
          seam * 24 > nearby * 2.1,
    );
  }
}

class VideoShot {
  const VideoShot({
    required this.start,
    required this.frames,
    required this.scene,
    required this.copy,
    required this.motion,
    required this.title,
  });
  final int start, frames;
  final SceneStats scene;
  final ShotCopy copy;
  final CameraMotion motion;
  final String title;
  int get end => start + frames;
}

class VideoBoard {
  const VideoBoard(this.shots, this.overlap);
  final List<VideoShot> shots;
  final int overlap;

  static Future<VideoBoard?> prepare(
    List<ImageAttachment> images,
    String name,
    VideoSettings settings, {
    required bool Function() stopped,
  }) async {
    final stats = <PictureStats>[];
    for (final (i, image) in images.indexed) {
      if (stopped()) return null;
      stats.add(await PictureStats.read(image.bytes, i));
    }
    if (stopped()) return null;
    return plan(stats, name, settings);
  }

  static VideoBoard plan(
    List<PictureStats> stats,
    String name,
    VideoSettings settings,
  ) {
    return arrange(
      [
        for (final (i, picture) in stats.indexed)
          if (settings.edits.elementAtOrNull(i)?.split ?? picture.split) ...[
            picture.left,
            picture.right,
          ] else
            picture.whole,
      ],
      name,
      settings,
    );
  }

  /// Preserve the user's ordering. Spend more time on detailed shots, long
  /// captions and the closing title. Compute all boundaries in whole frames.
  static VideoBoard arrange(
    List<SceneStats> scenes,
    String name,
    VideoSettings settings,
  ) {
    final lines = name
        .trim()
        .split(RegExp(r'[\r\n]+'))
        .map((v) => v.trim())
        .toList();
    final title = lines.first;
    final count = scenes.length;
    final overlap = settings.transition == VideoTransition.cut || count == 1
        ? 0
        : math.min(15, settings.frames ~/ (count * 2));
    final total = settings.frames + overlap * (count - 1);
    final copies = <ShotCopy>[];
    final weights = <double>[];
    final used = <String>{};
    for (final (i, scene) in scenes.indexed) {
      final closing = i == count - 1;
      final edit = settings.edits
          .elementAtOrNull(scene.source)
          ?.copies[scene.part];
      final words = lines.elementAtOrNull(i + 1);
      final separator = words?.indexOf(RegExp(r'[|｜]')) ?? -1;
      final caption =
          words?.substring(separator + 1).trim() ??
          (closing && title.isNotEmpty
              ? ''
              : _caption(scene, i, settings.chinese, used));
      // Suggestions for other pictures stay stable as one field is edited.
      used.add(caption);
      final copy =
          edit ??
          (
            label: separator < 0 ? '' : words!.substring(0, separator).trim(),
            caption: caption,
            motion: CameraMotion.smart,
          );
      copies.add(copy);
      final reading = settings.captions == CaptionStyle.none
          ? 0
          : math.min(.35, copy.caption.runes.length / 60);
      weights.add(
        settings.motion == CameraMotion.smart
            ? 1 +
                  scene.detail * .32 +
                  reading +
                  (closing
                      ? .38
                      : i == 0
                      ? .16
                      : 0)
            : 1,
      );
    }
    final sum = weights.reduce((a, b) => a + b);
    var cursor = 0.0, start = 0;
    final shots = <VideoShot>[];
    for (final (i, scene) in scenes.indexed) {
      cursor += weights[i];
      final closing = i == count - 1;
      final end = closing
          ? settings.frames
          : (total * cursor / sum).round() - i * overlap;
      final mode = settings.motion == CameraMotion.smart
          ? copies[i].motion
          : settings.motion;
      final camera = switch (mode) {
        CameraMotion.alternate =>
          i.isEven ? CameraMotion.push : CameraMotion.pull,
        CameraMotion.smart when closing => CameraMotion.pull,
        CameraMotion.smart when i == 0 => CameraMotion.push,
        CameraMotion.smart
            when scene.aspect > settings.width / settings.height * 1.25 &&
                shots.last.motion != CameraMotion.pan =>
          CameraMotion.pan,
        CameraMotion.smart
            when (scene.y < .48 || i.isEven) &&
                shots.last.motion != CameraMotion.rise =>
          CameraMotion.rise,
        CameraMotion.smart =>
          shots.last.motion == CameraMotion.push
              ? CameraMotion.pull
              : CameraMotion.push,
        _ => mode,
      };
      shots.add(
        VideoShot(
          start: start,
          frames: end - start,
          scene: scene,
          copy: copies[i],
          motion: camera,
          title: closing ? title : '',
        ),
      );
      start = end - overlap;
    }
    return VideoBoard(shots, overlap);
  }

  /// Offline suggestions only describe light and colour, never invent places.
  static String _caption(SceneStats scene, int i, bool zh, Set<String> used) {
    final lines = [
      if (scene.light < .29) zh ? '微光初现' : 'First light',
      if (scene.warmth > .10) zh ? '暖光漫过' : 'In warm light',
      if (scene.warmth < -.10) zh ? '一抹清蓝' : 'A touch of blue',
      if (scene.light > .65) zh ? '光落满眼' : 'Awash in light',
      if (i == 0) zh ? '序幕轻启' : 'Overture',
      if (scene.detail > .5) zh ? '细看，层层有致' : 'Layers of detail',
      if (zh) ...[
        '光影交叠',
        '目光停驻',
        '移步之间',
        '静看光阴',
        '渐入画中',
        '此刻，静好',
        '余韵悠长',
        '入画',
      ] else ...[
        'Light and shade',
        'A closer look',
        'In passing',
        'Stillness',
        'Into the frame',
        'Here and now',
        'An echo',
        'Afterglow',
      ],
    ];
    return lines.firstWhere((line) => !used.contains(line), orElse: () => '');
  }
}
