import 'package:flutter/material.dart';
import 'package:gentech_core/gentech_core.dart';

import '../../app_state.dart';

Future<bool> confirmRemoval(BuildContext context, String title, String message,
        {String action = 'Удалить'}) async =>
    await showDialog<bool>(
        context: context,
        builder: (ctx) =>
            AlertDialog(title: Text(title), content: Text(message), actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('Отмена')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(action)),
            ])) ??
    false;

Widget _editor(BuildContext context, List<Widget> children) => SafeArea(
    child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
            20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: children)));

Future<Project?> editProject(BuildContext context, [Project? original]) async {
  var name = original?.name ?? '';
  var instructions = original?.instructions ?? '';
  final form = GlobalKey<FormState>();
  final item = await showModalBottomSheet<Project>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => Form(
          key: form,
          child: _editor(sheet, [
            Text(original == null ? 'Новый проект' : 'Изменить проект',
                style: Theme.of(sheet).textTheme.titleLarge),
            const SizedBox(height: 18),
            TextFormField(
                initialValue: name,
                autofocus: original == null,
                maxLength: 80,
                decoration:
                    const InputDecoration(labelText: 'Название проекта'),
                onChanged: (v) => name = v,
                validator: (v) =>
                    v == null || v.trim().isEmpty ? 'Введите название' : null),
            const SizedBox(height: 10),
            TextFormField(
                initialValue: instructions,
                minLines: 3,
                maxLines: 8,
                maxLength: 3000,
                decoration: const InputDecoration(
                    labelText: 'Инструкции для модели',
                    alignLabelWithHint: true),
                onChanged: (v) => instructions = v),
            const Text(
                'Инструкции передаются текстовой модели в каждом запросе проекта. Не указывайте пароли и ключи.'),
            const SizedBox(height: 18),
            FilledButton(
                onPressed: () {
                  if (form.currentState!.validate())
                    Navigator.pop(
                        sheet,
                        Project(original?.id ?? newId(), name.trim(),
                            instructions: instructions.trim()));
                },
                child: const Text('Сохранить')),
          ])));
  if (item != null) await store.putProject(item);
  return item;
}

Future<bool> saveMemory(BuildContext context, MemoryEntry e) async {
  if (e.enabled) {
    final used = store.memories
        .where((m) => m.id != e.id && m.projectId == e.projectId && m.enabled)
        .fold<int>(0, (n, m) => n + m.text.length);
    if (used + e.text.length > 16000) {
      await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('Слишком много текста'),
                  content: const Text(
                      'В одном разделе можно включить до 16 000 символов. Сократите запись или отключите другую.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx),
                        child: const Text('Понятно'))
                  ]));
      return false;
    }
  }
  await store.putMemory(e);
  return true;
}

Future<void> editMemory(BuildContext context, String? projectId,
    {MemoryEntry? entry, String? fileName, String initial = ''}) async {
  var text = entry?.text ?? initial;
  var enabled = entry?.enabled ?? false;
  final name = entry?.fileName ?? fileName;
  final form = GlobalKey<FormState>();
  final id = entry?.id ?? newId();
  await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => StatefulBuilder(
          builder: (ctx, update) => Form(
              key: form,
              child: _editor(sheet, [
                Text(
                    name ??
                        (entry == null ? 'Новая запись' : 'Изменить запись'),
                    style: Theme.of(sheet).textTheme.titleLarge),
                const SizedBox(height: 16),
                TextFormField(
                    initialValue: text,
                    maxLength: 8000,
                    minLines: 4,
                    maxLines: 10,
                    decoration: const InputDecoration(
                        labelText: 'Текст записи', alignLabelWithHint: true),
                    onChanged: (v) => text = v,
                    validator: (v) =>
                        v == null || v.trim().isEmpty ? 'Введите текст' : null),
                SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Использовать в чатах'),
                    subtitle: Text(projectId == null
                        ? 'Отправлять модели в чатах без проекта'
                        : 'Отправлять модели в чатах этого проекта'),
                    value: enabled,
                    onChanged: (v) => update(() => enabled = v)),
                const SizedBox(height: 16),
                FilledButton(
                    onPressed: () async {
                      if (!form.currentState!.validate()) return;
                      final item = MemoryEntry(id, text.trim(),
                          projectId: projectId,
                          fileName: name,
                          enabled: enabled);
                      if (await saveMemory(sheet, item) && sheet.mounted)
                        Navigator.pop(sheet);
                    },
                    child: const Text('Сохранить')),
                if (entry != null)
                  TextButton(
                      onPressed: () async {
                        if (!await confirmRemoval(sheet, 'Удалить запись?',
                            'Оригинал файла и сообщения в чатах сохранятся.'))
                          return;
                        await store.forget(entry.id);
                        if (sheet.mounted) Navigator.pop(sheet);
                      },
                      child: const Text('Удалить запись')),
              ]))));
}
