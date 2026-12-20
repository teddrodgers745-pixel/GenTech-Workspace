import 'package:flutter/material.dart';

import '../app_state.dart';
import '../services/chat_connectors.dart';

Future<bool> confirmChatTool(
    BuildContext context, ToolPrompt prompt, String model) async {
  final p = settings.palette;
  var remember = false;
  final approved = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                  scrollable: true,
                  insetPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                  contentPadding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  titleTextStyle: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      color: p.text, fontSize: 20, fontWeight: FontWeight.w700),
                  contentTextStyle: Theme.of(ctx)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(color: p.text, fontSize: 15),
                  title: const Text('Разрешить вызов?'),
                  content: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(prompt.name,
                            style: TextStyle(
                                color: p.accent, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Text(prompt.destination),
                        const SizedBox(height: 16),
                        const Text('Данные для отправки'),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              border: Border.all(color: p.border),
                              borderRadius: BorderRadius.circular(12)),
                          child: SelectableText(prompt.arguments,
                              style: const TextStyle(
                                  fontFamily: 'JetBrains Mono', fontSize: 13)),
                        ),
                        const SizedBox(height: 12),
                        Text(
                            'Результат получит модель $model. Возможна плата по тарифу.',
                            style: TextStyle(color: p.muted, height: 1.35)),
                        if (prompt.remember != null)
                          CheckboxListTile(
                            dense: true,
                            controlAffinity: ListTileControlAffinity.leading,
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Больше не спрашивать'),
                            subtitle: const Text(
                                'Для этого инструмента во всех чатах.'),
                            value: remember,
                            onChanged: (v) =>
                                update(() => remember = v ?? false),
                          ),
                      ]),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Отмена')),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(
                            remember ? 'Разрешить' : 'Разрешить один раз')),
                  ],
                )),
      ) ??
      false;
  if (approved && remember && context.mounted) {
    await prompt.remember?.call();
  }
  return approved;
}
