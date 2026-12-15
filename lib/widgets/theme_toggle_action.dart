// Copyright (c) 2026 Minkail. All rights reserved.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../theme.dart';

/// Кнопка циклического переключения темы в AppBar:
/// Светлая -> Premium Dark -> Книжная -> AMOLED -> Светлая.
/// Удержание открывает список всех тем.
/// При обычном тапе сразу меняет тему и иконку без выпадающих меню,
/// с лёгким тактильным откликом. Идентификаторы — из lib/theme.dart
/// ('sepia' — книжная тема).
class ThemeToggleAction extends StatelessWidget {
  const ThemeToggleAction({super.key});

  Future<void> _chooseTheme(BuildContext context) async {
    final current = settings.palette;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Оформление')),
            for (final palette in palettes)
              ListTile(
                selected: palette == current,
                leading: CircleAvatar(
                  backgroundColor: palette.bg,
                  foregroundColor: palette.accent,
                  child: Icon(_iconFor(palette.id)),
                ),
                title: Text(palette.name),
                trailing: palette == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, palette.id),
              ),
          ],
        ),
      ),
    );
    if (selected != null) settings.setPalette(selected);
  }

  static IconData _iconFor(String paletteId) {
    switch (paletteId.toLowerCase()) {
      case 'light':
        return Icons.wb_sunny_outlined;
      case 'dark':
        return Icons.nightlight_round;
      case 'sepia':
        return Icons.menu_book_outlined;
      case 'amoled':
        return Icons.contrast_rounded;
      default:
        return Icons.wb_sunny_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final current = settings.palette;
        final id = current.id;
        final next =
            palettes[(palettes.indexOf(current) + 1) % palettes.length];
        return IconButton(
          tooltip:
              '${current.name} → ${next.name}. Удерживайте для выбора темы',
          onLongPress: () => _chooseTheme(context),
          onPressed: () {
            HapticFeedback.lightImpact();
            settings.setPalette(next.id);
          },
          icon: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            transitionBuilder: (child, anim) => RotationTransition(
              turns: Tween<double>(begin: 0.85, end: 1.0).animate(anim),
              child: FadeTransition(opacity: anim, child: child),
            ),
            child: Icon(
              _iconFor(id),
              key: ValueKey<String>(id),
            ),
          ),
        );
      },
    );
  }
}
