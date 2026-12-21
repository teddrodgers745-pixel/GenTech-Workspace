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
  bool _partial = false;
  bool get recovering => _key != _primary || _unreadable.isNotEmpty || _partial;

  // Check original shapes before decoders supply defaults or skip an unknown part.
  static bool _hasUnsupportedData(Map<String, dynamic> row) {
    final messages = row['messages'];
    if (messages is! List) return messages != null;
    for (final m in messages) {
      if (m is! Map) return true;
      final parts = m['parts'];
      if (parts == null) continue;
      if (parts is! List) return true;
      for (final part in parts) {
        if (part is! Map ||
            !const {'image', 'video', 'error', 'pending', 'text'}
                .contains(part['type'])) {
          return true;
        }
      }
    }
    return false;
  }

  ChatHistory._(this._key);

  static ({ChatHistory history, List<Chat> chats}) _decode(
      String key, List<dynamic> rows) {
    final history = ChatHistory._(key);
    final chats = <Chat>[];
    for (final row in rows) {
      try {
        final raw = row as Map<String, dynamic>;
        if (_hasUnsupportedData(raw)) history._partial = true;
        chats.add(Chat.fromJson(raw));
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
