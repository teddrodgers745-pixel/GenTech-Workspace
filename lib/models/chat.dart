// Copyright (c) 2026 Minkail. All rights reserved.

import 'chat_message.dart';
import '../core/models/message_part.dart';

/// Only references are stored in chat history. Credentials stay in the vault.
typedef ChatModel = ({String modelId, String presetId, String connectionId});

ChatModel? _readModel(Object? raw) {
  if (raw is! Map) return null;
  final model = raw['modelId'];
  final preset = raw['presetId'];
  final connection = raw['connectionId'];
  if (model is! String ||
      model.trim().isEmpty ||
      preset is! String ||
      connection is! String ||
      connection.isEmpty) return null;
  return (modelId: model.trim(), presetId: preset, connectionId: connection);
}

class Chat {
  final String id;
  String title;
  ChatModel? selectedModel;
  final Set<String> mcpServerIds;
  DateTime updatedAt;
  final DateTime createdAt;
  final List<ChatMessage> messages;

  /// Суммарная стоимость генераций в этом чате (в рублях).
  /// Прибавляется при завершении генерации ответа, сохраняется вместе с чатом.
  double totalCost;

  Chat({
    required this.id,
    this.selectedModel,
    Set<String>? mcpServerIds,
    this.title = 'Новый чат',
    DateTime? updatedAt,
    DateTime? createdAt,
    List<ChatMessage>? messages,
    this.totalCost = 0,
  })  : mcpServerIds = {...?mcpServerIds},
        updatedAt = updatedAt ?? DateTime.now(),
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
        if (mcpServerIds.isNotEmpty) 'mcpServerIds': mcpServerIds.toList(),
        if (selectedModel case final model?)
          'selectedModel': {
            'modelId': model.modelId,
            'presetId': model.presetId,
            'connectionId': model.connectionId,
          },
        'updatedAt': updatedAt.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'totalCost': totalCost,
        'messages': messages.map((m) => m.toJson()).toList(),
      };

  factory Chat.fromJson(Map<String, dynamic> j) => Chat(
        id: j['id'] as String,
        mcpServerIds: switch (j['mcpServerIds']) {
          final List ids =>
            ids.whereType<String>().where((s) => s.isNotEmpty).toSet(),
          _ => null,
        },
        selectedModel: _readModel(j['selectedModel']),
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
