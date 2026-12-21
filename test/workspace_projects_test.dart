import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
      'Drawer creates a scoped chat, memory is opt-in and survives switching',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.binding.setSurfaceSize(const Size(320, 680));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(settings.palette), home: const WorkspaceScreen()));
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await tap(find.byIcon(Icons.menu));
    await tap(find.text('Проекты'));
    await tap(find.text('Создать проект'));
    await t.enterText(find.byType(TextFormField).first, 'Книга');
    await t.enterText(find.byType(TextFormField).last, 'Ответы кратко');
    await tap(find.text('Сохранить'));
    await tap(find.text('Память'));
    await tap(find.text('Добавить запись'));
    await t.enterText(find.byType(TextFormField), 'Глава 2');
    await tap(find.text('Сохранить'));
    expect(store.memories.single.enabled, isFalse);
    await tap(find.byType(Switch));
    expect(store.memories.single.enabled, isTrue);
    await tap(find.text('Чаты'));
    await tap(find.text('Новый чат в проекте'));
    expect(find.text('Книга'), findsOneWidget);
    expect(store.chats, isEmpty);
    final projectChat = store.createChat();
    await t.pumpAndSettle();
    expect(store.contextFor(projectChat).reference, contains('Глава 2'));
    expect(store.contextFor(projectChat).instructions, 'Ответы кратко');
    await tap(find.byTooltip('Новый чат'));
    expect(store.contextFor(store.createChat()).reference, isEmpty);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });
}
