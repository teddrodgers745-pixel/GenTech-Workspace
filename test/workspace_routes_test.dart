import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/screens/settings_screen.dart';
import 'package:gentech_workspace/theme.dart';
import 'package:gentech_workspace/ui/screens/mcp_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> start(WidgetTester t) async {
    SharedPreferences.setMockInitialValues({});
    await settings.load();
    await t.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    store.chats.add(Chat(id: 'one', title: 'План'));
    addTearDown(() {
      store.chats.clear();
      store.current = null;
    });
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(settings.palette),
      home: const WorkspaceScreen(),
    ));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> tab(WidgetTester t, String label) =>
      tap(t, find.widgetWithText(NavigationDestination, label));

  Future<void> back(WidgetTester t) async {
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pump();
    await t.pumpAndSettle();
  }

  testWidgets('Chat, settings and MCP share tabs and preserve both drafts',
      (t) async {
    await start(t);
    await tab(t, 'Настройки');
    await tap(t, find.text('Подключения'));
    await t.enterText(find.byType(TextField).first, 'https://example.com/v1');
    await tab(t, 'Чаты');
    await tap(t, find.text('План'));
    await t.enterText(find.byType(TextField), 'Текст вопроса');
    await tap(t, find.byTooltip('Меню чата'));
    await tap(t, find.byKey(const Key('chat-settings')));
    expect(find.byType(SettingsScreen, skipOffstage: false), findsOneWidget);
    expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 4);
    await tap(t, find.text('Подключения'));
    expect(find.text('https://example.com/v1'), findsOneWidget);
    await back(t);
    await tap(t, find.text('Поиск и инструменты'));
    await tap(t, find.text('Коннекторы'));
    expect(find.byType(McpScreen, skipOffstage: false), findsOneWidget);
    expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 3);
    await back(t);
    expect(find.text('Коннекторы'), findsOneWidget);
    await back(t);
    await back(t);
    expect(find.text('Текст вопроса'), findsOneWidget);
    expect(store.current?.id, 'one');
  });

  testWidgets(
      'Model picker opens the shared connections form and returns to chat',
      (t) async {
    await start(t);
    await tab(t, 'Чаты');
    await tap(t, find.text('План'));
    await tap(t, find.text('Выбрать модель'));
    await tap(t, find.text('Подключения'));
    expect(find.text('Base URL'), findsOneWidget);
    await tap(t, find.byType(BackButton));
    expect(find.text('Модели и пресеты'), findsOneWidget);
    await tap(t, find.byType(BackButton));
    expect(find.text('План'), findsOneWidget);
    expect(find.text('Быстрый доступ'), findsNothing);
  });

  testWidgets('History filters, saves a rename and confirms deletion',
      (t) async {
    await start(t);
    await tab(t, 'Чаты');
    await t.enterText(find.byType(TextField), 'xyz');
    await t.pumpAndSettle();
    expect(find.text('Диалоги не найдены'), findsOneWidget);
    await t.enterText(find.byType(TextField), '');
    await t.pumpAndSettle();
    await tap(t, find.byTooltip('Действия с чатом'));
    await tap(t, find.text('Переименовать'));
    await t.enterText(find.byType(TextFormField), 'Новый план');
    await tap(t, find.text('Сохранить'));
    final restored = ChatStore();
    await restored.load();
    expect(restored.chats.single.title, 'Новый план');
    await tap(t, find.byTooltip('Действия с чатом'));
    await tap(t, find.text('Удалить'));
    await tap(t, find.text('Отмена'));
    expect(find.text('Новый план'), findsOneWidget);
    await t.drag(find.text('Новый план'), const Offset(-320, 0));
    await t.pumpAndSettle();
    await tap(t, find.text('Удалить'));
    expect(find.text('Пока нет диалогов'), findsOneWidget);
  });
}
