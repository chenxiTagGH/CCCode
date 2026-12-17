import 'dart:typed_data';

import 'package:baocode/chat/chat_models.dart';
import 'package:baocode/l10n/l10n.dart';
import 'package:baocode/videos/storyboard_writer.dart';
import 'package:baocode/videos/video_creation.dart';
import 'package:baocode/videos/video_renderer.dart';
import 'package:baocode/videos/video_score.dart';
import 'package:flutter_test/flutter_test.dart';

VideoSettings _settings({
  List<PictureEdits?> edits = const [],
  MusicStyle style = MusicStyle.mountain,
  int seconds = 15,
  double volume = .8,
}) => VideoSettings(
  aspect: '9:16',
  seconds: seconds,
  resolution: 1080,
  motion: CameraMotion.smart,
  transition: VideoTransition.light,
  music: style,
  captions: CaptionStyle.cinema,
  edits: edits,
  chinese: true,
  volume: volume,
);

PictureStats _picture(int index, {bool pair = false, double aspect = 1}) {
  final pixels = Uint8List(128 * 64 * 4);
  for (var row = 0; row < 64; row++) {
    for (var col = 0; col < 128; col++) {
      final offset = (row * 128 + col) * 4;
      pixels[offset] = pair ? (col < 64 ? 255 : 0) : col * 2;
      pixels[offset + 2] = pair ? (col < 64 ? 0 : 255) : 80;
      pixels[offset + 3] = 255;
    }
  }
  return PictureStats.measure(pixels, aspect, index);
}

void main() {
  test('two paired pictures and one portrait become five ordered shots', () {
    final stats = [
      _picture(0, pair: true),
      _picture(1, pair: true),
      _picture(2, pair: true, aspect: .66),
    ];
    final settings = _settings();
    final board = VideoBoard.plan(
      stats,
      '云上南岳\n衡阳|晨钟响\n一缕香火\n一路松风\n一步入云\n来衡阳，登南岳',
      settings,
    );
    expect(board.shots.map((e) => e.scene.source), [0, 0, 1, 1, 2]);
    expect(board.shots.map((e) => e.scene.part), [
      ShotPart.left,
      ShotPart.right,
      ShotPart.left,
      ShotPart.right,
      ShotPart.whole,
    ]);
    expect(board.shots.first.scene.warmth, greaterThan(0));
    expect(board.shots[1].scene.warmth, lessThan(0));
    expect(board.shots.first.copy.label, '衡阳');
    expect(board.shots.first.copy.caption, '晨钟响');
    expect(board.shots.last.title, '云上南岳');
    expect(board.shots.last.copy.caption, '来衡阳，登南岳');
    expect(board.shots.first.motion, CameraMotion.push);
    expect(board.shots.last.motion, CameraMotion.pull);
    expect(board.shots.last.frames, greaterThan(board.shots[2].frames));
    expect(board.shots.first.start, 0);
    expect(board.shots.last.end, 450);
    for (var i = 1; i < 5; i++) {
      expect(board.shots[i - 1].end - board.shots[i].start, board.overlap);
    }
    expect(videoFilters(board, settings, {0: 3}), isNot(contains('衡阳')));
  });

  test(
    'manual split and camera choices follow the picture after reordering',
    () {
      final creation = VideoCreation();
      addTearDown(creation.dispose);
      final images = List.generate(
        2,
        (_) => ImageAttachment(bytes: Uint8List(0), mediaType: 'image/png'),
      );
      creation.saveBoard(
        images,
        _settings(
          edits: const [
            PictureEdits(
              split: true,
              copies: {
                ShotPart.right: (
                  label: 'A',
                  caption: 'edited',
                  motion: CameraMotion.still,
                ),
              },
            ),
            PictureEdits(split: false),
          ],
        ),
        .45,
      );
      final settings = creation.settingsFor(
        images.reversed.toList(),
        englishLocalizations,
      );
      final board = VideoBoard.plan(
        [_picture(0, pair: true), _picture(1)],
        'Title',
        settings,
      );
      expect(board.shots.map((s) => s.scene.part), [
        ShotPart.whole,
        ShotPart.left,
        ShotPart.right,
      ]);
      expect(board.shots.last.copy.caption, 'edited');
      expect(board.shots.last.motion, CameraMotion.still);
      expect(settings.volume, .45);
      expect(settings.music, MusicStyle.mountain);
      expect(settings.captions, CaptionStyle.cinema);
    },
  );

  test(
    'a continuous scene stays whole and short cuts keep a valid timeline',
    () {
      expect(_picture(0).split, isFalse);
      for (final count in [1, 2, 5, 8, 16]) {
        final board = VideoBoard.arrange(
          List.generate(
            count,
            (i) => SceneStats(source: i, detail: i % 2 == 0 ? 1 : 0),
          ),
          '',
          _settings(seconds: 5),
        );
        expect(board.shots.last.end, 150);
        for (final shot in board.shots) {
          expect(shot.frames, greaterThan(board.overlap));
          expect(shot.start, greaterThanOrEqualTo(0));
          expect(shot.motion, isNot(CameraMotion.smart));
        }
      }
    },
  );

  test('auxiliary response requires a complete ordered set of valid shots', () {
    const row = '{"index":1,"label":"衡山","caption":"晨钟响","motion":"rise"}';
    expect(parseStoryboard('[$row]', 1).single.motion, CameraMotion.rise);
    expect(() => parseStoryboard('[$row]', 2), throwsFormatException);
    expect(() => parseStoryboard('[$row,$row]', 2), throwsFormatException);
    expect(
      () => parseStoryboard('[${row.replaceAll("rise", "unknown")}]', 1),
      throwsFormatException,
    );
    expect(() => parseStoryboard('[{}]', 1), throwsFormatException);
  });

  test('score is stereo, normalized, fades to zero and respects volume', () {
    final settings = _settings(seconds: 5);
    final board = VideoBoard.plan([_picture(0), _picture(1)], '', settings);
    final pcm = composeScore(settings, board);
    expect(pcm.length, 2 * 5 * 48000);
    expect(pcm.first, 0);
    expect(pcm.last, 0);
    expect(pcm.any((v) => v.abs() > .5), isTrue);
    expect(pcm.every((v) => v.abs() <= .73), isTrue);
    expect(pcm[1000], isNot(pcm[1001]));
    final piano = composeScore(
      _settings(seconds: 5, style: MusicStyle.piano, volume: .3),
      board,
    );
    expect(piano[1000], isNot(pcm[1000]));
    expect(piano.every((v) => v.abs() <= .28), isTrue);
  });
}
