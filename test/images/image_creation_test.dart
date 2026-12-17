import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:baocode/chat/chat_models.dart';
import 'package:baocode/chat/chat_screen.dart';
import 'package:baocode/chat/chat_session.dart';
import 'package:baocode/chat/composer/composer.dart';
import 'package:baocode/chat/composer/composer_files.dart';
import 'package:baocode/chat/composer/composer_picker.dart';
import 'package:baocode/images/image_creation.dart';
import 'package:baocode/images/image_toolbar.dart';
import 'package:baocode/l10n/l10n.dart';
import 'package:baocode/models/codex/codex_accounts_io.dart';
import 'package:baocode/models/image_api.dart';
import 'package:baocode/models/image_generation_io.dart';
import 'package:baocode/network/network_proxy_io.dart';
import 'package:baocode/network/proxy_settings.dart';
import 'package:baocode/models/model_provider.dart';
import 'package:baocode/models/model_providers.dart';
import 'package:baocode/platform/data_dir.dart';
import 'package:baocode/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../composer_test.dart'
    show composerController, pressKey, settleAnimations, typeText;

const _provider = ModelProvider(
  id: 'test',
  name: 'Test',
  protocol: ProviderProtocol.openaiChat,
  baseUrl: 'https://example.invalid/v1',
  models: [
    ProviderModel(id: 'gpt-image-1'),
    ProviderModel(id: 'nano-banana'),
    ProviderModel(id: 'text-only'),
  ],
);

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<void> _pick(WidgetTester tester, String label, {int index = 0}) async {
  await tester.tap(find.byType(ComposerPicker).at(index));
  await settleAnimations(tester);
  await tester.tap(find.text(label).last);
  await settleAnimations(tester);
}

Future<ChatSession> _screen(WidgetTester tester, ImageCreation creation) async {
  final session = ChatSession(historyCount: 4, imageCreation: creation);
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
  late ModelProviders before;
  setUp(() {
    before = ModelProviders.current;
    ModelProviders.current = ModelProviders.memory(providers: [_provider]);
  });
  tearDown(() => ModelProviders.current = before);

  test('the aspect picker follows the model size rules', () {
    const flexible = (
      provider: _provider,
      model: ProviderModel(id: 'gpt-image-2'),
    );
    const fixed = (
      provider: _provider,
      model: ProviderModel(id: 'gpt-image-2.5-flare'),
    );
    expect(flexible.aspects, containsAll(['16:9', '9:16']));
    expect(fixed.aspects, ['1:1', '3:2', '2:3']);
  });

  testWidgets('Image has a separate draft and sends only to the image model', (
    tester,
  ) async {
    final requests = <ImageRequest>[];
    final pending = Completer<List<GeneratedImage>>();
    var stopped = false;
    final creation = ImageCreation(
      generate: (provider, model, request, {session, cancelled}) {
        requests.add(request);
        cancelled!.then((_) => stopped = true);
        return pending.future;
      },
    );
    final session = await _screen(tester, creation);
    final original = (
      session.modes!.selected.id,
      session.models?.selected.id,
      session.permissions?.selected.id,
    );
    await typeText(tester, 'unfinished code');
    await _pick(tester, 'Image');
    expect(find.byType(ImageToolbar), findsOneWidget);
    expect(composerController(tester).shownText, isEmpty);
    await typeText(tester, 'a forest');
    await _pick(tester, '2:3', index: 2);
    await _pick(tester, 'High', index: 3);
    await _pick(tester, '×2', index: 4);
    await _pick(tester, 'Transparent PNG', index: 5);
    await pressKey(tester, LogicalKeyboardKey.enter);
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(requests.single.prompt, 'a forest');
    expect(requests.single.aspectRatio, '2:3');
    expect(requests.single.quality, 'high');
    expect(requests.single.count, 2);
    expect(requests.single.outputFormat, 'png');
    expect(requests.single.background, 'transparent');
    expect(session.itemCount, 4);
    await _pick(tester, 'Agent');
    expect(composerController(tester).shownText, 'unfinished code');
    expect((
      session.modes!.selected.id,
      session.models?.selected.id,
      session.permissions?.selected.id,
    ), original);
    expect(creation.busy, isTrue);
    await _pick(tester, 'Image');
    expect(composerController(tester).shownText, 'a forest');
    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(stopped, isTrue);
    expect(creation.busy, isFalse);
    pending.complete([GeneratedImage(bytes: _png)]);
    await tester.pump();
    expect(creation.batches, isEmpty);
    expect(creation.error, isNull);
  });

  testWidgets(
    'no image models in a narrow pane keeps mode switching available',
    (tester) async {
      ModelProviders.current = ModelProviders.memory(providers: []);
      await tester.binding.setSurfaceSize(const Size(360, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final session = await _screen(tester, ImageCreation());
      await _pick(tester, 'Image');
      expect(find.text(englishLocalizations.modelsImageNone), findsOneWidget);
      await typeText(tester, 'a fox');
      await pressKey(tester, LogicalKeyboardKey.enter);
      expect(session.imageCreation.error, englishLocalizations.imagePickTitle);
      expect(session.itemCount, 4);
      await _pick(tester, 'Ask');
      expect(session.modes!.selected.label, 'Ask');
      expect(find.byType(ImageToolbar), findsNothing);
    },
  );

  testWidgets('a dropped reference is sent without its tag or path', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/ref.png')..writeAsBytesSync(_png);
    late ImageRequest sent;
    final creation = ImageCreation(
      generate: (provider, model, request, {session, cancelled}) async {
        sent = request;
        return [];
      },
    );
    await _screen(tester, creation);
    await _pick(tester, 'Image');
    final state = tester.state<ChatComposerState>(find.byType(ChatComposer));
    await tester.runAsync(
      () => state.insertFiles([ComposerFile(file.path)], here: true),
    );
    await settleAnimations(tester);
    await typeText(tester, 'new sky');
    await pressKey(tester, LogicalKeyboardKey.enter);
    expect(sent.prompt, 'new sky');
    expect(sent.references.single.bytes, _png);
    expect(creation.error, englishLocalizations.toolImageFailed);
  });

  test(
    'chat image models ignore unsupported options and save returned files',
    () async {
      final old = DataDirectory.current;
      final dir = Directory.systemTemp.createTempSync();
      DataDirectory.current = DataDirectory(dir.path);
      addTearDown(() {
        DataDirectory.current = old;
        dir.deleteSync(recursive: true);
      });
      late ImageRequest sent;
      final creation =
          ImageCreation(
              generate: (provider, model, request, {session, cancelled}) async {
                sent = request;
                return [GeneratedImage(bytes: _png)];
              },
            )
            ..modelRef = modelRef('test', 'nano-banana')
            ..aspect = '16:9'
            ..format = 'transparent'
            ..count = 4;
      addTearDown(creation.dispose);
      await creation.submit(
        prompt: ' a fox ',
        references: [ImageAttachment(bytes: _png, mediaType: 'image/png')],
        session: null,
        l10n: englishLocalizations,
      );
      expect(sent.count, 1);
      expect(sent.quality, isNull);
      expect(sent.background, isNull);
      expect(sent.outputFormat, isNull);
      expect(sent.aspectRatio, '16:9');
      expect(sent.references.single.bytes, _png);
      expect(creation.error, isNull);
      final batch = creation.batches.single;
      expect(batch.prompt, 'a fox');
      expect(File(batch.paths.single).readAsBytesSync(), _png);
    },
  );

  testWidgets(
    'results reuse the submitted settings and support continuing an edit',
    (tester) async {
      final dir = Directory.systemTemp.createTempSync();
      final old = DataDirectory.current;
      DataDirectory.current = DataDirectory(dir.path);
      addTearDown(() {
        DataDirectory.current = old;
        dir.deleteSync(recursive: true);
      });
      final requests = <ImageRequest>[];
      final creation =
          ImageCreation(
              generate: (p, m, request, {session, cancelled}) async {
                requests.add(request);
                return [GeneratedImage(bytes: _png)];
              },
            )
            ..quality = 'high'
            ..aspect = '2:3';
      final session = await _screen(tester, creation);
      await _pick(tester, 'Image');
      await tester.runAsync(
        () => creation.submit(
          prompt: 'the lake',
          references: [],
          session: null,
          l10n: englishLocalizations,
        ),
      );
      await settleAnimations(tester);
      creation.update(() {
        creation.quality = 'auto';
        creation.aspect = '1:1';
        creation.modelRef = modelRef('test', 'nano-banana');
      });
      await settleAnimations(tester);
      await tester.tap(find.text(englishLocalizations.imageReuse));
      await settleAnimations(tester);
      expect(creation.selected?.model.id, 'gpt-image-1');
      expect(creation.quality, 'high');
      expect(creation.aspect, '2:3');
      expect(composerController(tester).shownText, 'the lake');
      final composer = tester.state<ChatComposerState>(
        find.byType(ChatComposer),
      );
      await tester.runAsync(
        () => composer.editResult(creation.batches.single.paths.single),
      );
      await settleAnimations(tester);
      await typeText(tester, 'add mist');
      await tester.runAsync(() async {
        final finished = Completer<void>();
        void check() {
          if (!creation.busy && !finished.isCompleted) finished.complete();
        }

        creation.addListener(check);
        try {
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
          await finished.future.timeout(const Duration(seconds: 5));
        } finally {
          creation.removeListener(check);
        }
      });
      await settleAnimations(tester);
      expect(requests.last.prompt, 'add mist');
      expect(requests.last.references.single.bytes, _png);
      expect(session.itemCount, 4);
      expect(creation.batches, hasLength(2));
    },
  );

  test('invalid references, stale models and cancelled runs cannot leak into a retry', () async {
    final calls = <Completer<List<GeneratedImage>>>[];
    final creation = ImageCreation(
      generate: (provider, model, request, {session, cancelled}) {
        final call = Completer<List<GeneratedImage>>();
        calls.add(call);
        return call.future;
      },
    );
    addTearDown(creation.dispose);
    Future<void> run([int count = 0]) => creation.submit(
      prompt: 'a forest',
      references: List.filled(
        count,
        ImageAttachment(bytes: _png, mediaType: 'image/png'),
      ),
      session: null,
      l10n: englishLocalizations,
    );
    await run(9);
    expect(creation.error, englishLocalizations.imageReferenceLimit(8));
    creation.modelRef = 'deleted';
    await run();
    expect(creation.error, englishLocalizations.imagePickTitle);
    expect(calls, isEmpty);
    creation.modelRef = null;
    final old = run();
    creation.cancel();
    final retry = run();
    calls.first.completeError(Exception('stale'));
    await old;
    expect(creation.busy, isTrue);
    expect(creation.error, isNull);
    calls.last.completeError(Exception('retry'));
    await retry;
    expect(creation.error, contains('retry'));
    expect(creation.busy, isFalse);
  });

  test(
    'cancelling a live image HTTP request leaves another request intact',
    () async {
      final proxy = NetworkProxy.instance;
      NetworkProxy.instance = NetworkProxy(
        system: () async => const ProxyRoute.direct(),
        environment: () async => const {},
      );
      addTearDown(() => NetworkProxy.instance = proxy);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final started = Completer<void>();
      final provider = _provider.copyWith(
        baseUrl: 'http://127.0.0.1:${server.port}/v1',
      );
      final generator = ImageGenerator(
        codex: CodexAccounts(providers: () => ModelProviders.current),
        key: (_) async => null,
      );
      server.listen((request) async {
        final body = jsonDecode(await utf8.decodeStream(request)) as Map;
        if (body['prompt'] == 'stop') {
          started.complete();
          return;
        }
        request.response.write(
          jsonEncode({
            'data': [
              {'b64_json': base64Encode(_png)},
            ],
          }),
        );
        await request.response.close();
      });
      await HttpOverrides.runWithHttpOverrides(() async {
        final cancellation = Completer<void>();
        final stopped = generator.generate(
          provider,
          provider.models.first,
          const ImageRequest(prompt: 'stop'),
          cancelled: cancellation.future,
        );
        final failed = expectLater(stopped, throwsException);
        await started.future.timeout(const Duration(seconds: 5));
        final other = generator.generate(
          provider,
          provider.models.first,
          const ImageRequest(prompt: 'keep'),
        );
        cancellation.complete();
        await failed.timeout(const Duration(seconds: 5));
        expect((await other).single.bytes, _png);
      }, _LoopbackHttp());
    },
  );
}

class _LoopbackHttp extends HttpOverrides {}
