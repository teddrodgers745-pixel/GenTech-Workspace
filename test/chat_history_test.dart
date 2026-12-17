import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('Broken middle record survives edits without hiding later media',
      () async {
    final malformed = {
      'id': 'broken',
      'messages': [
        {'id': 42, 'content': 'Сохранить'}
      ]
    };
    SharedPreferences.setMockInitialValues({
      'currentChat': 'media',
      'chats': jsonEncode([
        {'id': 'old', 'title': 'Текст', 'updatedAt': '2023-01-01'},
        malformed,
        {
          'id': 'media',
          'updatedAt': '2024-01-01',
          'totalCost': 1.25,
          'messages': [
            {
              'id': 'm1',
              'role': 'assistant',
              'parts': [
                {'type': 'image', 'localPath': 'image.png'},
                {'type': 'pending', 'jobId': 'job', 'progress': .3}
              ]
            }
          ]
        }
      ])
    });
    final first = ChatStore();
    await first.load();
    expect(first.recovering, isTrue);
    expect(first.chats.map((c) => c.id), ['media', 'old']);
    await first.rename(first.current!, 'Фото');
    final second = ChatStore();
    await second.load();
    expect(second.current!.title, 'Фото');
    expect(second.current!.totalCost, 1.25);
    final parts = second.current!.messages.single.toJson()['parts'] as List;
    expect(parts.first['localPath'], 'image.png');
    expect(parts.last['jobId'], 'job');
    await second.delete(second.chats.last);
    final prefs = await SharedPreferences.getInstance();
    final rows = jsonDecode(prefs.getString('chats')!) as List;
    expect(rows, hasLength(2));
    expect(rows.last, malformed);
  });

  test('Truncated JSON remains untouched across new conversations and restarts',
      () async {
    const broken = '[{"id":"cut';
    SharedPreferences.setMockInitialValues({'chats': broken});
    final first = ChatStore();
    await first.load();
    expect(first.recovering, isTrue);
    final chat = first.createChat();
    await first.save();
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final second = ChatStore();
    await second.load();
    expect(second.current!.id, chat.id);
    expect(second.recovering, isTrue);
    expect(prefs.getString('chats'), broken);
    await prefs.setString('chats_recovery_v1_1', 'truncated');
    await second.load();
    expect(second.chats, isEmpty);
    second.createChat();
    await second.save();
    expect(prefs.getString('chats_recovery_v1_1'), 'truncated');
    expect(prefs.getString('chats'), broken);
  });
}
