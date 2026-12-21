import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_core/gentech_core.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/core/workspace_history.dart';
import 'package:gentech_workspace/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Disk import survives restart and never revives a deleted chat',
      () async {
    final folder = await Directory.systemTemp.createTemp('workspace-test');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/history.sqlite');
    final raw = jsonEncode([
      {
        'id': 'chat',
        'title': 'Чат',
        'searchEnabled': true,
        'totalCost': 1.1234,
        'selectedModel': {
          'connectionId': 'global',
          'modelId': 'o3',
          'presetId': ''
        },
        'messages': [
          {
            'role': 'assistant',
            'id': 'm1',
            'parts': [
              {'type': 'video', 'localPath': 'video.mp4'},
              {'type': 'pending', 'jobId': 'job', 'progress': .2}
            ]
          }
        ]
      },
      {'id': 45},
      {'id': 'second'},
      {'id': 'second'},
    ]);
    SharedPreferences.setMockInitialValues(
        {'chats': raw, 'currentChat': 'chat'});
    final prefs = await SharedPreferences.getInstance();
    var db = WorkspaceDatabase.file(file);
    final first = ChatStore();
    await first.load(database: db);
    expect(first.recovering, isTrue);
    expect(first.chats.map((c) => c.id).toSet(), hasLength(3));
    expect(first.current!.totalCost, 1.1234);
    expect(first.current!.selectedModel?.modelId, 'o3');
    expect(first.current!.searchEnabled, isTrue);
    expect(first.current!.messages.single.toJson()['parts'][1]['jobId'], 'job');
    await first.delete(first.current!);
    expect(first.unsaved.value, isFalse);
    await db.close();
    db = WorkspaceDatabase.file(file);
    addTearDown(db.close);
    final next = ChatStore();
    await next.load(database: db);
    expect(next.recovering, isTrue);
    expect(next.current, isNull);
    expect(next.chats, hasLength(2));
    expect(prefs.getString('chats'), raw);
    expect(prefs.getString('currentChat'), 'chat');
    expect(prefs.getBool(WorkspaceHistory.marker), isTrue);
  });

  test('Recovery slot imports without touching an unreadable primary',
      () async {
    SharedPreferences.setMockInitialValues(
        {'chats': '[malformed', 'chats_recovery_v1_1': '[{"id":"ok"}]'});
    final db = WorkspaceDatabase.memory();
    addTearDown(db.close);
    final s = ChatStore();
    await s.load(database: db);
    expect(s.chats.single.id, 'ok');
    expect(s.recovering, isTrue);
    expect((await SharedPreferences.getInstance()).getString('chats'),
        '[malformed');
  });

  test(
      'Interrupted import rolls back, missing migrated database cannot overwrite history',
      () async {
    final db = WorkspaceDatabase.memory();
    addTearDown(db.close);
    await expectLater(
        db.open(() => WorkspaceData(chats: [
              ChatRecord('a', '{}', ['one'])
            ], current: 'missing')),
        throwsA(anything));
    expect(await db.customSelect('SELECT * FROM chats').get(), isEmpty);
    await expectLater(
        db.open(() => throw StateError('unreachable'), alreadyMigrated: true),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('Missing workspace'))));
    final retry = await db.open(() => WorkspaceData(chats: [
          ChatRecord('a', '{}', ['two'])
        ]));
    expect(retry.chats.single.messages, ['two']);
  });

  test(
      'Projects, manual memories and message changes persist without scope leakage',
      () async {
    final db = WorkspaceDatabase.memory();
    addTearDown(db.close);
    final s = ChatStore();
    await s.load(database: db);
    await s.putProject(
        const Project('a', 'Работа', instructions: 'Ссылайся на данные'));
    await s.putProject(const Project('b', 'Книга'));
    await s.putMemory(
        const MemoryEntry('1', 'private', projectId: 'a', enabled: true));
    await s.putMemory(const MemoryEntry('2', 'general', enabled: true));
    await s.putMemory(const MemoryEntry('3', 'disabled', projectId: 'a'));
    s.startNew(projectId: 'a');
    final chat = s.createChat();
    chat.messages
        .add(ChatMessage(id: 'a', role: 'assistant', content: 'Ответ'));
    final saves = [s.save()];
    chat.messages.first.content = 'Исправление';
    saves.add(s.save());
    await Future.wait(saves);
    await s.load();
    expect(s.current!.messages.single.content, 'Исправление');
    final context = s.contextFor(s.current!);
    expect(context.instructions, 'Ссылайся на данные');
    expect(context.reference, contains('private'));
    expect(context.reference, isNot(contains('general')));
    expect(context.reference, isNot(contains('disabled')));
    expect(context.prefix('root').first['content'], isNot(contains('private')));
    expect(context.prefix('root').last['role'], 'user');
    await s.assign(s.current!, 'b');
    expect(s.contextFor(s.current!).reference, isEmpty);
    await s.removeProject('a');
    await s.removeProject('b');
    await s.load();
    expect(s.memories.single.text, 'general');
    expect(s.current!.projectId, isNull);
    expect(s.contextFor(s.current!).reference, contains('general'));
    await s.forget('2');
    await s.load();
    expect(s.memories, isEmpty);
  });

  test('A failed save can be retried without advancing the snapshot', () async {
    final db = WorkspaceDatabase.memory();
    addTearDown(db.close);
    final s = ChatStore();
    await s.load(database: db);
    final c = s.createChat()..projectId = 'missing';
    await s.save();
    expect(s.unsaved.value, isTrue);
    c.projectId = null;
    await s.save();
    expect(s.unsaved.value, isFalse);
    await s.load();
    expect(s.current?.id, c.id);
  });
}
