import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/theme.dart';

void main() {
  testWidgets('Large text keeps both model actions readable on a narrow phone',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(palettes[1]),
      home: const MediaQuery(
          data: MediaQueryData(
              size: Size(320, 740), textScaler: TextScaler.linear(1.35)),
          child: WorkspaceScreen()),
    ));
    await tester.pumpAndSettle();
    final connect = find.text('Подключить модель');
    final presets = find.text('Пресеты');
    expect(tester.getTopLeft(presets).dy,
        greaterThan(tester.getBottomLeft(connect).dy));
    expect(tester.takeException(), isNull);
  });

  testWidgets('workspace displays real navigation on a narrow phone',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(palettes.first),
      home: const WorkspaceScreen(),
    ));
    await tester.pumpAndSettle();
    expect(find.text('GenTech'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    final prompt = find.byKey(const Key('workspace-prompt'));
    expect(prompt, findsOneWidget);
    expect(tester.getBottomLeft(prompt).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(NavigationBar)).dy));
    expect(tester.getTopLeft(prompt).dy,
        greaterThan(tester.getBottomLeft(find.text('Спросить AI')).dy));
    final send = find.widgetWithIcon(IconButton, Icons.arrow_upward_rounded);
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    await tester.enterText(prompt, 'Тестовый запрос');
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Чаты'));
    await tester.pumpAndSettle();
    expect(find.text('Пока нет диалогов'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Console templates keep the topic and wait for explicit send',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(palettes.first),
      home: const WorkspaceScreen(),
    ));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationDestination), findsNWidgets(5));
    expect(find.text('Workspace'), findsOneWidget);
    final field = find.byKey(const Key('workspace-prompt'));
    await tester.enterText(field, 'Космос');
    await tester.tap(find.text('Исследовать тему'));
    await tester.pumpAndSettle();
    final controller = tester.widget<TextField>(field).controller!;
    expect(controller.text, startsWith('Исследуй'));
    expect(controller.text, endsWith('Космос'));
    await tester.tap(find.text('Создать документ'));
    await tester.pumpAndSettle();
    expect(controller.text, startsWith('Подготовь документ'));
    expect(controller.text, isNot(contains('Исследуй')));
    expect(controller.text, endsWith('Космос'));
    expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0);
  });
}
