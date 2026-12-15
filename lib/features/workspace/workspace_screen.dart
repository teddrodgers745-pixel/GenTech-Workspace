// Copyright (c) 2026 Minkail. All rights reserved.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../screens/chat_screen.dart';
import '../../screens/settings_screen.dart';
import '../../ui/screens/mcp_screen.dart';
import '../../ui/screens/tools_screen.dart';
import '../../widgets/theme_toggle_action.dart';
import '../gallery/artifacts_gallery_screen.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});
  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  int _index = 0;
  final _keys = List.generate(4, (_) => GlobalKey<NavigatorState>());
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

  void _openChat(Chat? chat, {String draft = ''}) {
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
      _prompt.clear();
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
    });
    _prompt.clear();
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
        for (var i = 0; i < 4; i++)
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
                  _ => const SettingsScreen(),
                })),
            ))
          else const SizedBox.shrink(),
      ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) {
          if (i == _index) { _showTabRoot(i); }
          else { _select(i); }
        },
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Главная'),
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Чаты'),
          NavigationDestination(icon: Icon(Icons.photo_library_outlined), label: 'Галерея'),
          NavigationDestination(icon: Icon(Icons.tune_rounded), label: 'Настройки'),
        ],
      ),
    );
  }

  Widget _home() => ListenableBuilder(
    listenable: Listenable.merge([store, settings, presets]),
    builder: (context, _) {
      final p = settings.palette;
      final model = settings.currentModelId;
      return Scaffold(
        appBar: AppBar(title: Row(children: [
          SizedBox(width: 23, height: 30, child: CustomPaint(painter: _HelixPainter(p.accent))),
          const SizedBox(width: 10), const Text('GenTech'),
        ]), actions: const [ThemeToggleAction()]),
        body: SafeArea(child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text('Ваше рабочее пространство', style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 6),
            Text('Чем займёмся сегодня?', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            Container(padding: const EdgeInsets.all(12), decoration: BoxDecoration(
              color: p.card, borderRadius: BorderRadius.circular(18), border: Border.all(color: p.border)),
              child: Column(children: [
                TextField(controller: _prompt, minLines: 2, maxLines: 4,
                  decoration: const InputDecoration(hintText: 'Спросите AI или опишите задачу...', border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, filled: false)),
                const SizedBox(height: 8),
                Row(children: [
                  Icon(Icons.layers_outlined, color: p.accent, size: 18), const SizedBox(width: 6),
                  Expanded(child: TextButton(onPressed: () => _select(3), child: Align(alignment: Alignment.centerLeft, child: Text(model.isEmpty ? 'Подключить модель' : model, maxLines: 1, overflow: TextOverflow.ellipsis)))),
                  IconButton.filled(tooltip: 'Открыть запрос в чате', onPressed: () => _openChat(null, draft: _prompt.text.trim()), icon: const Icon(Icons.arrow_upward)),
                ]),
              ])),
            const SizedBox(height: 16),
            LayoutBuilder(builder: (context, constraints) {
              final width = (constraints.maxWidth - 8) / 2;
              return Wrap(spacing: 8, runSpacing: 8, children: [
                _action(width, Icons.add_comment_outlined, 'Новый диалог', () => _openChat(null)),
                _action(width, Icons.photo_library_outlined, 'Медиа', () => _select(2)),
                _action(width, Icons.build_outlined, 'Инструменты', () => _openHomePage(const ToolsScreen())),
                _action(width, Icons.extension_outlined, 'Коннекторы', () => _openHomePage(const McpScreen())),
              ]);
            }),
            const SizedBox(height: 20),
            Row(children: [Expanded(child: Text('Недавние диалоги', style: Theme.of(context).textTheme.titleMedium)),
              TextButton(onPressed: () => _showTabRoot(1), child: const Text('Все'))]),
            if (store.chats.isEmpty) Text('Здесь появятся ваши диалоги.', style: TextStyle(color: p.muted)),
            for (final chat in store.chats.take(5))
              ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.chat_bubble_outline, color: p.accent),
                title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('Сообщений: ${chat.messages.length}'), trailing: const Icon(Icons.chevron_right), onTap: () => _openChat(chat)),
          ],
        )),
      );
    });

  Widget _action(double width, IconData icon, String label, VoidCallback onTap) {
    final p = settings.palette;
    return SizedBox(width: width, child: Material(
      color: p.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.border)),
      clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
        child: Row(children: [Icon(icon, color: p.accent, size: 20), const SizedBox(width: 8), Expanded(child: Text(label, style: const TextStyle(fontSize: 13)))]),
      )),
    ));
  }
}

/// Decorative vector logo, no network assets needed.
class _HelixPainter extends CustomPainter {
  final Color color;
  const _HelixPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()..color = color..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, size.width * 0.055)
      ..strokeCap = StrokeCap.round;
    final cross = Paint()..color = color.withValues(alpha: 0.65)
      ..strokeWidth = line.strokeWidth * 0.6;
    double x(double t, double phase) => size.width * (0.5 + 0.38 * math.cos(t * math.pi * 2 + phase));
    for (final phase in [0.0, math.pi]) {
      final path = Path();
      for (var i = 0; i <= 64; i++) {
        final t = i / 64;
        final y = size.height * (0.05 + 0.9 * t);
        if (i == 0) { path.moveTo(x(t, phase), y); }
        else { path.lineTo(x(t, phase), y); }
      }
      canvas.drawPath(path, line);
    }
    for (var i = 0; i <= 12; i++) {
      final t = i / 12;
      final y = size.height * (0.05 + 0.9 * t);
      canvas.drawLine(Offset(x(t, 0), y), Offset(x(t, math.pi), y), cross);
    }
  }

  @override
  bool shouldRepaint(covariant _HelixPainter oldDelegate) => oldDelegate.color != color;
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
        listenable: store,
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
