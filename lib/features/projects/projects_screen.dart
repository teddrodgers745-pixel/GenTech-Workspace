import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:gentech_core/gentech_core.dart';

import '../../app_state.dart';
import '../../models/chat.dart';
import 'project_editors.dart';
import '../files/project_files.dart';

typedef ProjectTarget = ({Chat? chat, String projectId});

Future<void> chooseChatProject(BuildContext context, Chat chat) async {
  final id = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
      Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text('Выбрать проект',
              style: Theme.of(context).textTheme.titleLarge)),
      const Padding(
          padding: EdgeInsets.symmetric(horizontal: 20),
          child: Text(
              'Новые запросы будут учитывать инструкции и включённую память выбранного проекта. История чата сохранится.')),
      for (final p in <Project?>[null, ...store.projects])
        ListTile(
          leading: Icon(
              p == null ? Icons.chat_bubble_outline : Icons.folder_outlined),
          title: Text(p?.name ?? 'Без проекта'),
          trailing: chat.projectId == p?.id ? const Icon(Icons.check) : null,
          onTap: () => Navigator.pop(context, p?.id ?? ''),
        ),
      ListTile(
          leading: const Icon(Icons.create_new_folder_outlined),
          title: const Text('Создать проект'),
          onTap: () async {
            final created = await editProject(context);
            if (created != null && context.mounted)
              Navigator.pop(context, created.id);
          })
    ])),
  );
  if (id != null) await store.assign(chat, id.isEmpty ? null : id);
}

class ProjectsScreen extends StatelessWidget {
  const ProjectsScreen({super.key});

  Future<void> _open(BuildContext context, String? id) async {
    final result = await Navigator.push<ProjectTarget>(
        context, MaterialPageRoute(builder: (_) => ProjectDetails(id: id)));
    if (context.mounted && result != null) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final accent = Theme.of(context).colorScheme.primary;
        return Scaffold(
          appBar: AppBar(title: const Text('Проекты')),
          body: SafeArea(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  children: [
                Card(
                    child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  leading: Icon(Icons.bookmarks_outlined, color: accent),
                  title: const Text('Личная память'),
                  subtitle: const Text('Для чатов без проекта'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(context, null),
                )),
                const SizedBox(height: 24),
                Text('Мои проекты',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                if (store.projects.isEmpty)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                          'Объедините чаты одной задачи. У каждого проекта свои инструкции, файлы и память.',
                          style: Theme.of(context)
                              .textTheme
                              .bodyLarge
                              ?.copyWith(height: 1.45))),
                for (final p in store.projects)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                          child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        leading: Icon(Icons.folder_outlined,
                            color: accent, size: 28),
                        title: Text(p.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                            'Чатов ${store.chats.where((c) => c.projectId == p.id).length}  ·  Файлов ${store.files.where((f) => f.projectId == p.id).length}  ·  В памяти ${store.memories.where((m) => m.projectId == p.id).length}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => _open(context, p.id),
                      ))),
                const SizedBox(height: 6),
                FilledButton.icon(
                    icon: const Icon(Icons.create_new_folder_outlined),
                    label: const Text('Создать проект'),
                    onPressed: () async {
                      final p = await editProject(context);
                      if (p != null && context.mounted)
                        await _open(context, p.id);
                    }),
              ])),
        );
      });
}

class ProjectDetails extends StatefulWidget {
  final String? id;
  const ProjectDetails({super.key, required this.id});
  @override
  State<ProjectDetails> createState() => _ProjectDetailsState();
}

class _ProjectDetailsState extends State<ProjectDetails> {
  int _tab = 0;
  String _search = '';
  Future<void> _import() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['txt', 'md'],
          allowMultiple: false,
          withData: false);
      if (picked == null || !mounted) return;
      final file = picked.files.single;
      final path = file.path;
      if (path == null ||
          file.size > 32768 ||
          !RegExp(r'\.(txt|md)$', caseSensitive: false).hasMatch(file.name)) {
        throw const FormatException();
      }
      final bytes =
          await File(path).openRead(0, 32769).expand((part) => part).toList();
      final text = utf8.decode(bytes).trim();
      if (text.isEmpty || text.contains('\u0000') || text.length > 8000)
        throw const FormatException();
      if (mounted)
        await editMemory(context, widget.id,
            fileName: file.name, initial: text);
    } catch (_) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Выберите текстовый файл TXT или MD в UTF-8 до 8 000 символов.')));
    }
  }

  Future<void> _addChat(Project p) async {
    final chat = await showModalBottomSheet<Chat>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (context) {
          final items = store.chats.where((c) => c.projectId == null).toList();
          return SafeArea(
              child: ListView(shrinkWrap: true, children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text('Добавить чат без проекта',
                    style: Theme.of(context).textTheme.titleLarge)),
            if (items.isEmpty)
              const Padding(
                  padding: EdgeInsets.all(20),
                  child: Text(
                      'Свободных чатов пока нет. Создайте новый чат в проекте.')),
            for (final chat in items)
              ListTile(
                  title: Text(chat.title),
                  leading: const Icon(Icons.chat_bubble_outline),
                  onTap: () => Navigator.pop(context, chat)),
          ]));
        });
    if (chat != null) await store.assign(chat, p.id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final project = store.project(widget.id);
        final notes =
            store.memories.where((e) => e.projectId == widget.id).toList();
        final used = notes
            .where((m) => m.enabled)
            .fold<int>(0, (n, m) => n + m.text.length);
        final shown = notes.where((m) =>
            _search.isEmpty ||
            m.text.toLowerCase().contains(_search) ||
            (m.fileName ?? '').toLowerCase().contains(_search));
        final chats =
            store.chats.where((c) => c.projectId == widget.id).toList();
        final theme = Theme.of(context);
        return Scaffold(
          appBar: AppBar(
              title: Text(project?.name ?? 'Личная память',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              actions: [
                if (project != null)
                  PopupMenuButton<String>(
                      tooltip: 'Действия с проектом',
                      itemBuilder: (_) => const [
                            PopupMenuItem(
                                value: 'edit', child: Text('Изменить проект')),
                            PopupMenuItem(
                                value: 'delete', child: Text('Удалить проект')),
                          ],
                      onSelected: (action) async {
                        if (action == 'edit') {
                          await editProject(context, project);
                          return;
                        }
                        if (await confirmRemoval(context, 'Удалить проект?',
                            'Инструкции, память и все файлы проекта будут удалены. Диалоги останутся в истории без проекта.')) {
                          await store.removeProject(project.id);
                          if (context.mounted) Navigator.pop(context);
                        }
                      })
              ]),
          body: SafeArea(
              child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
                  children: [
                if (project != null) ...[
                  Card(
                      child: ListTile(
                          title: const Text('Инструкции'),
                          subtitle: Text(
                              project.instructions.isEmpty
                                  ? 'Задать правила для чатов проекта'
                                  : project.instructions,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => editProject(context, project))),
                  const SizedBox(height: 16),
                  SegmentedButton<int>(
                      style: const ButtonStyle(
                          padding: WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 4))),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                            value: 0, label: FittedBox(child: Text('Чаты'))),
                        ButtonSegment(
                            value: 1, label: FittedBox(child: Text('Файлы'))),
                        ButtonSegment(
                            value: 2, label: FittedBox(child: Text('Память')))
                      ],
                      selected: {_tab},
                      onSelectionChanged: (v) => setState(() {
                            _tab = v.single;
                            _search = '';
                          })),
                  const SizedBox(height: 16),
                ],
                if (project != null && _tab == 1)
                  ProjectFiles(project.id)
                else if (project != null && _tab == 0) ...[
                  FilledButton.icon(
                      icon: const Icon(Icons.add_comment_outlined),
                      label: const Text('Новый чат в проекте'),
                      onPressed: () => Navigator.pop<ProjectTarget>(
                          context, (chat: null, projectId: project.id))),
                  TextButton.icon(
                      icon: const Icon(Icons.add_link),
                      label: const Text('Добавить из истории'),
                      onPressed: () => _addChat(project)),
                  const SizedBox(height: 10),
                  for (final chat in chats)
                    Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                            leading: Icon(Icons.chat_bubble_outline,
                                color: theme.colorScheme.primary),
                            title: Text(chat.title,
                                maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text('${chat.messageCount} сообщ.'),
                            onTap: () => Navigator.pop<ProjectTarget>(
                                context, (chat: chat, projectId: project.id)),
                            trailing: IconButton(
                                tooltip: 'Выбрать проект',
                                icon:
                                    const Icon(Icons.drive_file_move_outlined),
                                onPressed: () =>
                                    chooseChatProject(context, chat)))),
                ] else ...[
                  Text(
                      project == null
                          ? 'Для чатов без проекта'
                          : 'Только для этого проекта',
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 6),
                  Text(
                      'С каждым запросом модель получает включённые записи. Это расходует токены. Отключение не удаляет уже отправленные данные.',
                      style:
                          theme.textTheme.bodyMedium?.copyWith(height: 1.45)),
                  const SizedBox(height: 12),
                  Text('Включено $used из 16 000 символов',
                      style: theme.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                      value: used / 16000,
                      borderRadius: BorderRadius.circular(4)),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Добавить запись'),
                      onPressed: () => editMemory(context, widget.id)),
                  TextButton.icon(
                      icon: const Icon(Icons.attach_file),
                      label: const Text('Загрузить TXT или MD'),
                      onPressed: _import),
                  const SizedBox(height: 10),
                  if (notes.length > 1 || _search.isNotEmpty) ...[
                    TextField(
                        decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'Поиск в памяти',
                            isDense: true),
                        onChanged: (v) =>
                            setState(() => _search = v.trim().toLowerCase())),
                    const SizedBox(height: 12),
                    if (shown.isEmpty) const Text('Ничего не найдено'),
                  ],
                  for (final e in shown)
                    Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(e.fileName ?? e.text,
                              maxLines: 3, overflow: TextOverflow.ellipsis),
                          subtitle: Text(
                              e.enabled ? 'Включено' : 'Только на устройстве'),
                          onTap: () => editMemory(context, widget.id, entry: e),
                          trailing: Switch(
                              value: e.enabled,
                              onChanged: (value) => saveMemory(
                                  context, e.update(enabled: value))),
                        )),
                ],
              ])),
        );
      });
}
