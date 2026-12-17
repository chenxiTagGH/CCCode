import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import '../theme/codicons.dart';
import '../theme/workbench_theme.dart' show themeColors;
import 'task_plan.dart';
import 'task_plan_labels.dart';

class TaskPlanIndicator extends StatelessWidget {
  const TaskPlanIndicator({
    super.key,
    required this.plan,
    required this.onTap,
    this.expanded = false,
  });

  final TaskPlan plan;
  final VoidCallback onTap;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final status = plan.statusLabel(l10n);
    final color = switch (plan.status) {
      TaskPlanStatus.completed => themeColors['charts.green'],
      TaskPlanStatus.failed => themeColors['charts.red'],
      TaskPlanStatus.paused => themeColors['charts.orange'],
      TaskPlanStatus.running => themeColors['charts.blue'],
      _ => AppColors.textMuted,
    };
    final elapsed = plan.elapsedAt(DateTime.now());
    final time = elapsed.inSeconds > 0 ? taskDuration(elapsed, l10n) : null;
    final label = plan.status == TaskPlanStatus.completed
        ? l10n.taskPlanTitle
        : status;
    final description = [
      status,
      plan.countLabel,
      if (time != null) l10n.taskPlanElapsed(time),
    ].join(', ');
    return Semantics(
      button: true,
      expanded: expanded,
      label: description,
      onTap: onTap,
      excludeSemantics: true,
      child: Tooltip(
        message: '${l10n.taskPlanTitle} · $description',
        child: Material(
          color: expanded ? AppColors.hover : AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: AppColors.partBorder),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: LayoutBuilder(
              builder: (context, bounds) {
                final width = bounds.maxWidth;
                if (width < 54) {
                  return Icon(Codicons.tasklist, size: 16, color: color);
                }
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 3,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Codicons.tasklist, size: 14, color: color),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          width < 155
                              ? plan.countLabel
                              : '$label · ${plan.countLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppColors.text,
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ),
                      if (time != null && width >= 222) ...[
                        const SizedBox(width: 7),
                        Text(
                          time,
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                      if (width >= 95) ...[
                        const SizedBox(width: 4),
                        Icon(
                          expanded ? Codicons.chevronUp : Codicons.chevronDown,
                          size: 13,
                          color: AppColors.textMuted,
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
