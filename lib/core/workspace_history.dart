import 'dart:convert';
import 'dart:io';
import 'package:gentech_core/gentech_core.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat.dart';
import 'chat_history.dart';

/// The old document and all recovery slots stay intact until the owner
/// explicitly removes app data. A failed migration can safely be retried.
abstract final class WorkspaceHistory {
  static const marker = 'gentech_history_sqlite_v1';

  static Future<WorkspaceDatabase> database() async {
    final path = (await getApplicationSupportDirectory()).path;
    final file = File('$path/gentech.sqlite');
    return WorkspaceDatabase.file(file);
  }

  static ChatRecord encode(Chat chat, {String? id}) {
    final header = chat.toJson();
    final messages = header.remove('messages') as List;
    header['id'] = id ?? chat.id;
    return ChatRecord(
        id ?? chat.id, jsonEncode(header), messages.map(jsonEncode),
        projectId: chat.projectId);
  }

  static Chat decode(ChatRecord record) {
    final header = jsonDecode(record.header) as Map<String, dynamic>;
    if (header['id'] != record.id)
      throw const FormatException('Chat ID mismatch');
    header['messages'] = record.messages.map(jsonDecode).toList();
    return Chat.fromJson(header)..projectId = record.projectId;
  }

  static WorkspaceData importLegacy(SharedPreferences prefs) {
    final snapshot = ChatHistory.read(prefs);
    final used = <String>{};
    final rows = <ChatRecord>[];
    var recovering = snapshot.history.recovering;
    final originals = snapshot.chats.map((c) => c.id).toSet();
    for (final chat in snapshot.chats) {
      var id = chat.id;
      if (id.trim().isEmpty || used.contains(id)) {
        recovering = true;
        id = 'recovered-${rows.length}';
        while (used.contains(id) || originals.contains(id)) {
          id = '${id}_';
        }
      }
      used.add(id);
      rows.add(encode(chat, id: id));
    }
    final current = prefs.get('currentChat');
    return WorkspaceData(
        chats: rows,
        current: current is String && used.contains(current) ? current : null,
        recovering: recovering);
  }
}
