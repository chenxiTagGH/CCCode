import '../l10n/l10n.dart';
import 'task_plan.dart';

extension TaskPlanLabels on TaskPlan {
  String statusLabel(AppLocalizations l10n) => switch (status) {
    _
        when pauseRequested &&
            (status != TaskPlanStatus.paused || resumeRequested) =>
      l10n.taskPlanPausing,
    _ when resumeRequested => l10n.taskPlanResuming,
    TaskPlanStatus.pending => l10n.taskPlanPending,
    TaskPlanStatus.running => l10n.taskPlanRunning,
    TaskPlanStatus.completed => l10n.taskPlanCompleted,
    TaskPlanStatus.failed => l10n.taskPlanFailed,
    TaskPlanStatus.paused => l10n.taskPlanPaused,
    TaskPlanStatus.cancelled => l10n.taskPlanCancelled,
  };

  String get countLabel => '$completedCount/${steps.length}';
}

String taskDuration(Duration time, AppLocalizations l10n) {
  final seconds = time.inSeconds;
  if (seconds < 60) return l10n.durationSeconds(seconds);
  if (seconds % 60 == 0 && l10n.localeName == 'en') return '${time.inMinutes}m';
  return l10n.durationMinutesSeconds(time.inMinutes, seconds % 60);
}
