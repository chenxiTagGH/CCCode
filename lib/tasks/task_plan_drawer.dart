import 'package:flutter/material.dart';

import '../ide/ide_button.dart';
import '../ide/ide_dialog.dart';
import '../ide/ide_hover.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../theme/codicons.dart';
import '../theme/workbench_theme.dart' show themeColors;
import 'task_plan.dart';
import 'task_plan_labels.dart';

class TaskPlanDrawer extends StatelessWidget {
  const TaskPlanDrawer({
    super.key,
    required this.plan,
    required this.onClose,
    this.onPause,
    this.onResume,
    this.onRetry,
    this.onStop,
    this.expand = false,
    this.inTitleBar = false,
  });

  final TaskPlan plan;
  final VoidCallback onClose;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onStop;
  final bool expand;
  final bool inTitleBar;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final now = DateTime.now();
    final elapsed = plan.elapsedAt(now);
    final title = plan.title == TaskPlan.defaultTitle
        ? l10n.taskPlanTitle
        : plan.title;
    final summary = [
      plan.statusLabel(l10n),
      plan.countLabel,
      if (elapsed.inSeconds > 0)
        l10n.taskPlanElapsed(taskDuration(elapsed, l10n)),
    ].join(' · ');
    final content = SafeArea(
      child: Column(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inTitleBar && plan.title == TaskPlan.defaultTitle)
            const SizedBox(height: 5)
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 6, 4),
              child: Row(
                children: [
                  Icon(Codicons.tasklist, size: 14, color: AppColors.textMuted),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        if (!inTitleBar)
                          Text(
                            summary,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IdeActionButton(
                    tooltip: l10n.commonClose,
                    icon: Codicons.close,
                    onPressed: onClose,
                  ),
                ],
              ),
            ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: !expand,
              padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
              itemCount: plan.steps.length,
              itemBuilder: (context, index) {
                final step = plan.steps[index];
                return _TaskStepTile(
                  step:
                      plan.resumeRequested &&
                          step.status == TaskStepStatus.paused
                      ? step.copyWith(status: TaskStepStatus.pending)
                      : step,
                  now: now,
                );
              },
            ),
          ),
          _Controls(
            plan: plan,
            onPause: onPause,
            onResume: onResume,
            onRetry: onRetry,
            onStop: onStop,
          ),
        ],
      ),
    );
    if (expand) return content;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 264),
      child: SizedBox(
        width: inTitleBar ? 380 : 300,
        child: Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            border: Border.all(color: AppColors.partBorder),
            borderRadius: BorderRadius.circular(8),
            boxShadow: IdeHoverColors.shadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(type: MaterialType.transparency, child: content),
        ),
      ),
    );
  }
}

class _TaskStepTile extends StatelessWidget {
  const _TaskStepTile({required this.step, required this.now});

  final TaskStep step;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final (icon, color) = switch (step.status) {
      TaskStepStatus.completed => (Codicons.check, themeColors['charts.green']),
      TaskStepStatus.running => (
        Codicons.playCircle,
        themeColors['charts.blue'],
      ),
      TaskStepStatus.failed => (Codicons.error, themeColors['charts.red']),
      TaskStepStatus.paused => (
        Codicons.debugPause,
        themeColors['charts.orange'],
      ),
      TaskStepStatus.cancelled => (Codicons.circleSlash, AppColors.textMuted),
      TaskStepStatus.pending => (Codicons.circleOutline, AppColors.textMuted),
    };
    final elapsed = step.elapsedAt(now);
    final hasTime = elapsed.inSeconds > 0;
    final time = taskDuration(elapsed, l10n);
    final detail = switch (step.status) {
      TaskStepStatus.pending => _estimate(step, l10n),
      TaskStepStatus.running =>
        hasTime ? l10n.taskPlanElapsed(time) : l10n.taskPlanRunning,
      TaskStepStatus.completed =>
        hasTime ? l10n.taskPlanStepCompleted(time) : null,
      TaskStepStatus.failed => [
        hasTime ? l10n.taskPlanStepFailed(time) : l10n.taskPlanFailed,
        ?step.error,
      ].join(' · '),
      TaskStepStatus.paused =>
        hasTime ? l10n.taskPlanStepPaused(time) : l10n.taskPlanPaused,
      TaskStepStatus.cancelled => l10n.taskPlanStepCancelled,
    };
    final completed = step.status == TaskStepStatus.completed;
    final running = step.status == TaskStepStatus.running;
    final trailing = switch (step.status) {
      TaskStepStatus.completed => hasTime ? time : null,
      TaskStepStatus.running => hasTime ? time : l10n.taskPlanRunning,
      _ => null,
    };
    final description =
        detail ?? (completed ? l10n.taskPlanCompleted : l10n.taskPlanPending);
    return Semantics(
      container: true,
      label: '${step.title}, $description',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 15, color: color),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.title,
                    style: TextStyle(
                      color: AppColors.text,
                      height: 1.5,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                  if (detail != null && !completed && !running)
                    Text(
                      detail,
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 11,
                      ),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              Text(
                trailing,
                style: TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11.5,
                  height: 1.6,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String? _estimate(TaskStep step, AppLocalizations l10n) {
    final min = step.estimateMin;
    final max = step.estimateMax;
    if (min == null && max == null) return null;
    return l10n.taskPlanEstimate(
      taskDuration(min ?? max!, l10n),
      taskDuration(max ?? min!, l10n),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.plan,
    this.onPause,
    this.onResume,
    this.onRetry,
    this.onStop,
  });

  final TaskPlan plan;
  final VoidCallback? onPause;
  final VoidCallback? onResume;
  final VoidCallback? onRetry;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final pausing =
        plan.pauseRequested &&
        (plan.status != TaskPlanStatus.paused || plan.resumeRequested);
    final canStop =
        !pausing &&
        onStop != null &&
        plan.status != TaskPlanStatus.completed &&
        plan.status != TaskPlanStatus.cancelled;
    final canPause =
        !pausing &&
        onPause != null &&
        (plan.status == TaskPlanStatus.running ||
            plan.status == TaskPlanStatus.pending ||
            plan.resumeRequested);
    final canResume =
        !pausing &&
        !plan.resumeRequested &&
        onResume != null &&
        (plan.status == TaskPlanStatus.paused ||
            plan.status == TaskPlanStatus.pending);
    final canRetry =
        !pausing &&
        !plan.resumeRequested &&
        onRetry != null &&
        plan.status == TaskPlanStatus.failed;
    if (!canStop && !canPause && !canResume && !canRetry) {
      return const SizedBox(height: 4);
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 2, 8, 8),
      child: Wrap(
        spacing: 6,
        runSpacing: 4,
        children: [
          if (canPause)
            IdeButton(
              secondary: true,
              label: l10n.taskPlanPause,
              icon: Codicons.debugPause,
              onPressed: onPause,
            ),
          if (canResume)
            IdeButton(
              label: l10n.taskPlanResume,
              icon: Codicons.play,
              onPressed: onResume,
            ),
          if (canRetry)
            IdeButton(
              label: l10n.taskPlanRetry,
              icon: Codicons.refresh,
              onPressed: onRetry,
            ),
          if (canStop)
            IdeButton(
              secondary: true,
              label: l10n.taskPlanStop,
              icon: Codicons.debugStop,
              onPressed: () => _confirmStop(context),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmStop(BuildContext context) async {
    final l10n = context.l10n;
    final choice = await showIdeDialog(
      context,
      message: l10n.taskPlanStopConfirmation,
      buttons: [l10n.taskPlanStop],
    );
    if (choice == 0) onStop?.call();
  }
}
