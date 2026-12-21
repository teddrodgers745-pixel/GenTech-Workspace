import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_core/gentech_core.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/files/answer_files.dart';
import 'package:gentech_workspace/features/projects/projects_screen.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/theme.dart';
import 'package:gentech_workspace/widgets/message_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

const sample = '''План

```python
if a < 3:
    print("A&B")
```

| Этап | Цена |
| ---- | ---- |
| Дизайн | 500 |
''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Full answer, literal code and table stay separate', () {
    final chunks = answerFiles(sample).toList();
    expect(chunks.map((d) => d.kind), ProjectFileKind.values);
    expect(chunks.first.body, sample);
    expect(chunks[1].title, 'code-1.py');
    expect(chunks[1].body, 'if a < 3:\n    print("A&B")\n');
    expect(jsonDecode(chunks.last.body), [
      ['Этап', 'Цена'],
      ['Дизайн', '500']
    ]);
    expect(answerFiles('a' * 100001), isEmpty);
  });

  test('CSV quotes multiline cells, protects formulas and preserves source',
      () {
    final cells = [
      ['"a",b', 'a\nb'],
      [' =1+1', '-15.5']
    ];
    final f = ProjectFile('id', 'project', ProjectFileKind.table, '../test.csv',
        jsonEncode(cells), 1);
    expect(f.filename, isNot(contains('/')));
    expect(
        f.exportText, "\uFEFF\"\"\"a\"\",b\",\"a\nb\"\r\n\"' =1+1\",\"-15.5\"");
    expect(f.cells, cells);
    expect(
        () => const ProjectFile(
                'id', 'p', ProjectFileKind.table, 'x', '[["a"],[]]', 1)
            .cells,
        throwsFormatException);
  });

  test(
      'Upgrade 0.3.7 on disk, keep history and scope, reopen and delete project',
      () async {
    final folder = await Directory.systemTemp.createTemp('gt038');
    addTearDown(() => folder.delete(recursive: true));
    final path = File('${folder.path}/history.sqlite');
    var db = WorkspaceDatabase.file(path);
    final legacy = ChatStore();
    await legacy.load(database: db);
    await legacy.putProject(const Project('p', 'Проект'));
    await legacy.putMemory(
        const MemoryEntry('m', 'Заметка', projectId: 'p', enabled: true));
    legacy.startNew(projectId: 'p');
    final chat = legacy.createChat();
    chat.messages.add(ChatMessage(id: 'a', role: 'assistant', content: sample));
    await legacy.save();
    // Reproduce the exact previous schema and user_version on disk.
    await db.customStatement('DROP TABLE project_files');
    await db.customStatement('PRAGMA user_version=1');
    await db.close();
    db = WorkspaceDatabase.file(path);
    final next = ChatStore();
    await next.load(database: db);
    expect(next.files, isEmpty);
    expect(next.current!.messages.single.content, sample);
    expect(next.current!.projectId, 'p');
    expect(next.memories.single.enabled, isTrue);
    await next.putProject(const Project('q', 'Другой'));
    const f = ProjectFile(
        'id', 'p', ProjectFileKind.document, 'Документ', 'Приватный текст', 1);
    expect(await next.putFile(f), isTrue);
    expect(
        await next.putFile(const ProjectFile(
            'id2', 'q', ProjectFileKind.code, 'app.dart', 'main(){}', 2)),
        isTrue);
    expect(next.contextFor(next.current!).reference,
        isNot(contains('Приватный текст')));
    await db.close();
    db = WorkspaceDatabase.file(path);
    addTearDown(db.close);
    final saved = ChatStore();
    await saved.load(database: db);
    expect(saved.files.last.body, f.body);
    expect(saved.files.first.title, 'app.dart');
    await saved.removeProject('p');
    await saved.load();
    expect(saved.files.single.projectId, 'q');
    expect(saved.current!.projectId, isNull);
    expect(saved.current!.messages.single.content, sample);
    expect(saved.memories, isEmpty);
    await saved.removeFile('id2');
    await saved.load();
    expect(saved.files, isEmpty);
  });

  test('Failed file write rolls back and keeps last saved version', () async {
    final db = WorkspaceDatabase.memory();
    addTearDown(db.close);
    await db.open(() => WorkspaceData(chats: []));
    WorkspaceData data(String body) => WorkspaceData(
        chats: [],
        projects: [const Project('a', 'A')],
        files: [ProjectFile('f', 'a', ProjectFileKind.table, 'Grid', body, 1)]);
    await db.save(data('[["x"]]'));
    await expectLater(db.save(data('[]')), throwsFormatException);
    expect(
        (await db.open(() => throw StateError('unexpected import')))
            .files
            .single
            .cells
            .first
            .single,
        'x');
    await db.save(data('[["y"]]'));
    expect(
        (await db.open(() => throw StateError('unexpected import')))
            .files
            .single
            .cells
            .first
            .single,
        'y');
  });

  testWidgets(
      'Save answer as table, edit a cell and explicitly copy to memory at 320px',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final db = WorkspaceDatabase.memory();
    addTearDown(db.close);
    await store.load(database: db);
    await store.putProject(const Project('p', 'Книга'));
    store.startNew(projectId: 'p');
    final msg = ChatMessage(id: 'm', role: 'assistant', content: sample);
    store.createChat().messages.add(msg);
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await t.pumpWidget(MaterialApp(
        theme: buildTheme(settings.palette),
        home: Scaffold(
            body: SingleChildScrollView(
                child: MessageView(
                    message: msg, projectId: store.current!.projectId)))));
    await t.pumpAndSettle();
    await tap(find.byTooltip('Сохранить ответ'));
    await tap(find.text('Таблица 1'));
    await tap(find.text('500').last);
    await t.enterText(find.byType(TextFormField).last, '850');
    await tap(find.text('Готово'));
    await tap(find.text('Сохранить'));
    expect(store.files.single.cells.last.last, '850');
    expect(store.memories, isEmpty);
    expect(msg.content, sample);
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(settings.palette),
        home: const ProjectDetails(id: 'p')));
    await t.pumpAndSettle();
    await tap(find.text('Файлы'));
    await tap(find.text('Таблица 1'));
    await tap(find.byTooltip('Действия с файлом'));
    await tap(find.text('Создать запись в памяти'));
    await tap(find.text('Сохранить'));
    expect(store.memories.single.enabled, isFalse);
    expect(store.memories.single.text, contains('850'));
    expect(store.contextFor(store.current!).reference, isEmpty);
    expect(t.takeException(), isNull);
  });
}
