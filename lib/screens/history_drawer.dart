// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../core/chat_export.dart';

import '../app_state.dart';
import '../features/projects/projects_screen.dart';
import '../models.dart';
import '../ui/screens/tools_screen.dart';
import '../features/workspace/workspace_links.dart';
import '../core/utils/currency_format.dart';
import '../features/gallery/artifacts_gallery_screen.dart';

class HistoryDrawer extends StatelessWidget {
  /// Ограничение только для текстового потока и подготовки запроса.
  final bool enabled;

  final ValueChanged<Chat?> onChat;
  final ValueChanged<String> onProjectChat;

  const HistoryDrawer(
      {super.key,
      required this.enabled,
      required this.onChat,
      required this.onProjectChat});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      child: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge(<Listenable>[store, settings]),
          builder: (context, _) {
            final p = settings.palette;
            final links = WorkspaceLinks.maybeOf(context);
            Widget section(IconData icon, String label, VoidCallback? action) {
              return ListTile(
                minTileHeight: 56,
                leading: Icon(icon,
                    size: 26, color: action == null ? p.muted : p.accent),
                title: Text(label,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w600)),
                enabled: action != null,
                onTap: action,
              );
            }

            final sections = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (links != null)
                  section(Icons.home_outlined, 'Главная', () {
                    Navigator.pop(context);
                    links.openHome();
                  }),
                section(
                    Icons.add_comment_outlined,
                    'Новый чат',
                    enabled
                        ? () {
                            Navigator.pop(context);
                            onChat(null);
                          }
                        : null),
                section(
                    Icons.folder_outlined,
                    'Проекты',
                    enabled
                        ? () async {
                            final nav = Navigator.of(context);
                            nav.pop();
                            final result = await nav.push<ProjectTarget>(
                              MaterialPageRoute(
                                  builder: (_) => const ProjectsScreen()),
                            );
                            if (result == null || !nav.mounted) return;
                            if (result.chat != null) {
                              onChat(result.chat);
                            } else {
                              onProjectChat(result.projectId);
                            }
                          }
                        : null),
                section(Icons.photo_library_outlined, 'Галерея', () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  if (links != null) {
                    links.openGallery();
                    return;
                  }
                  nav.push(MaterialPageRoute<void>(
                    builder: (_) => const ArtifactsGalleryScreen(),
                  ));
                }),
                section(Icons.build_outlined, 'Инструменты', () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  nav.push(MaterialPageRoute<void>(
                    builder: (_) => const ToolsScreen(),
                  ));
                }),
                const Divider(height: 1),
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 14, 16, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Чаты',
                        style: TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w700)),
                  ),
                ),
              ],
            );
            return ChatHistoryList(
              header: sections,
              enabled: enabled,
              compact: true,
              onOpen: (chat) {
                Navigator.pop(context);
                onChat(chat);
              },
            );
          },
        ),
      ),
    );
  }
}

class ChatHistoryList extends StatefulWidget {
  const ChatHistoryList({
    super.key,
    required this.onOpen,
    this.enabled = true,
    this.compact = false,
    this.header,
  });

  final ValueChanged<Chat> onOpen;
  final bool enabled;
  final bool compact;
  final Widget? header;

  @override
  State<ChatHistoryList> createState() => _ChatHistoryListState();
}

enum _Action { rename, project, export, delete }

class _ChatHistoryListState extends State<ChatHistoryList> {
  String _query = '';
  String _fmt(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}';
  }

  Future<bool> _confirmDelete(BuildContext context, String title) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить чат?'),
        content: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _edit(Chat chat, _Action action) async {
    if (!widget.enabled) return;
    if (action == _Action.export) {
      try {
        await Share.shareXFiles([
          XFile.fromData(utf8.encode(exportChatText(chat)), mimeType: 'text/plain'),
        ], fileNameOverrides: ['GenTech-${chat.createdAt.millisecondsSinceEpoch}.txt']);
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Не удалось экспортировать чат')));
      }
      return;
    }
    if (action == _Action.project) {
      await chooseChatProject(context, chat);
      return;
    }
    if (action == _Action.delete) {
      if (await _confirmDelete(context, chat.title) &&
          mounted &&
          widget.enabled) {
        await store.delete(chat);
      }
      return;
    }
    var title = chat.title;
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Название чата'),
        content: TextFormField(
          initialValue: title,
          autofocus: true,
          onChanged: (value) => title = value,
          onFieldSubmitted: (value) => Navigator.pop(ctx, value),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, title),
              child: const Text('Сохранить')),
        ],
      ),
    );
    if (mounted && result != null) await store.rename(chat, result);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([settings, store]),
        builder: (context, _) {
          final p = settings.palette;
          final chats = store.chats
              .where((c) => c.title.toLowerCase().contains(_query))
              .toList();
          final inset = widget.compact ? 10.0 : 16.0;
          final header = Column(mainAxisSize: MainAxisSize.min, children: [
            if (widget.header != null) widget.header!,
            if (store.chats.isNotEmpty)
              Padding(
                padding: EdgeInsets.fromLTRB(inset, 8, inset, 12),
                child: TextField(
                  decoration: const InputDecoration(
                    hintText: 'Поиск по названию',
                    prefixIcon: Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                  onChanged: (value) =>
                      setState(() => _query = value.trim().toLowerCase()),
                ),
              ),
          ]);
          final history = chats.isEmpty
              ? Center(
                  child: Text(store.chats.isEmpty
                      ? 'Пока нет диалогов'
                      : 'Диалоги не найдены'))
              : ListView.separated(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                      inset, 0, inset, widget.compact ? 12 : 88),
                  itemCount: chats.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final chat = chats[index];
                    final price = chat.hasPrice
                        ? '≈ ${CurrencyFormat.format(chat.totalCost, settings.currency)}'
                        : '—';
                    final tokens = chat.totalTokens;
                    final dateAndPrice = [
                      _fmt(chat.updatedAt),
                      if (settings.showCost) price,
                    ].join(' · ');
                    final usage = [
                      '${chat.messageCount} сообщ.',
                      '${tokens == 0 ? '—' : tokens} ток.',
                    ].join(' · ');
                    final details = [dateAndPrice, usage]
                        .join(widget.compact ? '\n' : ' · ');
                    return Dismissible(
                      key: ValueKey(chat.id),
                      direction: widget.enabled
                          ? DismissDirection.endToStart
                          : DismissDirection.none,
                      background: Container(
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: Icon(Icons.delete_outline, color: p.error),
                      ),
                      confirmDismiss: (_) async {
                        await _edit(chat, _Action.delete);
                        return false;
                      },
                      child: Card(
                        color: store.current == chat ? p.userBg : p.card,
                        child: ListTile(
                          contentPadding:
                              const EdgeInsets.only(left: 14, right: 2),
                          title: Text(chat.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                              store.project(chat.projectId) == null
                                  ? details
                                  : '${store.project(chat.projectId)!.name}\n$details',
                              style: TextStyle(color: p.muted, fontSize: 12)),
                          onTap:
                              widget.enabled ? () => widget.onOpen(chat) : null,
                          trailing: PopupMenuButton<_Action>(
                            tooltip: 'Действия с чатом',
                            enabled: widget.enabled,
                            onSelected: (action) => _edit(chat, action),
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                  value: _Action.rename,
                                  child: Text('Переименовать')),
                              PopupMenuItem(
                                  value: _Action.project,
                                  child: Text('Выбрать проект')),
                              PopupMenuItem(
                                  value: _Action.export,
                                  child: Text('Экспорт текста (.txt)')),
                              PopupMenuItem(
                                  value: _Action.delete,
                                  child: Text('Удалить')),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
          return LayoutBuilder(builder: (context, constraints) {
            // Keep the search field with the menu when height is limited.
            final largeText = MediaQuery.textScalerOf(context).scale(17) > 25;
            if (widget.header != null &&
                (constraints.maxHeight < 530 || largeText)) {
              return NestedScrollView(
                headerSliverBuilder: (_, __) =>
                    [SliverToBoxAdapter(child: header)],
                body: history,
              );
            }
            return Column(children: [header, Expanded(child: history)]);
          });
        },
      );
}
