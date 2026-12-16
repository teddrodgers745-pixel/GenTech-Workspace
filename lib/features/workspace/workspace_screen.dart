// Copyright (c) 2026 Minkail. All rights reserved.
import 'package:flutter/material.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../screens/chat_screen.dart';
import '../../screens/settings_screen.dart';
import '../../screens/quick_access_sheet.dart';
import '../../screens/presets_sheet.dart';
import '../../theme.dart';
import '../../widgets/theme_toggle_action.dart';
import 'console_home.dart';
import 'workspace_links.dart';
import '../../screens/history_drawer.dart';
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
  bool _inSettingsArea = false;
  final _returnTabs = <int>[];
  final _settingsKey = GlobalKey<SettingsScreenState>();

  void _follow(int tab) {
    if (tab == _index) return;
    _returnTabs.add(_index);
    _select(tab);
  }

  void _settings(SettingsArea? area) {
    _follow(4);
    // Preserve an unfinished editor above the settings categories.
    if (_settingsKey.currentState?.hasEditor ?? false) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _index == 4) _settingsKey.currentState?.showArea(area);
    });
  }

  void _back(int tab, Object? result) {
    if (tab != _index) return;
    final nav = _keys[tab].currentState!;
    if (nav.canPop()) {
      if (tab == 1 &&
          (_chatKey.currentState?.workspaceBusy ?? false) &&
          (_chatKey.currentState?.isChatTopmost ?? false)) return;
      nav.maybePop(result);
    } else if (_returnTabs.isNotEmpty) {
      _select(_returnTabs.removeLast());
    }
  }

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
    setState(() {
      _index = index;
      _visited.add(index);
    });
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
      _keys[1].currentState?.popUntil(
          (route) => route.settings.name == 'workspace-chat' || route.isFirst);
      _select(1);
      if (send) {
        _prompt.clear();
        _sendOnReady(draft);
      }
      return;
    }
    if (chat == null) {
      store.startNew();
    } else {
      store.open(chat);
    }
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
      _settings(SettingsArea.connections);
      return;
    }
    showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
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

  final _homeTheme = buildTheme(palettes.first);
  bool _homePageOpen = false;

  Future<void> _openHomePage(Widget page) async {
    setState(() => _homePageOpen = true);
    try {
      await _keys[0]
          .currentState!
          .push(MaterialPageRoute<void>(builder: (_) => page));
    } finally {
      if (mounted) setState(() => _homePageOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final home = _index == 0 && !_homePageOpen;
    final palette = home ? palettes.first : settings.palette;
    final theme = home ? _homeTheme : Theme.of(context);
    return WorkspaceLinks(
        returnToSource: _returnTabs.isEmpty ? null : () => _back(_index, null),
        openSettings: _settings,
        openGallery: () => _follow(2),
        openMcp: () => _follow(3),
        child: PopScope<Object?>(
            canPop: _returnTabs.isEmpty && !(_index == 4 && _inSettingsArea),
            child: Scaffold(
              backgroundColor: palette.bg,
              body: IndexedStack(index: _index, children: [
                for (var i = 0; i < _keys.length; i++)
                  if (_visited.contains(i))
                    TickerMode(
                        enabled: i == _index,
                        child: NavigatorPopHandler<Object?>(
                          enabled: i == _index,
                          onPopWithResult:
                              i == _index ? (result) => _back(i, result) : null,
                          child: Navigator(
                              key: _keys[i],
                              onGenerateRoute: (_) => MaterialPageRoute<void>(
                                  builder: (_) => switch (i) {
                                        0 => _home(),
                                        1 => _ChatHistoryScreen(
                                            onChat: (chat) => _openChat(chat)),
                                        2 => const ArtifactsGalleryScreen(),
                                        3 => const McpScreen(),
                                        _ => SettingsScreen(
                                            key: _settingsKey,
                                            onAreaChanged: (value) => setState(
                                                () => _inSettingsArea = value)),
                                      })),
                        ))
                  else
                    const SizedBox.shrink(),
              ]),
              bottomNavigationBar: Theme(
                  data: theme,
                  child: NavigationBarTheme(
                      data: theme.navigationBarTheme.copyWith(
                        height: 68,
                        backgroundColor: palette.bg,
                        indicatorShape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                              color: palette.accent.withValues(alpha: .3)),
                        ),
                        iconTheme: WidgetStateProperty.resolveWith(
                            (states) => IconThemeData(
                                  color: states.contains(WidgetState.selected)
                                      ? palette.accent
                                      : palette.muted,
                                )),
                        labelTextStyle: WidgetStateProperty.resolveWith(
                            (states) => TextStyle(
                                color: states.contains(WidgetState.selected)
                                    ? palette.accent
                                    : palette.muted,
                                fontSize: 10,
                                fontWeight:
                                    states.contains(WidgetState.selected)
                                        ? FontWeight.w700
                                        : FontWeight.w500)),
                      ),
                      child: NavigationBar(
                        selectedIndex: _index,
                        onDestinationSelected: (i) {
                          _returnTabs.clear();
                          if (i == _index) {
                            _showTabRoot(i);
                            if (i == 4)
                              _settingsKey.currentState?.showArea(null);
                          } else {
                            _select(i);
                          }
                        },
                        destinations: const [
                          NavigationDestination(
                              icon: Icon(Icons.home_outlined),
                              selectedIcon: Icon(Icons.home_rounded),
                              label: 'Главная'),
                          NavigationDestination(
                              icon: Icon(Icons.chat_bubble_outline),
                              label: 'Чаты'),
                          NavigationDestination(
                              icon: Icon(Icons.photo_library_outlined),
                              label: 'Галерея'),
                          NavigationDestination(
                              icon: Icon(Icons.extension_outlined),
                              label: 'MCP'),
                          NavigationDestination(
                              icon: Icon(Icons.settings_outlined),
                              label: 'Настройки'),
                        ],
                      ))),
            )));
  }

  Widget _home() => Builder(
      builder: (context) => Theme(
          data: _homeTheme,
          child: ConsoleHome(
            prompt: _prompt,
            onSubmit: _submitHome,
            onNewChat: () => _openChat(null),
            onModels: () => _openModels(context),
            onGallery: () => _select(2),
            onTools: () => _openHomePage(const ToolsScreen()),
            onPresets: () => _openModels(context, showPresets: true),
            onHistory: () => _showTabRoot(1),
            onSettings: () => _settings(null),
            onChat: (chat) => _openChat(chat),
          )));
}

/// Full history accessible from the workspace without opening an empty chat.
class _ChatHistoryScreen extends StatelessWidget {
  const _ChatHistoryScreen({required this.onChat});
  final void Function(Chat?) onChat;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Чаты'), actions: const [ThemeToggleAction()]),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Новый чат',
        onPressed: () => onChat(null),
        child: const Icon(Icons.add),
      ),
      body: ChatHistoryList(onOpen: onChat),
    );
  }
}
