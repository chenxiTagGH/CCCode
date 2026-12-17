import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:baocode/chat/chat_models.dart';
import 'package:baocode/platform/data_dir.dart';
import 'package:baocode/videos/video_renderer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  final exe = findFFmpeg();
  final probe = exe == null
      ? ''
      : p.join(p.dirname(exe), Platform.isWindows ? 'ffprobe.exe' : 'ffprobe');
  final available = exe != null && File(probe).existsSync();
  group('local MP4', () {
    late DataDirectory previous;
    late Directory dir;
    late List<ImageAttachment> pictures;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('cc-video-test');
      previous = DataDirectory.current;
      DataDirectory.current = DataDirectory(dir.path);
      pictures = [];
      for (final color in ['red', 'blue']) {
        final file = File(p.join(dir.path, '$color.png'));
        final result = await Process.run(exe!, [
          '-nostdin',
          '-loglevel',
          'error',
          '-f',
          'lavfi',
          '-i',
          'color=c=$color:s=96x128',
          '-frames:v',
          '1',
          file.path,
        ]);
        expect(result.exitCode, 0, reason: result.stderr.toString());
        pictures.add(
          ImageAttachment(
            bytes: await file.readAsBytes(),
            mediaType: 'image/png',
          ),
        );
      }
    });
    tearDown(() async {
      DataDirectory.current = previous;
      await dir.delete(recursive: true);
    });
    for (final (count, transition, aspect) in [
      (1, VideoTransition.fade, '1:1'),
      (5, VideoTransition.fade, '9:16'),
      (3, VideoTransition.wipe, '16:9'),
      (7, VideoTransition.cut, '16:9'),
    ]) {
      test('$count images, ${transition.name}, $aspect', () async {
        final settings = VideoSettings(
          aspect: aspect,
          seconds: count == 5 ? 15 : 5,
          resolution: count == 5 ? 1080 : 720,
          motion: CameraMotion.alternate,
          transition: transition,
        );
        final progress = <double>[];
        final path = await renderVideo(
          List.generate(count, (i) => pictures[i % 2]),
          '../山水 | a ; b',
          settings,
          cancelled: Completer<void>().future,
          progress: progress.add,
        );
        expect(p.dirname(path!), DataDirectory.current.videosDir);
        expect(progress, isNotEmpty);
        final info = await Process.run(probe, [
          '-v',
          'error',
          '-show_entries',
          'stream=codec_name,width,height,nb_frames,avg_frame_rate',
          '-of',
          'json',
          path,
        ]);
        final stream =
            (jsonDecode(info.stdout as String)['streams'] as List).single;
        expect(stream['codec_name'], 'h264');
        expect(stream['width'], settings.width);
        expect(stream['height'], settings.height);
        expect(stream['nb_frames'], '${settings.frames}');
        expect(stream['avg_frame_rate'], '30/1');
      });
    }
    for (final transition in [VideoTransition.light, VideoTransition.cut]) {
      test(
        'panel cut with animated titles and stereo audio, ${transition.name}',
        () async {
          final settings = VideoSettings(
            aspect: '9:16',
            seconds: 5,
            resolution: 360,
            motion: CameraMotion.smart,
            transition: transition,
            captions: CaptionStyle.cinema,
            music: MusicStyle.mountain,
            edits: const [PictureEdits(split: true), null],
          );
          final path = await renderVideo(
            pictures,
            'Film\nOne|A ; [text]\nTwo|B\nThree|C',
            settings,
            cancelled: Completer<void>().future,
            progress: (_) {},
          );
          final info = await Process.run(probe, [
            '-v',
            'error',
            '-show_entries',
            'stream=duration,codec_name,sample_rate,channels,nb_frames',
            '-of',
            'json',
            path!,
          ]);
          final streams = jsonDecode(info.stdout as String)['streams'] as List;
          expect(streams.length, 2);
          expect(streams.first['codec_name'], 'h264');
          expect(streams.first['nb_frames'], '150');
          expect(streams.last['codec_name'], 'aac');
          expect(streams.last['channels'], 2);
          expect(streams.last['sample_rate'], '48000');
          for (final stream in streams) {
            expect(double.parse(stream['duration'] as String), closeTo(5, .01));
          }
        },
      );
    }
    test('eight split pictures fit the shortest silent clip', () async {
      final path = await renderVideo(
        List.generate(8, (i) => pictures[i % 2]),
        'Short',
        VideoSettings(
          aspect: '1:1',
          seconds: 5,
          resolution: 240,
          motion: CameraMotion.smart,
          transition: VideoTransition.light,
          captions: CaptionStyle.simple,
          music: MusicStyle.none,
          edits: List.filled(8, const PictureEdits(split: true)),
        ),
        cancelled: Completer<void>().future,
        progress: (_) {},
      );
      final info = await Process.run(probe, [
        '-v',
        'error',
        '-show_entries',
        'stream=codec_type,nb_frames',
        '-of',
        'json',
        path!,
      ]);
      final streams = jsonDecode(info.stdout as String)['streams'] as List;
      expect(streams.single['codec_type'], 'video');
      expect(streams.single['nb_frames'], '150');
    });
    test('stop while encoding leaves no published video', () async {
      final stop = Completer<void>();
      final path = await renderVideo(
        pictures,
        'cancelled',
        const VideoSettings(
          aspect: '9:16',
          seconds: 15,
          resolution: 720,
          motion: CameraMotion.push,
          transition: VideoTransition.fade,
        ),
        cancelled: stop.future,
        progress: (_) {
          if (!stop.isCompleted) stop.complete();
        },
      );
      expect(path, isNull);
      expect(Directory(DataDirectory.current.videosDir).existsSync(), isFalse);
    });
  }, skip: available ? false : 'Needs local FFmpeg and ffprobe');
}
