// Copyright (c) 2026 Minkail. All rights reserved.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import '../../widgets/theme_toggle_action.dart';

/// Presentation only: routing and request orchestration belong to WorkspaceScreen.
class ConsoleHome extends StatelessWidget {
  const ConsoleHome({super.key, required this.prompt, required this.onSubmit,
    required this.onNewChat, required this.onModels, required this.onGallery,
    required this.onTools, required this.onConnectors, required this.onHistory,
    required this.onSettings, required this.onChat});
  final TextEditingController prompt;
  final VoidCallback onSubmit, onNewChat, onModels, onGallery, onTools,
      onConnectors, onHistory, onSettings;
  final ValueChanged<Chat> onChat;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([store, settings, presets]),
    builder: (context, _) {
      final p = settings.palette;
      return Scaffold(
        appBar: AppBar(toolbarHeight: 58, titleSpacing: 16,
          title: Row(children: [
            SizedBox(width: 28, height: 36, child: CustomPaint(painter: ConsoleHelixPainter(p.accent))),
            const SizedBox(width: 10),
            const Flexible(child: Text('GenTech', style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700))),
          ]), actions: [
            const ThemeToggleAction(),
            IconButton(tooltip: 'Открыть настройки', onPressed: onSettings, icon: const Icon(Icons.settings_outlined)),
          ]),
        body: SafeArea(top: false, bottom: false, child: Column(children: [
          Expanded(child: ListView(key: const PageStorageKey('console-home'),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), children: [
              _hero(p),
              const SizedBox(height: 12),
              _model(p),
              const SizedBox(height: 14),
              LayoutBuilder(builder: (context, constraints) {
                final cols = constraints.maxWidth < 300 || MediaQuery.textScalerOf(context).scale(12) > 18 ? 2 : 3;
                final width = (constraints.maxWidth - (cols - 1) * 8) / cols;
                return Wrap(spacing: 8, runSpacing: 8, children: [
                  _tile(p, width, Icons.chat_bubble_outline, 'Спросить AI', onNewChat, primary: true),
                  _tile(p, width, Icons.layers_outlined, 'Модели', onModels),
                  _tile(p, width, Icons.photo_library_outlined, 'Медиа', onGallery),
                  _tile(p, width, Icons.build_outlined, 'Инструменты', onTools),
                  _tile(p, width, Icons.extension_outlined, 'Коннекторы', onConnectors),
                  _tile(p, width, Icons.history, 'История', onHistory),
                ]);
              }),
              const SizedBox(height: 14),
              Row(children: [Expanded(child: Text('Продолжить работу', style: TextStyle(color: p.text, fontSize: 17, fontWeight: FontWeight.w700))),
                TextButton(onPressed: onHistory, child: const Text('Все →'))]),
              if (store.chats.isEmpty) Text('Ваши диалоги появятся здесь.', style: TextStyle(color: p.muted, fontSize: 13)),
              for (final chat in store.chats.take(4)) Padding(padding: const EdgeInsets.only(bottom: 7), child: Material(
                color: p.card, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: BorderSide(color: p.border)),
                child: ListTile(dense: true, leading: Icon(Icons.chat_bubble_outline, color: p.accent, size: 20),
                  title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('Сообщений: ${chat.messages.length}'), trailing: const Icon(Icons.chevron_right, size: 20), onTap: () => onChat(chat)))),
            ])),
          _composer(p),
        ])),
      );
    });

  Widget _hero(Palette p) => ClipRRect(borderRadius: BorderRadius.circular(18), child: Stack(children: [
    if (p.isDark) Positioned.fill(child: Image.asset('assets/design/console_hero.jpg', fit: BoxFit.cover, alignment: Alignment.centerRight, excludeFromSemantics: true)),
    Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(
      begin: Alignment.centerLeft, end: Alignment.centerRight,
      colors: [p.bg, p.bg.withValues(alpha: .93), p.bg.withValues(alpha: p.isDark ? .20 : .90)], stops: const [0, .40, 1])))),
    Padding(padding: const EdgeInsets.fromLTRB(4, 16, 12, 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('Ваше AI-пространство', style: TextStyle(color: p.accent, fontSize: 13, fontWeight: FontWeight.w600)),
      const SizedBox(height: 7),
      Text('Что будем делать\nсегодня?', style: TextStyle(color: p.text, fontSize: 26, height: 1.12, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      Text('Исследуйте, создавайте и работайте с AI.', style: TextStyle(color: p.text.withValues(alpha: .78), fontSize: 13, height: 1.35)),
    ])),
  ]));

  Widget _model(Palette p) {
    final id = settings.currentModelId;
    return Align(alignment: Alignment.centerLeft, child: Material(color: p.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: p.border)),
      child: InkWell(borderRadius: BorderRadius.circular(24), onTap: onModels, child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11), child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.auto_awesome_outlined, size: 18, color: p.accent), const SizedBox(width: 8),
          Flexible(child: Text(id.isEmpty ? 'Подключить модель' : id, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: p.text))),
          const SizedBox(width: 5), Icon(Icons.expand_more, size: 17, color: p.muted),
        ])))));
  }

  Widget _tile(Palette p, double width, IconData icon, String label, VoidCallback action, {bool primary = false}) => SizedBox(width: width,
    child: DecoratedBox(decoration: BoxDecoration(borderRadius: BorderRadius.circular(15),
      boxShadow: primary && p.isDark ? [BoxShadow(color: p.accent.withValues(alpha: .18), blurRadius: 14)] : null),
      child: Material(color: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15), side: BorderSide(color: primary ? p.accent : p.border)), clipBehavior: Clip.antiAlias,
        child: Ink(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
          colors: [primary ? Color.alphaBlend(p.accent.withValues(alpha: .24), p.card) : p.surface, p.card])),
          child: InkWell(onTap: action, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 13), child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: primary ? p.accent : p.text.withValues(alpha: .85), size: 26), const SizedBox(height: 8),
            Text(label, textAlign: TextAlign.center, style: TextStyle(color: p.text, fontSize: 12, fontWeight: FontWeight.w600)),
          ])))))));

  Widget _composer(Palette p) => Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: Container(
    padding: const EdgeInsets.fromLTRB(12, 3, 5, 3), decoration: BoxDecoration(color: p.surface,
      borderRadius: BorderRadius.circular(25), border: Border.all(color: p.border)),
    child: Row(children: [Expanded(child: TextField(key: const Key('workspace-prompt'), controller: prompt, minLines: 1, maxLines: 4,
      style: TextStyle(fontSize: 14, color: p.text), decoration: InputDecoration(hintText: 'Спросите AI или опишите задачу…', hintStyle: TextStyle(color: p.muted, fontSize: 13), isDense: true, filled: false,
        border: InputBorder.none, enabledBorder: InputBorder.none, focusedBorder: InputBorder.none, contentPadding: const EdgeInsets.symmetric(vertical: 13)))),
      ValueListenableBuilder<TextEditingValue>(valueListenable: prompt, builder: (_, value, __) => IconButton.filled(
        tooltip: 'Отправить запрос', onPressed: value.text.trim().isEmpty ? null : onSubmit, icon: const Icon(Icons.arrow_upward_rounded),
        style: IconButton.styleFrom(backgroundColor: p.accent, foregroundColor: p.isDark ? Colors.black : Colors.white, minimumSize: const Size(44, 44))))
    ])));
}
/// Decorative vector logo, no network assets needed.
class ConsoleHelixPainter extends CustomPainter {
  final Color color;
  const ConsoleHelixPainter(this.color);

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
  bool shouldRepaint(covariant ConsoleHelixPainter oldDelegate) => oldDelegate.color != color;
}
