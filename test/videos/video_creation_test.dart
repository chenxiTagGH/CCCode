import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:baocode/chat/chat_models.dart';
import 'package:baocode/chat/chat_screen.dart';
import 'package:baocode/chat/chat_session.dart';
import 'package:baocode/chat/composer/composer.dart';
import 'package:baocode/chat/composer/composer_files.dart';
import 'package:baocode/chat/composer/composer_picker.dart';
import 'package:baocode/l10n/l10n.dart';
import 'package:baocode/theme/app_theme.dart';
import 'package:baocode/videos/video_creation.dart';
import 'package:baocode/videos/video_renderer.dart';
import 'package:baocode/videos/video_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../composer_test.dart'
    show composerController, pressKey, settleAnimations, typeText;

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<void> _pick(WidgetTester tester, String label, {int index = 0}) async {
  await tester.tap(find.byType(ComposerPicker).at(index));
  await settleAnimations(tester);
  await tester.tap(find.text(label).last);
  await settleAnimations(tester);
}

Future<ChatSession> _screen(WidgetTester tester, VideoCreation video) async {
  final session = ChatSession(historyCount: 4, videoCreation: video);
  addTearDown(session.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: ChatScreen(session: session),
    ),
  );
  await settleAnimations(tester);
  return session;
}

void main() {
  late Directory dir;
  late File png;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('cc-video-input');
    png = File('${dir.path}/first.png')..writeAsBytesSync(_png);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets(
    'Image to Video passes a local picture and preserves the two other drafts',
    (tester) async {
      final exports = <VideoSettings>[];
      final inputs = <List<ImageAttachment>>[];
      final video = VideoCreation(
        render:
            (
              images,
              name,
              settings, {
              required cancelled,
              required progress,
            }) async {
              inputs.add(images);
              exports.add(settings);
              return '${dir.path}/movie.mp4';
            },
      );
      final session = await _screen(tester, video);
      session.imageCreation.batches.add((
        model: 'test',
        modelRef: 'test',
        prompt: 'summer',
        aspect: '1:1',
        quality: 'auto',
        format: 'png',
        count: 1,
        paths: [png.path],
      ));
      await typeText(tester, 'chat draft');
      await _pick(tester, 'Image');
      await typeText(tester, 'image draft');
      final button = tester.widget<TextButton>(
        find.ancestor(
          of: find.text(englishLocalizations.videoFromImage),
          matching: find.byType(TextButton),
        ),
      );
      await tester.runAsync(button.onPressed! as Future<void> Function());
      await settleAnimations(tester);
      expect(find.byType(VideoToolbar), findsOneWidget);
      expect(video.draft.images.single.bytes, _png);
      expect(find.text(englishLocalizations.videoFade), findsNothing);
      final second = File('${dir.path}/second.png')..writeAsBytesSync(_png);
      final composer = tester.state<ChatComposerState>(
        find.byType(ChatComposer),
      );
      await tester.runAsync(
        () => composer.insertFiles([ComposerFile(second.path)], here: true),
      );
      await settleAnimations(tester);
      await _pick(tester, '9:16', index: 1);
      await _pick(tester, '15s', index: 2);
      await _pick(tester, '1080p', index: 3);
      await _pick(tester, englishLocalizations.videoPush, index: 4);
      await _pick(tester, englishLocalizations.videoWipe, index: 5);
      await pressKey(tester, LogicalKeyboardKey.enter);
      await settleAnimations(tester);
      expect(inputs.single.map((i) => i.name), ['first.png', 'second.png']);
      expect(exports.single.width, 1080);
      expect(exports.single.height, 1920);
      expect(exports.single.frames, 450);
      expect(exports.single.motion, CameraMotion.push);
      expect(exports.single.transition, VideoTransition.wipe);
      expect(exports.single.captions, CaptionStyle.cinema);
      expect(exports.single.music, MusicStyle.mountain);
      expect(find.text('movie.mp4'), findsOneWidget);
      expect(session.itemCount, 4);
      await _pick(tester, 'Image');
      expect(composerController(tester).shownText, 'image draft');
      await _pick(tester, 'Agent');
      expect(composerController(tester).shownText, 'chat draft');
      await _pick(tester, 'Video');
      expect(find.text('movie.mp4'), findsOneWidget);
      expect(video.draft.images, hasLength(2));
    },
  );

  testWidgets(
    'edit a split, keep changes on save and discard cancelled edits',
    (tester) async {
      final video = VideoCreation();
      final session = await _screen(tester, video);
      final l = englishLocalizations;
      await _pick(tester, 'Video');
      await tester.tap(find.text(l.videoBoard));
      await settleAnimations(tester);
      expect(video.error, l.videoNoShots);
      final composer = tester.state<ChatComposerState>(
        find.byType(ChatComposer),
      );
      await tester.runAsync(
        () => composer.insertFiles([ComposerFile(png.path)], here: true),
      );
      await typeText(tester, 'Film');
      await settleAnimations(tester);

      Future<void> tap(String label) async {
        await tester.tap(find.text(label).last);
        await settleAnimations(tester);
      }

      Future<void> open() async {
        await tap(l.videoBoard);
        for (
          var i = 0;
          i < 40 && find.byType(TextFormField).evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        expect(find.byType(TextFormField), findsWidgets);
      }

      await open();
      await tap(l.videoSplit);
      expect(find.byType(TextFormField), findsNWidgets(4));
      await tester.enterText(find.byType(TextFormField).at(1), 'The opening');
      await tester.pump();
      await tap(l.commonSave);
      PictureEdits saved() => video.pictureEdits(video.draft.images).single!;
      expect(saved().split, isTrue);
      expect(saved().copies[ShotPart.left]!.caption, 'The opening');
      await open();
      expect(find.text('The opening'), findsOneWidget);
      await tap(l.videoWrite);
      expect(find.text(l.videoSendTitle), findsOneWidget);
      await tap(l.commonCancel);
      await tap(l.videoFull);
      expect(find.byType(TextFormField), findsNWidgets(2));
      await tap(l.commonCancel);
      expect(saved().split, isTrue);
      expect(session.itemCount, 4);

      await _pick(tester, l.videoNoCaptions, index: 6);
      await _pick(tester, l.videoSilent, index: 7);
      expect(video.captions, CaptionStyle.none);
      expect(video.music, MusicStyle.none);
      await _pick(tester, l.videoStill, index: 4);
      await open();
      await tap(l.videoFull);
      await tap(l.commonSave);
      expect(video.motion, CameraMotion.still);
      expect(video.captions, CaptionStyle.none);
      expect(saved().split, isFalse);
    },
  );

  testWidgets('cancel targets the video and a stale export is ignored', (
    tester,
  ) async {
    final delayed = Completer<String?>();
    var stopped = false;
    final video = VideoCreation(
      render:
          (images, name, settings, {required cancelled, required progress}) {
            cancelled.then((_) {
              stopped = true;
            });
            progress(.4);
            return delayed.future;
          },
    );
    final session = await _screen(tester, video);
    await _pick(tester, 'Video');
    await typeText(tester, 'draft');
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(video.error, englishLocalizations.videoNeedsImage);
    final composer = tester.state<ChatComposerState>(find.byType(ChatComposer));
    await tester.runAsync(
      () => composer.insertFiles([ComposerFile(png.path)], here: true),
    );
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(video.progress, .4);
    await _pick(tester, 'Agent');
    expect(video.busy, isTrue);
    await _pick(tester, 'Video');
    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(stopped, isTrue);
    delayed.complete('late.mp4');
    await tester.pump();
    expect(video.results, isEmpty);
    expect(session.itemCount, 4);
  });

  test(
    'missing FFmpeg and excess frames are reported without sending',
    () async {
      final video = VideoCreation(
        render: (
          images,
          name,
          settings, {
          required cancelled,
          required progress,
        }) async => throw FFmpegMissing(),
      );
      addTearDown(video.dispose);
      final pic = ImageAttachment(bytes: _png, mediaType: 'image/png');
      await video.submit(List.filled(9, pic), '', englishLocalizations);
      expect(video.error, englishLocalizations.videoLimit);
      await video.submit([pic], '', englishLocalizations);
      expect(video.error, englishLocalizations.videoFFmpegMissing);
      expect(video.busy, isFalse);
    },
  );
}
