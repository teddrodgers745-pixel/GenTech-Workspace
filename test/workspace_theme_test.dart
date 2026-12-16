import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/theme.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/widgets/theme_toggle_action.dart';
import 'package:shared_preferences/shared_preferences.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

void main() {
  for (final p in palettes) {
    test('${p.name} keeps text and action labels readable', () {
      final theme = buildTheme(p);
      for (final background in [p.bg, p.surface, p.card]) {
        for (final foreground in [
          p.text,
          p.muted,
          p.accent,
          p.error,
          p.success
        ]) {
          expect(contrast(foreground, background), greaterThanOrEqualTo(4.5),
              reason: '$foreground on $background');
        }
      }
      expect(contrast(p.onAccent, p.accent), greaterThanOrEqualTo(4.5));
      expect(theme.colorScheme.onPrimary, p.onAccent);
      expect(theme.floatingActionButtonTheme.foregroundColor, p.onAccent);
      expect(theme.elevatedButtonTheme.style!.foregroundColor!.resolve({}),
          p.onAccent);
    });
  }

  test('Unknown theme falls back to dark and changing theme only writes its ID',
      () async {
    SharedPreferences.setMockInitialValues({'paletteId': 'obsolete'});
    final state = AppSettings();
    await state.load();
    expect(state.paletteId, 'dark');
    state.setPalette('sepia');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'paletteId'});
    await prefs.reload();
    final restored = AppSettings();
    await restored.load();
    expect(restored.paletteId, 'sepia');
  });

  testWidgets('Cycle, choose directly and revisit a mounted MCP tab',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    addTearDown(() => settings.setPalette('dark'));
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ListenableBuilder(
      listenable: settings,
      builder: (_, __) => MaterialApp(
        theme: buildTheme(settings.palette),
        home: const WorkspaceScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    Future<void> tab(String name) async {
      await tester.tap(find.widgetWithText(NavigationDestination, name));
      await tester.pumpAndSettle();
    }

    await tab('MCP');
    await tab('Главная');
    final toggle = find.byType(ThemeToggleAction);
    expect(toggle, findsNothing);
    await tab('Чаты');
    for (final id in ['sepia', 'amoled', 'light', 'dark']) {
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(settings.paletteId, id);
      await tab('Главная');
      expect(toggle, findsNothing);
      expect(
          Theme.of(tester.element(find.text('Workspace'))).colorScheme.surface,
          palettes.first.bg);
      expect(
          NavigationBarTheme.of(tester.element(find.byType(NavigationBar)))
              .backgroundColor,
          palettes.first.bg);
      await tab('Чаты');
      expect(settings.paletteId, id);
      expect(Theme.of(tester.element(toggle)).colorScheme.surface,
          settings.palette.bg);
    }
    await tester.longPress(toggle);
    await tester.pumpAndSettle();
    for (final p in palettes) {
      expect(find.text(p.name), findsOneWidget);
    }
    await tester.tap(find.text('Светлая'));
    await tester.pumpAndSettle();
    expect(settings.paletteId, 'light');
    await tab('Главная');
    await tester.tap(find.text('Инструменты'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(toggle)).colorScheme.surface,
        settings.palette.bg);
    expect(
        NavigationBarTheme.of(tester.element(find.byType(NavigationBar)))
            .backgroundColor,
        settings.palette.bg);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    expect(
        NavigationBarTheme.of(tester.element(find.byType(NavigationBar)))
            .backgroundColor,
        palettes.first.bg);
    await tab('MCP');
    expect(toggle, findsOneWidget);
    final tile =
        tester.widget<SwitchListTile>(find.byType(SwitchListTile).first);
    expect((tile.subtitle! as Text).style!.color, settings.palette.muted);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'Narrow chat retains draft, history and selection on theme change',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    final chat = Chat(id: 'demo', title: 'Диалог', messages: [
      ChatMessage(id: '1', role: 'user', content: 'Вопрос'),
      ChatMessage(id: '2', role: 'assistant', content: '**Ответ**'),
    ]);
    store.chats.add(chat);
    addTearDown(() {
      store.chats.remove(chat);
      store.current = null;
      settings.setPalette('dark');
    });
    await tester.binding.setSurfaceSize(const Size(320, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ListenableBuilder(
      listenable: settings,
      builder: (_, __) => MaterialApp(
        theme: buildTheme(settings.palette),
        home: const WorkspaceScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(NavigationDestination, 'Чаты'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Диалог'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Новый вопрос');
    await tester.tap(find.byType(ThemeToggleAction));
    await tester.pumpAndSettle();
    expect(settings.paletteId, 'sepia');
    expect(find.text('Новый вопрос'), findsOneWidget);
    expect(store.current, same(chat));
    expect(chat.messages, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
