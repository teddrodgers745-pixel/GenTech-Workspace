import 'package:flutter/material.dart';

/// Collapsing the controls never changes their values.
class ParameterToggle extends StatelessWidget {
  final String summary;
  final IconData icon;
  final bool expanded;
  final VoidCallback onTap;

  const ParameterToggle(
      {super.key,
      required this.summary,
      required this.icon,
      required this.expanded,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).colorScheme;
    return Semantics(
      expanded: expanded,
      child: Tooltip(
        message: expanded ? 'Скрыть параметры' : 'Показать параметры',
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            constraints: const BoxConstraints(minHeight: 36),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: theme.primary.withValues(alpha: .07),
              border: Border.all(color: theme.primary.withValues(alpha: .24)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: theme.primary),
              const SizedBox(width: 6),
              Flexible(
                  child: Text(summary,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: theme.onSurface,
                          fontSize: 12,
                          fontWeight: FontWeight.w600))),
              const SizedBox(width: 4),
              Icon(expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18, color: theme.primary),
            ]),
          ),
        ),
      ),
    );
  }
}
