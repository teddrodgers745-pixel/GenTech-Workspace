// Copyright (c) 2026 Minkail. All rights reserved.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app_state.dart';
import '../../models.dart';
import '../../theme.dart';
import 'console_sky.dart';

/// Presentation only: routing and request orchestration belong to WorkspaceScreen.
class ConsoleHome extends StatelessWidget {
  const ConsoleHome(
      {super.key,
      required this.prompt,
      this.drawer,
      this.onDrawerChanged,
      required this.onSubmit,
      required this.onNewChat,
      required this.onModels,
      required this.onGallery,
      required this.onTools,
      required this.onPresets,
      required this.onHistory,
      required this.onSettings,
      required this.onChat});
  final TextEditingController prompt;
  final Widget? drawer;
  final ValueChanged<bool>? onDrawerChanged;
  final VoidCallback onSubmit,
      onNewChat,
      onModels,
      onGallery,
      onTools,
      onPresets,
      onHistory,
      onSettings;
  final ValueChanged<Chat> onChat;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([store, settings, presets]),
      builder: (context, _) {
        final p = palettes.first;
        return Scaffold(
          drawer: drawer,
          onDrawerChanged: onDrawerChanged,
          appBar: AppBar(
              toolbarHeight: 68,
              titleTextStyle: Theme.of(context)
                  .textTheme
                  .titleLarge
                  ?.copyWith(color: p.text),
              titleSpacing: 0,
              title: Row(children: [
                SizedBox(
                    width: 34,
                    height: 44,
                    child: CustomPaint(painter: ConsoleHelixPainter(p.accent))),
                const SizedBox(width: 10),
                const Flexible(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('GenTech',
                                style: TextStyle(
                                    fontSize: 19,
                                    height: 1.1,
                                    fontWeight: FontWeight.w700)),
                            Text('Workspace',
                                style: TextStyle(
                                    fontSize: 18,
                                    height: 1.1,
                                    fontWeight: FontWeight.w500)),
                          ],
                        ))),
              ]),
              actions: [
                IconButton(
                    tooltip: 'Новый чат',
                    onPressed: onNewChat,
                    icon: const Icon(Icons.add_comment_outlined)),
                IconButton(
                    tooltip: 'Открыть настройки',
                    onPressed: onSettings,
                    icon: const Icon(Icons.settings_outlined)),
              ]),
          body: SafeArea(
              top: false,
              bottom: true,
              child: Column(children: [
                Expanded(
                    child: ListView(
                        key: const PageStorageKey('console-home'),
                        padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                        children: [
                      _hero(p),
                      const SizedBox(height: 6),
                      _model(p),
                      const SizedBox(height: 14),
                      LayoutBuilder(builder: (context, constraints) {
                        final cols = constraints.maxWidth < 300 ||
                                MediaQuery.textScalerOf(context).scale(12) > 18
                            ? 2
                            : 3;
                        final width =
                            (constraints.maxWidth - (cols - 1) * 8) / cols;
                        return Wrap(spacing: 8, runSpacing: 8, children: [
                          _tile(context, p, width, Icons.chat_bubble_outline,
                              'Спросить AI', onNewChat,
                              primary: true),
                          _tile(context, p, width, Icons.layers_outlined,
                              'Исследовать тему', () => _prepare(_research)),
                          _tile(context, p, width, Icons.description_outlined,
                              'Создать документ', () => _prepare(_document)),
                          _tile(context, p, width, Icons.photo_library_outlined,
                              'Медиа', onGallery),
                          _tile(context, p, width, Icons.build_outlined,
                              'Инструменты', onTools),
                          _tile(context, p, width, Icons.history, 'История',
                              onHistory),
                        ]);
                      }),
                      const SizedBox(height: 14),
                      Row(children: [
                        Expanded(
                            child: Text('Продолжить работу',
                                style: TextStyle(
                                    color: p.text,
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700))),
                        TextButton.icon(
                            onPressed: onHistory,
                            iconAlignment: IconAlignment.end,
                            icon: const Icon(Icons.arrow_forward_rounded,
                                size: 16),
                            label: const Text('Все'))
                      ]),
                      if (store.recovering)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Часть истории не удалось прочитать. Непрочитанные данные сохранены на устройстве.',
                            style: TextStyle(color: p.accent, fontSize: 13),
                          ),
                        ),
                      if (store.chats.isEmpty)
                        Text('Ваши диалоги появятся здесь.',
                            style: TextStyle(color: p.muted, fontSize: 13)),
                      for (final chat in store.chats.take(4))
                        Padding(
                            padding: const EdgeInsets.only(bottom: 7),
                            child: Material(
                                color: p.card,
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    side: BorderSide(color: p.border)),
                                child: ListTile(
                                    dense: true,
                                    leading: Icon(Icons.article_outlined,
                                        color: p.accent, size: 24),
                                    title: Text(chat.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                    subtitle: Text(_summary(chat),
                                        style: TextStyle(
                                            color: p.muted, fontSize: 12)),
                                    trailing: const Icon(Icons.chevron_right,
                                        size: 20),
                                    onTap: () => onChat(chat)))),
                    ])),
                _composer(p),
              ])),
        );
      });

  static const _research =
      'Исследуй тему, сопоставь источники и выдели открытые вопросы: ';

  static const _document =
      'Подготовь документ с заголовком, разделами и выводами на тему: ';

  void _prepare(String instruction) {
    var topic = prompt.text;
    for (final prefix in [_research, _document]) {
      if (topic.startsWith(prefix)) {
        topic = topic.substring(prefix.length);
        break;
      }
    }
    final text = instruction + topic;
    prompt.value = TextEditingValue(
        text: text, selection: TextSelection.collapsed(offset: text.length));
  }

  String _summary(Chat chat) {
    final date = chat.updatedAt.toLocal();
    final now = DateTime.now();
    final days = DateTime.utc(now.year, now.month, now.day)
        .difference(DateTime.utc(date.year, date.month, date.day))
        .inDays;
    final label = switch (days) {
      0 => 'Сегодня',
      1 => 'Вчера',
      _ => '${date.day}.${date.month.toString().padLeft(2, '0')}.${date.year}',
    };
    final n = chat.messageCount;
    final word = n % 100 >= 11 && n % 100 <= 14
        ? 'сообщений'
        : switch (n % 10) {
            1 => 'сообщение',
            2 || 3 || 4 => 'сообщения',
            _ => 'сообщений',
          };
    return '$label · $n $word';
  }

  Widget _hero(Palette p) {
    final greeting = switch (DateTime.now().hour) {
      >= 5 && < 12 => 'Доброе утро!',
      >= 12 && < 18 => 'Добрый день!',
      >= 18 && < 23 => 'Добрый вечер!',
      _ => 'Доброй ночи!',
    };
    return Stack(children: [
      const Positioned.fill(
          child: RepaintBoundary(child: CustomPaint(painter: ConsoleSky()))),
      Padding(
          padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(greeting, style: TextStyle(color: p.text, fontSize: 15)),
            const SizedBox(height: 7),
            Text('Что будем\nделать сегодня?',
                style: TextStyle(
                    color: p.text,
                    fontSize: 27,
                    height: 1.12,
                    fontWeight: FontWeight.w700,
                    shadows: [Shadow(color: p.bg, blurRadius: 6)])),
            const SizedBox(height: 12),
            Text(
                'Единое пространство для исследований,\nконтента и интеллектуальных задач',
                style: TextStyle(
                    color: p.text.withValues(alpha: .84),
                    fontSize: 13,
                    height: 1.35,
                    shadows: [Shadow(color: p.bg, blurRadius: 5)])),
          ])),
    ]);
  }

  Widget _model(Palette p) {
    final id = settings.currentModelId;
    final style =
        TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.text);
    Widget chip(IconData icon, String label, VoidCallback action,
            {bool expand = false, bool stacked = false}) =>
        Material(
            color: p.card,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
                onTap: action,
                child: Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 12, vertical: 13),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(icon, size: 19, color: p.accent),
                      const SizedBox(width: 6),
                      Flexible(
                          child: Text(label,
                              maxLines: stacked ? 2 : 1,
                              overflow: TextOverflow.ellipsis,
                              style: style)),
                      if (expand)
                        Icon(Icons.expand_more, size: 17, color: p.muted),
                    ]))));
    return LayoutBuilder(builder: (context, constraints) {
      // Both labels must fit at the user's text scale before sharing a row.
      const connect = 'Подключить модель';
      const presetsLabel = 'Пресеты';
      final labels = TextPainter(
        text: TextSpan(
            text: '$connect$presetsLabel',
            style: DefaultTextStyle.of(context).style.merge(style)),
        textScaler: MediaQuery.textScalerOf(context),
        textDirection: Directionality.of(context),
      )..layout();
      const chrome = 2 * (24 + 19 + 6) + 17 + 8;
      final stacked = constraints.maxWidth < labels.width.ceil() + chrome;
      labels.dispose();
      final model = chip(
          Icons.memory_rounded, id.isEmpty ? connect : 'Модель: $id', onModels,
          expand: true, stacked: stacked);
      final preset =
          chip(Icons.bolt_outlined, presetsLabel, onPresets, stacked: stacked);
      if (stacked) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [model, const SizedBox(height: 8), preset]);
      }
      return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [Flexible(child: model), const SizedBox(width: 8), preset]);
    });
  }

  Widget _tile(BuildContext context, Palette p, double width, IconData icon,
          String label, VoidCallback action, {bool primary = false}) =>
      SizedBox(
          width: width,
          child: DecoratedBox(
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(17),
                  boxShadow: primary && p.isDark
                      ? [
                          BoxShadow(
                              color: p.accent.withValues(alpha: .18),
                              blurRadius: 14)
                        ]
                      : null),
              child: Material(
                  color: Colors.transparent,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(17),
                      side: BorderSide(color: primary ? p.accent : p.border)),
                  clipBehavior: Clip.antiAlias,
                  child: Ink(
                      decoration: BoxDecoration(
                          gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                            p.surface,
                            primary
                                ? Color.alphaBlend(
                                    p.accent.withValues(alpha: .34), p.card)
                                : p.card
                          ])),
                      child: InkWell(
                          onTap: action,
                          child: Padding(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 3, vertical: 12),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(icon,
                                        color: primary
                                            ? p.accent
                                            : Color.lerp(p.text, p.accent, .45),
                                        size: 28),
                                    const SizedBox(height: 8),
                                    ConstrainedBox(
                                        constraints: BoxConstraints(
                                            minHeight:
                                                MediaQuery.textScalerOf(context)
                                                        .scale(12) *
                                                    2.4),
                                        child: Center(
                                            child: Text(label,
                                                textAlign: TextAlign.center,
                                                style: TextStyle(
                                                    color: p.text,
                                                    height: 1.2,
                                                    fontSize: 12,
                                                    fontWeight:
                                                        FontWeight.w600)))),
                                  ])))))));

  Widget _composer(Palette p) => Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Container(
          padding: const EdgeInsets.fromLTRB(12, 3, 5, 3),
          decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(25),
              border: Border.all(color: p.border)),
          child: Row(children: [
            Expanded(
                child: TextField(
                    key: const Key('workspace-prompt'),
                    controller: prompt,
                    minLines: 1,
                    maxLines: 4,
                    style: TextStyle(fontSize: 14, color: p.text),
                    decoration: InputDecoration(
                        hintText: 'Спросите AI или опишите задачу…',
                        hintStyle: TextStyle(color: p.muted, fontSize: 13),
                        isDense: true,
                        filled: false,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding:
                            const EdgeInsets.symmetric(vertical: 13)))),
            ValueListenableBuilder<TextEditingValue>(
                valueListenable: prompt,
                builder: (_, value, __) => IconButton.filled(
                    tooltip: 'Отправить запрос',
                    onPressed: value.text.trim().isEmpty ? null : onSubmit,
                    icon: const Icon(Icons.arrow_upward_rounded),
                    style: IconButton.styleFrom(
                        backgroundColor: p.accent,
                        foregroundColor: p.onAccent,
                        minimumSize: const Size(44, 44))))
          ])));
}

/// Decorative vector logo, no network assets needed.
class ConsoleHelixPainter extends CustomPainter {
  final Color color;
  const ConsoleHelixPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.5, size.width * 0.08)
      ..strokeCap = StrokeCap.round;
    final cross = Paint()
      ..color = color.withValues(alpha: 0.65)
      ..strokeWidth = line.strokeWidth * 0.6;
    double x(double t, double phase) =>
        size.width *
        (0.5 + 0.38 * math.cos(t * math.pi * 1.25 + phase - math.pi / 8));
    for (final phase in [0.0, math.pi]) {
      final path = Path();
      for (var i = 0; i <= 64; i++) {
        final t = i / 64;
        final y = size.height * (0.05 + 0.9 * t);
        if (i == 0) {
          path.moveTo(x(t, phase), y);
        } else {
          path.lineTo(x(t, phase), y);
        }
      }
      canvas.drawPath(path, line);
    }
    for (var i = 1; i < 8; i++) {
      final t = i / 8;
      final y = size.height * (0.05 + 0.9 * t);
      canvas.drawLine(Offset(x(t, 0), y), Offset(x(t, math.pi), y), cross);
    }
  }

  @override
  bool shouldRepaint(covariant ConsoleHelixPainter oldDelegate) =>
      oldDelegate.color != color;
}
