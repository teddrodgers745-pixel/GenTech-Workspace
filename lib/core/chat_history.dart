// Copyright (c) 2026 Minkail. All rights reserved.
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/chat.dart';

/// Legacy history. A malformed record must never truncate the rest of the list.
class ChatHistory {
  static const _primary = 'chats';
  static const _recovery = 'chats_recovery_v1';
  final String _key;
  final List<Object?> _unreadable = [];
  bool get recovering => _key != _primary || _unreadable.isNotEmpty;

  ChatHistory._(this._key);

  static ({ChatHistory history, List<Chat> chats}) _decode(
      String key, List<dynamic> rows) {
    final history = ChatHistory._(key);
    final chats = <Chat>[];
    for (final row in rows) {
      try {
        chats.add(Chat.fromJson(row as Map<String, dynamic>));
      } on TypeError {
        history._unreadable.add(row);
      } on FormatException {
        history._unreadable.add(row);
      }
    }
    return (history: history, chats: chats);
  }

  static ({ChatHistory history, List<Chat> chats}) read(
      SharedPreferences prefs) {
    // When the whole document is damaged, keep the original byte-for-byte.
    // Repeated damage must not overwrite an earlier recovery either.
    var key = _primary;
    var index = 0;
    while (prefs.containsKey(key)) {
      final raw = prefs.get(key);
      if (raw is String) {
        try {
          final rows = jsonDecode(raw);
          if (rows is List) return _decode(key, rows);
        } on FormatException {
          // Continue in the next recovery slot.
        }
      }
      index++;
      key = '${_recovery}_$index';
    }
    return _decode(key, []);
  }

  Future<bool> write(SharedPreferences prefs, List<Chat> items) {
    return prefs.setString(
        _key,
        jsonEncode([
          for (final item in items) item.toJson(),
          ..._unreadable,
        ]));
  }
}
