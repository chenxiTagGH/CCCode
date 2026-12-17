import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../chat/chat_column.dart';
import 'task_plan.dart';
import 'task_plan_controller.dart';
import 'task_plan_drawer.dart';
import 'task_plan_indicator.dart';

class TaskPlanPanel extends StatefulWidget {
  const TaskPlanPanel({
    super.key,
    required this.controller,
    required this.child,
    this.titleBarHeight = 0,
    this.onPause,
    this.onResume,
    this.onRetry,
    this.onStop,
  });

  final TaskPlanController controller;
  final Widget child;

  /// Chats without a local title bar keep the floating toggle.
  final double titleBarHeight;

  static Widget? indicatorOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TitleIndicator>()?.indicator;

  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onStop;

  @override
  State<TaskPlanPanel> createState() => _TaskPlanPanelState();
}

class _TaskPlanPanelState extends State<TaskPlanPanel> {
  Timer? _clock;
  bool _drawerOpen = false;
  int _lastPlanHash = 0;
  TaskPlanStatus? _lastStatus;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    _changed();
  }

  @override
  void didUpdateWidget(covariant TaskPlanPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      _lastStatus = null;
      widget.controller.addListener(_changed);
      _changed();
    }
  }

  void _changed() {
    final plan = widget.controller.value;
    final status = plan?.status;
    final hash = plan == null
        ? 0
        : Object.hash(
            plan.title,
            Object.hashAll(
              plan.steps.map((step) => Object.hash(step.id, step.title)),
            ),
          );
    final newPlan = _lastStatus == null || hash != _lastPlanHash;
    final justFailed = status == TaskPlanStatus.failed && _lastStatus != status;
    final completionChanged =
        (_lastStatus == TaskPlanStatus.completed) !=
        (status == TaskPlanStatus.completed);
    // Repeated snapshots must respect a manual reopen after completion.
    if (status == null || newPlan || completionChanged || justFailed) {
      _drawerOpen = status != null && status != TaskPlanStatus.completed;
    }
    _lastStatus = status;
    _lastPlanHash = hash;
    if (status == TaskPlanStatus.running &&
        plan!.currentStep?.runningSince != null) {
      _clock ??= Timer.periodic(const Duration(seconds: 1), (_) {
        setState(() {});
      });
    } else {
      _clock?.cancel();
      _clock = null;
    }
    setState(() {});
  }

  void _close() => setState(() => _drawerOpen = false);

  @override
  void dispose() {
    _clock?.cancel();
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.controller.value;
    final inTitle = widget.titleBarHeight > 0;
    final right = math.max(12.0, ChatColumnInset.of(context));
    final left = math.max(12.0, ChatColumnInset.leftOf(context));
    final indicator = plan == null
        ? null
        : TapRegion(
            groupId: this,
            child: TaskPlanIndicator(
              plan: plan,
              expanded: _drawerOpen,
              onTap: () => setState(() => _drawerOpen = !_drawerOpen),
            ),
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        _TitleIndicator(
          indicator: inTitle ? indicator : null,
          child: widget.child,
        ),
        if (plan != null && _drawerOpen)
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                left,
                inTitle ? widget.titleBarHeight + 4 : 12,
                right,
                12,
              ),
              child: Align(
                alignment: Alignment.topRight,
                child: TapRegion(
                  groupId: this,
                  onTapOutside: inTitle ? (_) => _close() : null,
                  child: TaskPlanDrawer(
                    plan: plan,
                    inTitleBar: inTitle,
                    onClose: _close,
                    onPause: widget.onPause,
                    onResume: widget.onResume,
                    onRetry: widget.onRetry,
                    onStop: widget.onStop,
                  ),
                ),
              ),
            ),
          )
        else if (!inTitle && indicator != null)
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.fromLTRB(left, 12, right, 12),
              child: Align(alignment: Alignment.topRight, child: indicator),
            ),
          ),
      ],
    );
  }
}

class _TitleIndicator extends InheritedWidget {
  const _TitleIndicator({required this.indicator, required super.child});

  final Widget? indicator;

  @override
  bool updateShouldNotify(_TitleIndicator oldWidget) =>
      indicator != oldWidget.indicator;
}
