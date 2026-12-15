// Copyright (c) 2026 Minkail. All rights reserved.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../screens/chat_screen.dart';
import '../../screens/settings_screen.dart';
import '../../theme.dart';
import '../../ui/screens/mcp_screen.dart';
import '../../ui/screens/tools_screen.dart';
import '../../widgets/theme_toggle_action.dart';
import '../gallery/artifacts_gallery_screen.dart';

class WorkspaceScreen extends StatelessWidget {
  const WorkspaceScreen({super.key});

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  void _newChat(BuildContext context) {
    store.startNew();
    _open(context, const ChatScreen());
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([store, settings, presets]),
      builder: (context, _) {
        final p = settings.palette;
        final model = settings.currentModelId;
        final recent = store.chats.take(3).toList();
        return Scaffold(
          appBar: AppBar(
            title: Row(children: [
              SizedBox(width: 28, height: 34,
                child: CustomPaint(painter: _HelixPainter(p.accent))),
              const SizedBox(width: 10),
              const Expanded(child: Text('GenTech Workspace',
                overflow: TextOverflow.ellipsis)),
            ]),
            actions: const [ThemeToggleAction()],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: 0,
            onDestinationSelected: (i) {
              if (i == 1) _open(context, const _ChatHistoryScreen());
              if (i == 2) _open(context, const ArtifactsGalleryScreen());
              if (i == 3) _open(context, const SettingsScreen());
            },
            destinations: const [
              NavigationDestination(icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded), label: 'Главная'),
              NavigationDestination(icon: Icon(Icons.chat_bubble_outline), label: 'Чаты'),
              NavigationDestination(icon: Icon(Icons.photo_library_outlined), label: 'Галерея'),
              NavigationDestination(icon: Icon(Icons.tune_rounded), label: 'Настройки'),
            ],
          ),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                _hero(context, p),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => _open(context, const SettingsScreen()),
                  icon: const Icon(Icons.layers_outlined, size: 18),
                  label: Text(
                    model.isEmpty ? 'Подключить модель' : model,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
                const SizedBox(height: 22),
                Text('Быстрый доступ', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 10),
                LayoutBuilder(builder: (context, constraints) {
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  final columns = constraints.maxWidth >= 330 && scale <= 1.2 ? 3 : 2;
                  final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
                  return Wrap(spacing: 8, runSpacing: 8, children: [
                    _action(p, width, Icons.chat_bubble_outline, 'Новый чат',
                      () => _newChat(context), primary: true),
                    _action(p, width, Icons.history, 'История',
                      () => _open(context, const _ChatHistoryScreen())),
                    _action(p, width, Icons.photo_library_outlined, 'Медиа',
                      () => _open(context, const ArtifactsGalleryScreen())),
                    _action(p, width, Icons.build_outlined, 'Инструменты',
                      () => _open(context, const ToolsScreen())),
                    _action(p, width, Icons.extension_outlined, 'Коннекторы',
                      () => _open(context, const McpScreen())),
                    _action(p, width, Icons.tune_rounded, 'Модели',
                      () => _open(context, const SettingsScreen())),
                  ]);
                }),
                const SizedBox(height: 24),
                Row(children: [
                  Expanded(child: Text('Продолжить работу',
                    style: Theme.of(context).textTheme.titleMedium)),
                  TextButton(onPressed: () => _open(context, const _ChatHistoryScreen()),
                    child: const Text('Все чаты')),
                ]),
                if (recent.isEmpty)
                  Padding(padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text('Здесь появятся ваши недавние диалоги.',
                      style: TextStyle(color: p.muted)))
                else
                  for (final chat in recent)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(child: ListTile(
                        leading: Icon(Icons.chat_outlined, color: p.accent),
                        title: Text(chat.title, maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                        subtitle: Text('Сообщений: ${chat.messages.length}'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () {
                          store.open(chat);
                          _open(context, const ChatScreen());
                        },
                      )),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _hero(BuildContext context, Palette p) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(children: [
        Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(colors: [p.surface, p.card],
            begin: Alignment.topLeft, end: Alignment.bottomRight),
          border: Border.all(color: p.border),
          borderRadius: BorderRadius.circular(20),
        ))),
        Positioned(right: -14, top: 4, bottom: 0, width: 132,
          child: IgnorePointer(child: Opacity(opacity: 0.28,
            child: CustomPaint(painter: _HelixPainter(p.accent))))),
        Padding(padding: const EdgeInsets.all(20), child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('ВАШ AI WORKSPACE', style: TextStyle(color: p.accent,
              fontSize: 11, letterSpacing: 1.7, fontWeight: FontWeight.w600)),
            const SizedBox(height: 14),
            Text('Что будем\nделать сегодня?', style: Theme.of(context)
              .textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Text('Единое пространство для интеллектуальной работы.',
              style: TextStyle(color: p.muted)),
            const SizedBox(height: 18),
            FilledButton.icon(onPressed: () => _newChat(context),
              icon: const Icon(Icons.add_rounded), label: const Text('Новый чат')),
          ],
        )),
      ]),
    );
  }

  Widget _action(Palette p, double width, IconData icon, String title,
      VoidCallback onTap, {bool primary = false}) {
    return SizedBox(width: width, child: Material(
      color: primary ? Color.alphaBlend(p.accent.withValues(alpha: 0.10), p.card) : p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15),
        side: BorderSide(color: primary ? p.accent : p.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 5),
        child: Column(children: [
          Icon(icon, color: p.accent, size: 25),
          const SizedBox(height: 10),
          Text(title, textAlign: TextAlign.center,
            style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w500)),
        ]),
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
  const _ChatHistoryScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Чаты')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Новый чат',
        onPressed: () {
          store.startNew();
          Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => const ChatScreen()));
        },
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
                onTap: () {
                  store.open(chat);
                  Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const ChatScreen()));
                },
              ));
            },
          );
        },
      ),
    );
  }
}
