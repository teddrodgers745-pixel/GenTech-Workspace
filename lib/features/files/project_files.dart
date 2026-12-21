import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:gentech_core/gentech_core.dart';

import '../../app_state.dart';
import '../projects/project_editors.dart';
import 'answer_files.dart';
import 'file_editor.dart';

Future<T?> _options<T>(BuildContext context, String title,
        List<Widget> Function(BuildContext) tiles) =>
    showModalBottomSheet<T>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (sheet) => SafeArea(
                child: ListView(shrinkWrap: true, children: [
              Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child:
                      Text(title, style: Theme.of(sheet).textTheme.titleLarge)),
              ...tiles(sheet),
            ])));

Future<void> saveAnswer(
    BuildContext context, String text, String? projectId) async {
  final scope = store.project(projectId);
  final drafts = answerFiles(text).toList();
  if (drafts.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Скопируйте нужный фрагмент. Один файл вмещает до 100 000 символов.')));
    return;
  }
  final choice = await _options<int>(
      context,
      'Сохранить ответ',
      (sheet) => [
            for (int i = 0; i < drafts.length; i++)
              ListTile(
                  leading: Icon(drafts[i].kind.icon),
                  title:
                      Text(i == 0 ? 'Весь ответ в документ' : drafts[i].title),
                  subtitle: Text(scope?.name ?? 'Выбрать проект',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: () => Navigator.pop(sheet, i)),
            if (text.length <= 8000)
              ListTile(
                  leading: const Icon(Icons.bookmark_border),
                  title: const Text('Добавить в память'),
                  subtitle: Text(scope?.name ?? 'Личная память'),
                  onTap: () => Navigator.pop(sheet, -1)),
          ]);
  if (choice == null || !context.mounted) return;
  if (choice == -1) {
    await editMemory(context, scope?.id, initial: text);
    return;
  }
  final project = scope ??
      await _options<Project>(
          context,
          'Выбрать проект',
          (sheet) => [
                for (final p in store.projects)
                  ListTile(
                      leading: const Icon(Icons.folder_outlined),
                      title: Text(p.name),
                      onTap: () => Navigator.pop(sheet, p)),
                ListTile(
                    leading: const Icon(Icons.create_new_folder_outlined),
                    title: const Text('Создать проект'),
                    onTap: () async {
                      final p = await editProject(sheet);
                      if (p != null && sheet.mounted) Navigator.pop(sheet, p);
                    })
              ]);
  if (project == null || !context.mounted) return;
  final d = drafts[choice];
  await openProjectFile(
      context, ProjectFile(newId(), project.id, d.kind, d.title, d.body, 0));
}

class ProjectFiles extends StatefulWidget {
  final String projectId;
  const ProjectFiles(this.projectId, {super.key});
  @override
  State<ProjectFiles> createState() => _ProjectFilesState();
}

class _ProjectFilesState extends State<ProjectFiles> {
  final _search = TextEditingController();
  String get _query => _search.text.trim().toLowerCase();
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final type = await _options<ProjectFileKind>(
        context,
        'Новый файл',
        (sheet) => [
              for (final kind in ProjectFileKind.values)
                ListTile(
                    leading: Icon(kind.icon),
                    title: Text(kind.label),
                    subtitle: Text(switch (kind) {
                      ProjectFileKind.document => 'Текст с разметкой Markdown',
                      ProjectFileKind.code => 'Исходный код без запуска',
                      ProjectFileKind.table => 'Ячейки и экспорт в CSV',
                    }),
                    onTap: () => Navigator.pop(sheet, kind))
            ]);
    if (type == null || !mounted) return;
    final body = type == ProjectFileKind.table
        ? jsonEncode([
            ['Название', 'Значение'],
            ['', '']
          ])
        : '';
    await openProjectFile(
        context, ProjectFile(newId(), widget.projectId, type, '', body, 0));
    if (mounted && _query.isNotEmpty) setState(_search.clear);
  }

  String _info(ProjectFile f) {
    final d = DateTime.fromMillisecondsSinceEpoch(f.updatedMs);
    final date =
        '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    return '${f.kind.label}  ·  $date';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final files =
        store.files.where((f) => f.projectId == widget.projectId).toList();
    final items = files.where((f) =>
        _query.isEmpty ||
        f.title.toLowerCase().contains(_query) ||
        f.text.toLowerCase().contains(_query));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilledButton.icon(
          icon: const Icon(Icons.note_add_outlined),
          label: const Text('Создать файл'),
          onPressed: _create),
      const SizedBox(height: 14),
      if (files.isEmpty)
        const Text(
            'Здесь будут документы, код и таблицы. Их можно создать с нуля или сохранить кнопкой закладки под ответом модели.')
      else ...[
        TextField(
            controller: _search,
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Поиск по файлам',
                isDense: true),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        if (items.isEmpty) const Text('Ничего не найдено'),
        for (final f in items)
          Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  leading: Icon(f.kind.icon, color: theme.colorScheme.primary),
                  title: Text(f.title,
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: Text(_info(f)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => openProjectFile(context, f))),
      ],
      const SizedBox(height: 12),
      Text(
          'Файлы хранятся на устройстве. Для работы с моделью создайте запись в памяти из меню файла.',
          style: theme.textTheme.bodySmall?.copyWith(height: 1.45)),
    ]);
  }
}
