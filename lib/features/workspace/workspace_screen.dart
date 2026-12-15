// Copyright (c) 2026 Minkail. All rights reserved.
import 'package:flutter/material.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../screens/chat_screen.dart';
import '../../screens/settings_screen.dart';
import '../../screens/quick_access_sheet.dart';
import '../../screens/presets_sheet.dart';
import 'console_home.dart';
import '../../ui/screens/mcp_screen.dart';
import '../../ui/screens/tools_screen.dart';
import '../gallery/artifacts_gallery_screen.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});
  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  int _index = 0;
  final _keys = List.generate(5, (_) => GlobalKey<NavigatorState>());
  final _chatKey = GlobalKey<ChatScreenState>();
  final _prompt = TextEditingController();
  final Set<int> _visited = {0};

  @override
  void dispose() {
    _prompt.dispose();
    super.dispose();
  }

  void _select(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() { _index = index; _visited.add(index); });
  }

  void _openChat(Chat? chat, {String draft = '', bool send = false}) {
    final existing = _chatKey.currentState;
    if (existing != null) {
      if (!existing.openFromWorkspace(chat, draft)) {
        _select(1);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Дождитесь завершения текущего ответа.')));
        return;
      }
      _keys[1].currentState?.popUntil((route) => route.settings.name == 'workspace-chat' || route.isFirst);
      _select(1);
      if (send) {
        _prompt.clear();
        _sendOnReady(draft);
      }
      return;
    }
    if (chat == null) { store.startNew(); } else { store.open(chat); }
    _select(1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _chatKey.currentState != null) return;
      _keys[1].currentState?.push(MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'workspace-chat'),
        builder: (_) => ChatScreen(key: _chatKey, initialDraft: draft),
      ));
      if (send) _sendOnReady(draft);
    });
    if (send) _prompt.clear();
  }

  void _sendOnReady(String draft) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _index != 1) return;
      _chatKey.currentState?.sendTextFromWorkspace(draft);
    });
  }

  void _openModels(BuildContext context, {bool showPresets = false}) {
    if (_chatKey.currentState?.workspaceBusy ?? false) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Дождитесь завершения текущего запроса.')));
      return;
    }
    if (showPresets) {
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const PresetsSheet(),
      );
      return;
    }
    if (settings.currentModelId.isEmpty) {
      _select(4);
      return;
    }
    showModalBottomSheet<void>(context: context, showDragHandle: true,
      builder: (_) => QuickAccessSheet(onTypeChanged: (_) {
        _chatKey.currentState?.refreshWorkspaceModel();
      }));
  }

  void _submitHome() {
    final draft = _prompt.text.trim();
    if (draft.isEmpty) return;
    _openChat(null, draft: draft, send: true);
  }

  void _showTabRoot(int index) {
    _select(index);
    if (index == 1 && (_chatKey.currentState?.workspaceBusy ?? false)) return;
    _keys[index].currentState?.popUntil((r) => r.isFirst);
  }

  void _openHomePage(Widget page) {
    _keys[0].currentState?.push(MaterialPageRoute<void>(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(index: _index, children: [
        for (var i = 0; i < _keys.length; i++)
          if (_visited.contains(i))
            TickerMode(enabled: i == _index, child: NavigatorPopHandler<Object?>(
              enabled: i == _index,
              onPopWithResult: (result) {
                if (i == 1 && (_chatKey.currentState?.workspaceBusy ?? false)) return;
                _keys[i].currentState?.maybePop(result);
              },
              child: Navigator(key: _keys[i], onGenerateRoute: (_) =>
                MaterialPageRoute<void>(builder: (_) => switch (i) {
                  0 => _home(),
                  1 => _ChatHistoryScreen(onChat: (chat) => _openChat(chat)),
                  2 => const ArtifactsGalleryScreen(),
                  3 => const McpScreen(),
                  _ => const SettingsScreen(),
                })),
            ))
          else const SizedBox.shrink(),
      ]),
      bottomNavigationBar: NavigationBarTheme(
        data: Theme.of(context).navigationBarTheme.copyWith(
          height: 68,
          backgroundColor: settings.palette.bg,
          indicatorShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: settings.palette.accent.withValues(alpha: .3)),
          ),
          iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? settings.palette.accent : settings.palette.muted,
          )),
          labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            color: states.contains(WidgetState.selected) ? settings.palette.accent : settings.palette.muted,
            fontSize: 10, fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700 : FontWeight.w500)),
        ),
        child: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          if (i == _index) { _showTabRoot(i); }
          else { _select(i); }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Главная'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Чаты'),
          NavigationDestination(icon: Icon(Icons.photo_library_outlined), label: 'Галерея'),
          NavigationDestination(icon: Icon(Icons.extension_outlined), label: 'MCP'),
          NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Настройки'),
        ],
      )),
    );
  }

  Widget _home() => Builder(builder: (context) => ConsoleHome(
    prompt: _prompt,
    onSubmit: _submitHome,
    onNewChat: () => _openChat(null),
    onModels: () => _openModels(context),
    onGallery: () => _select(2),
    onTools: () => _openHomePage(const ToolsScreen()),
    onPresets: () => _openModels(context, showPresets: true),
    onHistory: () => _showTabRoot(1),
    onSettings: () => _select(4),
    onChat: (chat) => _openChat(chat),
  ));
}

/// Full history accessible from the workspace without opening an empty chat.
class _ChatHistoryScreen extends StatelessWidget {
  const _ChatHistoryScreen({required this.onChat});
  final void Function(Chat?) onChat;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Чаты')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Новый чат',
        onPressed: () => onChat(null),
        child: const Icon(Icons.add),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([settings, store]),
        builder: (context, _) {
          if (store.chats.isEmpty) {
            return const Center(child: Text('Пока нет диалогов'));
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 90),
            itemCount: store.chats.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final chat = store.chats[i];
              return Card(child: ListTile(
                leading: Icon(Icons.chat_bubble_outline, color: settings.palette.accent),
                title: Text(chat.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('Сообщений: ${chat.messages.length}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => onChat(chat),
              ));
            },
          );
        },
      ),
    );
  }
}
