// Copyright (c) 2026 Minkail. All rights reserved.
import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../screens/chat_screen.dart';
import '../../screens/settings_screen.dart';
import '../gallery/artifacts_gallery_screen.dart';

/// Entry point for the workspace. Existing feature screens retain their state
/// and services; this layer does not own provider or generation logic.
class WorkspaceScreen extends StatelessWidget {
  const WorkspaceScreen({super.key});

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context) {
    final palette = settings.palette;
    return Scaffold(
      appBar: AppBar(
        title: const Text('GenTech Workspace'),
        actions: [
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => _open(context, const SettingsScreen()),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Icon(Icons.auto_awesome, color: palette.accent, size: 48),
            const SizedBox(height: 20),
            Text('Что будем делать сегодня?',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 8),
            Text('Ваше интеллектуальное рабочее пространство',
                textAlign: TextAlign.center,
                style: TextStyle(color: palette.muted)),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: () {
                store.startNew();
                _open(context, const ChatScreen());
              },
              icon: const Icon(Icons.add_comment_outlined),
              label: const Text('Новый чат'),
            ),
            const SizedBox(height: 12),
            _tile(context, Icons.chat_bubble_outline, 'Чаты',
                'Продолжить диалог и открыть историю',
                () => _open(context, const ChatScreen())),
            _tile(context, Icons.photo_library_outlined, 'Галерея',
                'Изображения и видео',
                () => _open(context, const ArtifactsGalleryScreen())),
            _tile(context, Icons.tune, 'Модели и инструменты',
                'Провайдеры, пресеты, HTTP и MCP',
                () => _open(context, const SettingsScreen())),
            const SizedBox(height: 20),
            Text('В следующих версиях',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text('Проекты · Память · Агенты · Навыки · Документы',
                style: TextStyle(color: palette.muted)),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, IconData icon, String title,
      String subtitle, VoidCallback onTap) {
    return Card(
      child: ListTile(
        leading: Icon(icon, color: settings.palette.accent),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
