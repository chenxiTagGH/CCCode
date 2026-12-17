import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:baocode/chat/chat_column.dart';
import 'package:baocode/chat/chat_screen.dart';
import 'package:baocode/chat/chat_session.dart';
import 'package:baocode/l10n/l10n.dart';
import 'package:baocode/tasks/task_plan.dart';
import 'package:baocode/tasks/task_plan_controller.dart';
import 'package:baocode/tasks/task_plan_drawer.dart';
import 'package:baocode/tasks/task_plan_indicator.dart';
import 'package:baocode/tasks/task_plan_panel.dart';
import 'package:baocode/theme/app_theme.dart';
import 'package:baocode/theme/codicons.dart';

void main() {
  TaskPlan plan({
    TaskPlanStatus status = TaskPlanStatus.running,
    bool pauseRequested = false,
    bool resumeRequested = false,
  }) => TaskPlan(
    title: 'Prepare release',
    status: status,
    pauseRequested: pauseRequested,
    resumeRequested: resumeRequested,
    steps: [
      const TaskStep(
        id: 'one',
        title: 'Build',
        status: TaskStepStatus.completed,
      ),
      const TaskStep(
        id: 'two',
        title: 'Verify',
        status: TaskStepStatus.running,
      ),
      const TaskStep(
        id: 'three',
        title: 'Publish',
        estimateMin: Duration(seconds: 30),
        estimateMax: Duration(minutes: 1),
      ),
    ],
  );

  Widget app(Widget child) => MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: child),
  );

  testWidgets('indicator exposes status and completion count', (tester) async {
    await tester.pumpWidget(app(TaskPlanIndicator(plan: plan(), onTap: () {})));
    expect(find.text('In progress · 1/3'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'In progress, 1/3')), findsOneWidget);
  });

  testWidgets('the indicator shows the pending control action', (tester) async {
    await tester.pumpWidget(
      app(TaskPlanIndicator(plan: plan(pauseRequested: true), onTap: () {})),
    );
    expect(find.text('Pausing… · 1/3'), findsOneWidget);

    await tester.pumpWidget(
      app(
        TaskPlanIndicator(
          plan: plan(status: TaskPlanStatus.paused, resumeRequested: true),
          onTap: () {},
        ),
      ),
    );
    expect(find.text('Continuing… · 1/3'), findsOneWidget);
    expect(find.text('Paused · 1/3'), findsNothing);
  });

  testWidgets('drawer uses regular text and keeps meaningful details', (
    tester,
  ) async {
    final sample = plan();
    final withUnknownEstimate = sample.copyWith(
      steps: [
        ...sample.steps,
        const TaskStep(id: 'four', title: 'Notify'),
      ],
    );
    var pauses = 0;
    await tester.pumpWidget(
      app(
        TaskPlanDrawer(
          plan: withUnknownEstimate,
          onClose: () {},
          onPause: () => pauses++,
        ),
      ),
    );

    final title = tester.widget<Text>(find.text('Prepare release'));
    final step = tester.widget<Text>(find.text('Build'));
    expect(title.style?.fontSize, 12);
    expect(title.style?.fontWeight, FontWeight.w400);
    expect(step.style?.fontSize, 12.5);
    expect(step.style?.fontWeight, FontWeight.w400);
    expect(step.style?.decoration, isNull);
    expect(find.byIcon(Codicons.check), findsOneWidget);
    expect(find.text('Estimated 30s–1m'), findsOneWidget);
    expect(find.text('Estimated time unavailable'), findsNothing);
    expect(find.text('Completed · 0s'), findsNothing);
    await tester.tap(find.text('Pause'));
    expect(pauses, 1);
  });

  testWidgets(
    'completion folds into the chat title and preserves manual reopen',
    (tester) async {
      final session = ChatSession();
      addTearDown(session.dispose);
      final controller = session.taskPlanController;
      const tools = Key('window-tools');
      const title = '视频制作能力咨询';
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ChatScreen(
            session: session,
            title: title,
            titleBarInset: 12,
            trailing: const SizedBox(key: tools, width: 112, height: 22),
          ),
        ),
      );
      final indicator = find.byType(TaskPlanIndicator);
      final drawer = find.byType(TaskPlanDrawer);
      expect(indicator, findsNothing);
      controller.value = plan().copyWith(title: TaskPlan.defaultTitle);
      await tester.pump();
      expect(drawer, findsOneWidget);
      expect(
        tester.getTopLeft(drawer).dy,
        greaterThan(AppMetrics.titleBarHeight),
      );
      expect(
        tester.getCenter(indicator).dy,
        tester.getCenter(find.text(title)).dy,
      );
      expect(
        tester.getTopRight(indicator).dx,
        lessThan(tester.getTopLeft(find.byKey(tools)).dx),
      );
      expect(find.text('Task plan'), findsNothing);

      final done = TaskPlan(
        title: TaskPlan.defaultTitle,
        status: TaskPlanStatus.completed,
        steps: [
          for (final (index, step) in plan().steps.indexed)
            step.copyWith(
              status: TaskStepStatus.completed,
              elapsed: Duration(seconds: [30, 467, 128][index]),
            ),
        ],
      );
      controller.value = done;
      await tester.pump();
      expect(drawer, findsNothing);
      expect(find.text('任务清单 · 3/3'), findsOneWidget);
      expect(find.text('10分25秒'), findsOneWidget);
      await tester.tap(indicator);
      await tester.pump();
      expect(drawer, findsOneWidget);
      expect(find.text('7分47秒'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('7分47秒')).dx,
        greaterThan(tester.getTopRight(find.text('Verify')).dx),
      );
      expect(find.textContaining('已完成 ·'), findsNothing);
      controller.value = done.copyWith();
      await tester.pump();
      expect(drawer, findsOneWidget);
      await tester.tap(indicator);
      await tester.pump();
      expect(drawer, findsNothing);
      await tester.tap(indicator);
      await tester.pump();
      await tester.tapAt(const Offset(15, 200));
      await tester.pump();
      expect(drawer, findsNothing);
      controller.value = null;
      await tester.pump();
      expect(indicator, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('restored completed plans stay folded and failures reopen', (
    tester,
  ) async {
    final controller = TaskPlanController()
      ..value = plan(status: TaskPlanStatus.completed);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(TaskPlanPanel(controller: controller, child: const SizedBox())),
    );
    expect(find.byType(TaskPlanDrawer), findsNothing);
    controller.value = plan();
    await tester.pump();
    await tester.tap(find.byIcon(Codicons.close));
    await tester.pump();
    controller.value = plan();
    await tester.pump();
    expect(find.byType(TaskPlanDrawer), findsNothing);
    controller.value = plan(status: TaskPlanStatus.failed);
    await tester.pump();
    expect(find.byType(TaskPlanDrawer), findsOneWidget);
  });

  testWidgets('long titles leave room for progress and window controls', (
    tester,
  ) async {
    final session = ChatSession();
    addTearDown(session.dispose);
    session.taskPlanController.value = plan();
    final title = 'A long chat title ' * 12;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Center(
          child: SizedBox(
            width: 360,
            height: 550,
            child: ChatScreen(
              session: session,
              title: title,
              titleBarInset: 12,
              trailing: const SizedBox(width: 140, height: 22),
            ),
          ),
        ),
      ),
    );
    expect(find.text('1/3'), findsOneWidget);
    expect(
      tester.getTopRight(find.text(title)).dx,
      lessThanOrEqualTo(tester.getTopLeft(find.byType(TaskPlanIndicator)).dx),
    );
    await tester.tap(find.byType(TaskPlanIndicator));
    await tester.pump();
    expect(find.byType(TaskPlanDrawer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('panel auto opens and can be closed', (tester) async {
    final controller = TaskPlanController()..value = plan();
    await tester.pumpWidget(
      app(TaskPlanPanel(controller: controller, child: const SizedBox())),
    );
    await tester.pump();
    expect(find.text('Prepare release'), findsOneWidget);
    expect(find.byType(TaskPlanIndicator), findsNothing);
    await tester.tap(find.byIcon(Codicons.close));
    await tester.pump();
    expect(find.text('Prepare release'), findsNothing);
    expect(find.byType(TaskPlanIndicator), findsOneWidget);
    await tester.tap(find.byType(TaskPlanIndicator));
    await tester.pump();
    expect(find.text('Prepare release'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('stop runs only after confirmation', (tester) async {
    var stops = 0;
    await tester.pumpWidget(
      app(TaskPlanDrawer(plan: plan(), onClose: () {}, onStop: () => stops++)),
    );

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    expect(stops, 0);
    expect(
      find.text('Stop this task plan? Completed steps will be kept.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(stops, 0);

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stop').hitTestable());
    await tester.pumpAndSettle();
    expect(stops, 1);
  });

  testWidgets('panel drawer stays compact at the top right', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TaskPlanController()..value = plan();
    await tester.pumpWidget(
      app(
        SizedBox(
          width: 1200,
          height: 800,
          child: TaskPlanPanel(controller: controller, child: const SizedBox()),
        ),
      ),
    );
    await tester.pump();

    final drawer = find.byType(TaskPlanDrawer);
    expect(tester.getTopLeft(drawer).dx, greaterThan(870));
    expect(tester.getTopLeft(drawer).dy, closeTo(12, 1));
    expect(tester.getSize(drawer).width, lessThanOrEqualTo(300));
    expect(tester.getSize(drawer).height, lessThan(210));
    controller.dispose();
  });

  testWidgets('a long list scrolls inside the floating drawer', (tester) async {
    final controller = TaskPlanController()
      ..create(
        steps: [
          for (var index = 1; index <= 18; index++)
            TaskStep(
              id: 'step-$index',
              title:
                  'Review the workspace and verify the expected output for step $index',
            ),
        ],
      );
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      app(
        Center(
          child: SizedBox(
            width: 270,
            height: 300,
            child: TaskPlanPanel(
              controller: controller,
              child: const SizedBox(),
            ),
          ),
        ),
      ),
    );

    final drawer = find.byType(TaskPlanDrawer);
    final list = find.descendant(of: drawer, matching: find.byType(ListView));
    expect(tester.getSize(drawer).width, lessThanOrEqualTo(246));
    expect(tester.getSize(drawer).height, lessThanOrEqualTo(264));
    await tester.scrollUntilVisible(
      find.text(
        'Review the workspace and verify the expected output for step 18',
      ),
      80,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    // Paint the final position chosen by Scrollable.ensureVisible.
    await tester.pumpAndSettle();
    expect(
      find
          .text(
            'Review the workspace and verify the expected output for step 18',
          )
          .hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the drawer and indicator leave room for the chat rail', (
    tester,
  ) async {
    const railInset = 60.0;
    final controller = TaskPlanController()..value = plan();
    addTearDown(controller.dispose);
    final chat = find.byType(TaskPlanPanel);
    await tester.pumpWidget(
      app(
        ChatColumnInset(
          right: railInset,
          child: TaskPlanPanel(controller: controller, child: const SizedBox()),
        ),
      ),
    );

    final right = tester.getTopRight(chat).dx - railInset;
    expect(tester.getTopRight(find.byType(TaskPlanDrawer)).dx, right);
    await tester.tap(find.byIcon(Codicons.close));
    await tester.pump();
    expect(tester.getTopRight(find.byType(TaskPlanIndicator)).dx, right);
  });

  testWidgets('drawer stays open while the task runs', (tester) async {
    final controller = TaskPlanController()..value = plan();
    await tester.pumpWidget(
      app(TaskPlanPanel(controller: controller, child: const SizedBox())),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Prepare release'), findsOneWidget);
    controller.dispose();
  });

  testWidgets('failed plan keeps drawer visible', (tester) async {
    final controller = TaskPlanController()
      ..value = plan(status: TaskPlanStatus.failed);
    await tester.pumpWidget(
      app(TaskPlanPanel(controller: controller, child: const SizedBox())),
    );
    await tester.pump();
    expect(find.text('Prepare release'), findsOneWidget);
    controller.dispose();
  });
}
