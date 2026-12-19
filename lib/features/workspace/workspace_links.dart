import 'package:flutter/material.dart';

enum SettingsArea {
  connections('Подключения', Icons.hub_outlined),
  profiles('Модели и пресеты', Icons.layers_outlined),
  appearance('Оформление', Icons.palette_outlined),
  chat('Ответы и стоимость', Icons.chat_bubble_outline),
  integrations('Интеграции', Icons.extension_outlined),
  search('Поиск в интернете', Icons.manage_search_rounded);

  const SettingsArea(this.title, this.icon);
  final String title;
  final IconData icon;
}

/// Cross-tab shortcuts share the existing navigators and their form state.
class WorkspaceLinks extends InheritedWidget {
  const WorkspaceLinks({
    super.key,
    required this.openSettings,
    required this.openHome,
    required this.openGallery,
    required this.openMcp,
    required this.returnToSource,
    required super.child,
  });

  final void Function(SettingsArea?) openSettings;
  final VoidCallback openHome;
  final VoidCallback openGallery;
  final VoidCallback openMcp;
  final VoidCallback? returnToSource;

  static Widget? backButton(BuildContext context) {
    final back = context
        .dependOnInheritedWidgetOfExactType<WorkspaceLinks>()
        ?.returnToSource;
    return back == null ? null : BackButton(onPressed: back);
  }

  static WorkspaceLinks? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<WorkspaceLinks>();

  @override
  bool updateShouldNotify(WorkspaceLinks oldWidget) =>
      returnToSource != oldWidget.returnToSource;
}
