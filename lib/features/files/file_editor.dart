import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:gentech_core/gentech_core.dart';

import '../../app_state.dart';
import '../projects/project_editors.dart';
import 'project_table.dart';

extension FileKindLabel on ProjectFileKind {
  String get label => switch (this) {
        ProjectFileKind.document => 'Документ',
        ProjectFileKind.code => 'Код',
        ProjectFileKind.table => 'Таблица',
      };
  IconData get icon => switch (this) {
        ProjectFileKind.document => Icons.article_outlined,
        ProjectFileKind.code => Icons.code_rounded,
        ProjectFileKind.table => Icons.grid_on_outlined,
      };
}

Future<void> openProjectFile(BuildContext context, ProjectFile file) async {
  final saved = await Navigator.push<bool>(
      context, MaterialPageRoute(builder: (_) => FileEditor(file)));
  if (saved == true && context.mounted) {
    final name = store.project(file.projectId)?.name;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Сохранено в «$name» → Файлы')));
  }
}

class FileEditor extends StatefulWidget {
  final ProjectFile file;
  const FileEditor(this.file, {super.key});
  @override
  State<FileEditor> createState() => _FileEditorState();
}

class _FileEditorState extends State<FileEditor> {
  ProjectFile get file => widget.file;
  ProjectFileKind get kind => file.kind;
  late final _name = TextEditingController(text: file.title);
  late final _body = TextEditingController(text: file.body);
  late final _cells = file.cells;
  late bool _editing = file.updatedMs == 0;
  bool _dirty = false, _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _body.dispose();
    super.dispose();
  }

  void _changed() {
    if (!_dirty || kind == ProjectFileKind.table) setState(() => _dirty = true);
  }

  ProjectFile get _draft => ProjectFile(
      file.id,
      file.projectId,
      kind,
      _name.text.trim(),
      kind == ProjectFileKind.table ? jsonEncode(_cells) : _body.text,
      DateTime.now().millisecondsSinceEpoch);

  void _notice(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    final item = _draft;
    if (item.title.isEmpty || item.title.characters.length > 80) {
      _notice('Введите название до 80 символов.');
      return;
    }
    if (item.body.length > ProjectFile.maxSize || item.body.trim().isEmpty) {
      _notice('Добавьте содержимое. Максимальный размер — 100 000 символов.');
      return;
    }
    setState(() => _busy = true);
    final ok = await store.putFile(item);
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
      _notice('Не удалось записать файл. Повторите сохранение.');
    }
  }

  Future<void> _action(String action) async {
    final item = _draft;
    switch (action) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: item.text));
        if (mounted) _notice('Скопировано');
        return;
      case 'memory':
        if (item.text.length > 8000) {
          _notice(
              'В память помещается до 8 000 символов. Скопируйте нужный фрагмент.');
          return;
        }
        await editMemory(context, item.projectId,
            fileName: item.filename, initial: item.text);
        return;
      case 'export':
        try {
          final bytes = utf8.encode(item.exportText);
          final path = await FilePicker.platform.saveFile(
              fileName: item.filename,
              bytes: bytes,
              dialogTitle: 'Сохранить копию');
          if (path == null || path.isEmpty) return;
          if (!Platform.isAndroid && !Platform.isIOS)
            await File(path).writeAsBytes(bytes);
          if (mounted) _notice('Копия сохранена');
        } catch (_) {
          if (mounted)
            _notice('Не удалось сохранить копию. Выберите другую папку.');
        }
        return;
      case 'delete':
        if (!await confirmRemoval(context, 'Удалить файл?',
            'Копии в памяти, переписка и выгруженные файлы сохранятся.'))
          return;
        await store.removeFile(item.id);
        if (mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCode = kind == ProjectFileKind.code;
    final style = isCode
        ? const TextStyle(
            fontFamily: 'JetBrains Mono', fontSize: 14, height: 1.55)
        : theme.textTheme.bodyLarge?.copyWith(height: 1.55);
    return PopScope<bool>(
        canPop: !_dirty && !_busy,
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop || _busy || !_dirty) return;
          final discard = await confirmRemoval(context, 'Выйти без сохранения?',
              'Изменения в редакторе будут потеряны.',
              action: 'Выйти');
          if (discard && context.mounted) Navigator.pop(context);
        },
        child: Scaffold(
          appBar: AppBar(title: Text(kind.label), actions: [
            if (_editing)
              TextButton(
                  onPressed: _busy ? null : _save,
                  child: const Text('Сохранить'))
            else ...[
              IconButton(
                  tooltip: 'Изменить файл',
                  onPressed: () => setState(() => _editing = true),
                  icon: const Icon(Icons.edit_outlined)),
              PopupMenuButton<String>(
                  tooltip: 'Действия с файлом',
                  onSelected: _action,
                  itemBuilder: (_) => const [
                        PopupMenuItem(
                            value: 'export',
                            child: Text('Сохранить на устройство')),
                        PopupMenuItem(
                            value: 'copy', child: Text('Копировать текст')),
                        PopupMenuItem(
                            value: 'memory',
                            child: Text('Создать запись в памяти')),
                        PopupMenuItem(
                            value: 'delete', child: Text('Удалить файл')),
                      ]),
            ]
          ]),
          body: SafeArea(
              child: AbsorbPointer(
                  absorbing: _busy,
                  child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                      children: [
                        Row(children: [
                          Icon(kind.icon,
                              size: 18, color: theme.colorScheme.primary),
                          const SizedBox(width: 8),
                          Expanded(
                              child: Text(
                                  store.project(file.projectId)?.name ?? '',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge))
                        ]),
                        const SizedBox(height: 18),
                        if (_editing)
                          TextField(
                              controller: _name,
                              onChanged: (_) => _changed(),
                              maxLength: 80,
                              decoration: InputDecoration(
                                  labelText: 'Название',
                                  counterText: '',
                                  hintText: isCode
                                      ? 'Например, main.dart'
                                      : 'Название файла'))
                        else
                          Text(file.title,
                              style: theme.textTheme.headlineSmall),
                        const SizedBox(height: 16),
                        if (kind == ProjectFileKind.table)
                          ProjectTable(_cells,
                              onChanged: _editing ? _changed : null)
                        else if (_editing)
                          TextField(
                              controller: _body,
                              minLines: 10,
                              maxLines: null,
                              style: style,
                              keyboardType: TextInputType.multiline,
                              autocorrect: !isCode,
                              enableSuggestions: !isCode,
                              smartQuotesType: SmartQuotesType.disabled,
                              smartDashesType: SmartDashesType.disabled,
                              onChanged: (_) => _changed(),
                              decoration: InputDecoration(
                                  hintText: isCode
                                      ? 'Вставьте или напишите код'
                                      : 'Введите текст или Markdown'))
                        else if (isCode)
                          Card(
                              child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child:
                                      SelectableText(file.body, style: style)))
                        else
                          MarkdownBody(
                              data: file.body,
                              selectable: true,
                              softLineBreak: true,
                              imageBuilder: (_, title, alt) =>
                                  Text(alt ?? title ?? 'Изображение')),
                      ]))),
        ));
  }
}
