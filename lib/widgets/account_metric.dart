import 'package:flutter/material.dart';
import '../theme.dart';

Widget accountMetric(
  Palette p,
  String label,
  String value, {
  double? progress,
}) {
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: p.bg.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: p.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          softWrap: true,
          style: TextStyle(fontSize: 11.5, color: p.muted),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          softWrap: true,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: p.text,
            height: 1.25,
          ),
        ),
        if (progress != null) ...[
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              color: p.accent,
              backgroundColor: p.border,
            ),
          ),
        ],
      ],
    ),
  );
}
