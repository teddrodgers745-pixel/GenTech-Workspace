// Copyright (c) 2026 Minkail. All rights reserved.

import 'chat_message.dart';
import '../core/models/message_part.dart';

class Chat {
  final String id;
  String title;
  DateTime updatedAt;
  final DateTime createdAt;
  final List<ChatMessage> messages;

  /// Суммарная стоимость генераций в этом чате (в рублях).
  /// Прибавляется при завершении генерации ответа, сохраняется вместе с чатом.
  double totalCost;

  Chat({
    required this.id,
    this.title = 'Новый чат',
    DateTime? updatedAt,
    DateTime? createdAt,
    List<ChatMessage>? messages,
    this.totalCost = 0,
  })  : updatedAt = updatedAt ?? DateTime.now(),
        createdAt = createdAt ?? DateTime.now(),
        messages = messages ?? [];

  /// Count completed turns individually, excluding tools and pending placeholders.
  int get messageCount => messages
      .where((m) =>
          m.role == 'user' ||
          (m.role == 'assistant' &&
              m.errorCode.isEmpty &&
              (m.content.isNotEmpty ||
                  m.reasoning.isNotEmpty ||
                  m.parts.any((p) =>
                      p is VideoPart ||
                      p is ImagePart ||
                      (p is TextPart && p.text.isNotEmpty)))))
      .length;

  int get totalTokens => messages
      .expand((m) => m.parts)
      .whereType<TextPart>()
      .fold(0, (sum, p) => sum + (p.cost?.totalTokens ?? 0));

  bool get hasPrice =>
      totalCost > 0 ||
      messages.any((m) =>
          m.parts.whereType<TextPart>().any((p) => p.cost?.priceKnown == true));

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'updatedAt': updatedAt.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'totalCost': totalCost,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory Chat.fromJson(Map<String, dynamic> j) => Chat(
        id: j['id'] as String,
        title: (j['title'] as String?) ?? 'Новый чат',
        updatedAt: DateTime.tryParse((j['updatedAt'] as String?) ?? '') ??
            DateTime.now(),
        createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ??
            DateTime.now(),
        totalCost: (j['totalCost'] as num?)?.toDouble() ?? 0,
        messages: ((j['messages'] as List?) ?? [])
            .map((e) =>
                ChatMessage.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}
