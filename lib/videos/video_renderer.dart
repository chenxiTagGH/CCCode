import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../chat/chat_models.dart';
import '../models/image_api.dart';
import '../platform/data_dir.dart';

import 'video_score.dart';
import 'video_storyboard.dart';
import 'video_titles.dart';

export 'video_storyboard.dart';

/// Per-shot filters always use frame ticks. Text and image inputs are separate
/// streams so user text cannot be interpreted as a path or filter graph.
String videoFilters(
  VideoBoard board,
  VideoSettings settings,
  Map<int, int> titleInputs,
) {
  const fps = VideoSettings.fps;
  final width = settings.width, height = settings.height;
  final overlap = board.overlap;
  final filters = <String>[];
  var previous = 'v0';
  for (final (i, shot) in board.shots.indexed) {
    final length = shot.frames;
    final phase = '(0.5-0.5*cos(PI*on/${length - 1}))';
    final zoom = switch (shot.motion) {
      CameraMotion.still => '1',
      CameraMotion.pull => '1.14-0.14*$phase',
      CameraMotion.rise || CameraMotion.pan => '1.15+0.025*$phase',
      _ => '1+0.14*$phase',
    };
    final smart = settings.motion == CameraMotion.smart;
    final x = smart ? shot.scene.x.clamp(.2, .8) : .5;
    final y = smart ? shot.scene.y.clamp(.2, .8) : .5;
    final anchorX = shot.motion == CameraMotion.pan
        ? (x < .5 ? '(0.9-0.8*$phase)' : '(0.1+0.8*$phase)')
        : '$x';
    final anchorY = shot.motion == CameraMotion.rise
        ? '(0.95-0.9*$phase)'
        : '$y';
    final titleInput = titleInputs[i];
    // Limit the warm light leak to the outgoing portion of a dissolve.
    final light =
        settings.transition == VideoTransition.light &&
            i < board.shots.length - 1
        ? ',fade=t=out:s=${length - overlap}:n=${2 * overlap}:color=0xffd98b'
        : '';
    final panel = switch (shot.scene.part) {
      ShotPart.whole => '',
      ShotPart.left => 'crop=max(1\\,floor(iw/2)-2):ih:0:0,',
      ShotPart.right => 'crop=max(1\\,floor(iw/2)-2):ih:iw-ow:0,',
    };
    filters.add(
      '[${shot.scene.source}:v]trim=end_frame=1,format=yuv444p,$panel'
      "crop='max(1,min(iw,ih*$width/$height))':'max(1,min(ih,iw*$height/$width))':"
      "'(iw-ow)*$x':'(ih-oh)*$y',"
      'scale=${width * 2}:${height * 2},'
      "zoompan=z='$zoom':x='(iw-iw/zoom)*$anchorX':y='(ih-ih/zoom)*$anchorY':"
      'd=$length:s=${width}x$height:fps=$fps,setsar=1,settb=1/$fps,setpts=N$light'
      '[${titleInput == null ? 'v' : 'base'}$i]',
    );
    if (titleInput != null) {
      final holdIn = i == 0 ? 0 : overlap ~/ 2;
      final holdOut = i == board.shots.length - 1 ? 0 : overlap ~/ 2;
      final fade = math.max(2, math.min(14, (length - holdIn - holdOut) ~/ 4));
      final offset = (height * .026).round();
      filters.add(
        '[$titleInput:v]format=rgba,loop=loop=${length - 1}:size=1:start=0,'
        'settb=1/$fps,setpts=N,fade=t=in:s=$holdIn:n=$fade:alpha=1,'
        'fade=t=out:s=${length - 1 - holdOut - fade}:n=$fade:alpha=1[title$i]',
      );
      filters.add(
        "[base$i][title$i]overlay=x=0:y='H-h+$offset*pow(1-clip((n-$holdIn)/$fade,0,1),2)':"
        'format=yuv444:shortest=1,settb=1/$fps,setpts=N[v$i]',
      );
    }
    if (i > 0) {
      final effect = settings.transition == VideoTransition.wipe
          ? 'wipeleft'
          : 'fade';
      final blend = overlap == 0
          ? 'concat=n=2:v=1:a=0'
          : 'xfade=transition=$effect:duration=${overlap / fps}:offset=${shot.start / fps}';
      filters.add('[$previous][v$i]$blend[m$i]');
      previous = 'm$i';
    }
  }
  filters.add('[$previous]fps=$fps,format=yuv420p[out]');
  return filters.join(';');
}

Future<Float32List> _music(VideoSettings settings, VideoBoard board) =>
    Isolate.run(() => composeScore(settings, board));

typedef VideoRun = Future<String?> Function(
  List<ImageAttachment> images,
  String name,
  VideoSettings settings, {
  required Future<void> cancelled,
  required void Function(double) progress,
});

class FFmpegMissing implements Exception {}

/// Launch only FFmpeg itself, with generated input names, never a shell.
/// Finder-launched apps on macOS often don't inherit the Homebrew PATH.
String? findFFmpeg() {
  final exe = Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
  for (final dir in [
    ...(Platform.environment['PATH'] ?? '').split(
      Platform.isWindows ? ';' : ':',
    ),
    if (Platform.isMacOS) ...['/opt/homebrew/bin', '/usr/local/bin'],
    if (!Platform.isWindows) '/usr/bin',
  ]) {
    if (!p.isAbsolute(dir)) continue;
    final path = p.join(dir, exe);
    if (File(path).existsSync()) return path;
  }
  return null;
}

Future<String?> renderVideo(
  List<ImageAttachment> images,
  String name,
  VideoSettings settings, {
  required Future<void> cancelled,
  required void Function(double) progress,
}) async {
  final exe = findFFmpeg();
  if (exe == null) throw FFmpegMissing();
  var stopped = false;
  Process? running;
  unawaited(
    cancelled.then((_) {
      stopped = true;
      running?.kill();
    }),
  );
  final temp = await Directory.systemTemp.createTemp('cc-video-');
  try {
    final inputs = <String>[];
    for (final (i, image) in images.indexed) {
      if (stopped) return null;
      final type = imageMediaType(image.bytes);
      if (type == null) throw const FormatException('Unsupported image');
      final file = File(p.join(temp.path, 'frame$i${imageExtension(type)}'));
      await file.writeAsBytes(image.bytes);
      inputs.addAll(['-f', 'image2', '-pattern_type', 'none', '-i', file.path]);
    }
    if (stopped) return null;
    final board = await VideoBoard.prepare(
      images,
      name,
      settings,
      stopped: () => stopped,
    );
    if (stopped || board == null) return null;
    final titleInputs = <int, int>{};
    var stream = images.length;
    for (final (i, shot) in board.shots.indexed) {
      if (stopped) return null;
      final pixels = await paintTitles(settings, shot);
      if (pixels == null) continue;
      final file = File(p.join(temp.path, 'title$i.png'));
      await file.writeAsBytes(pixels);
      titleInputs[i] = stream++;
      inputs.addAll(['-framerate', '${VideoSettings.fps}', '-i', file.path]);
    }
    if (stopped) return null;
    final sound = settings.music != MusicStyle.none;
    if (sound) {
      final music = await _music(settings, board);
      if (stopped) return null;
      final file = File(p.join(temp.path, 'score.f32'));
      await file.writeAsBytes(music.buffer.asUint8List());
      inputs.addAll([
        '-f',
        'f32le',
        '-ar',
        '$scoreRate',
        '-ac',
        '2',
        '-i',
        file.path,
      ]);
    }
    if (stopped) return null;
    final encoded = File(p.join(temp.path, 'output.mp4'));
    final process = await Process.start(exe, [
      '-nostdin',
      '-hide_banner',
      '-loglevel',
      'error',
      '-filter_complex_threads',
      '2',
      ...inputs,
      '-filter_complex',
      videoFilters(board, settings, titleInputs),
      '-map',
      '[out]',
      if (sound) ...[
        '-map',
        '$stream:a',
        '-c:a',
        'aac',
        '-b:a',
        '192k',
      ] else
        '-an',
      '-t',
      '${settings.seconds}',
      '-c:v',
      'libx264',
      '-threads',
      '3',
      '-preset',
      'veryfast',
      '-crf',
      '18',
      '-movflags',
      '+faststart',
      '-progress',
      'pipe:1',
      encoded.path,
    ]);
    running = process;
    if (stopped) process.kill();
    final errors = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    await process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .forEach((line) {
          if (!stopped && line.startsWith('frame=')) {
            final frame = int.tryParse(line.substring(6).trim()) ?? 0;
            progress((frame / settings.frames).clamp(0, .99));
          }
        });
    final code = await process.exitCode;
    running = null;
    final detail = await errors;
    if (stopped) return null;
    if (code != 0 || !await encoded.exists() || await encoded.length() == 0) {
      throw ProcessException(exe, const [], detail.trim(), code);
    }
    final folder = await Directory(DataDirectory.current.videosDir)
        .create(recursive: true);
    final safe = name
        .split(RegExp(r'[\r\n]'))
        .first
        .replaceAll(RegExp(r'[^\p{L}\p{N}_-]+', unicode: true), '-')
        .replaceAll(RegExp('^-+|-+\$'), '');
    final stem = safe.isEmpty
        ? 'video'
        : String.fromCharCodes(safe.runes.take(40));
    final file = File(
      p.join(folder.path, '$stem-${DateTime.now().microsecondsSinceEpoch}.mp4'),
    );
    if (stopped) return null;
    await file.create(exclusive: true);
    try {
      await encoded.openRead().pipe(file.openWrite());
      if (!stopped) return file.path;
    } catch (_) {
      await file.delete();
      rethrow;
    }
    await file.delete();
    return null;
  } finally {
    running?.kill();
    await temp.delete(recursive: true);
  }
}
