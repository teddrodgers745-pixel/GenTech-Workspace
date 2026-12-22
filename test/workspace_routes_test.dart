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

  Future<void> back(WidgetTester t) async {
    expect(await t.binding.handlePopRoute(), isTrue);
    await t.pump();
    await t.pumpAndSettle();
  }

  testWidgets('System back closes the drawer without leaving home', (t) async {
    await start(t);
    await tap(t, find.byIcon(Icons.menu));
    expect(find.byType(Drawer), findsOneWidget);
    await back(t);
    expect(find.byType(Drawer), findsNothing);
    await tap(t, find.byTooltip('Открыть настройки'));
    expect(find.byType(SettingsScreen), findsOneWidget);
  });

  testWidgets('New chat works from both app bars and the swipe menu',
      (t) async {
    await start(t);
    await t.binding.setSurfaceSize(const Size(320, 700));
    final shortcut = find.byTooltip('Новый чат');
    await tap(t, shortcut);
    expect(store.current, isNull);
    expect(find.byKey(const Key('chat-settings')), findsOneWidget);
    await t.dragFrom(const Offset(2, 200), const Offset(290, 0));
    await t.pumpAndSettle();
    final drawer = find.byType(Drawer);
    for (final label in ['Главная', 'Новый чат', 'Галерея', 'Инструменты']) {
      final tile = find.descendant(
          of: drawer, matching: find.widgetWithText(ListTile, label));
      expect(t.getSize(tile).height, greaterThanOrEqualTo(56));
    }
    await tap(t, find.widgetWithText(ListTile, 'План'));
    expect(store.current?.id, 'one');
    await tap(t, shortcut);
    expect(store.current, isNull);
    expect(store.chats.single.title, 'План');
    await tap(t, find.byIcon(Icons.menu));
    await tap(t, find.widgetWithText(ListTile, 'Новый чат'));
    expect(find.byType(Drawer), findsNothing);
    expect(store.chats, hasLength(1));
    expect(t.takeException(), isNull);
  });

  testWidgets('Drawer history is reachable on short landscape screens',
      (t) async {
    await start(t);
    await t.binding.setSurfaceSize(const Size(700, 320));
    await tap(t, find.byIcon(Icons.menu));
    await t.drag(find.text('Галерея'), const Offset(0, -180));
    await t.pumpAndSettle();
    await tap(t, find.widgetWithText(ListTile, 'План').hitTestable());
    expect(store.current?.id, 'one');
  });

  testWidgets('Tools replace MCP in both drawers and preserve drafts',
      (t) async {
    await start(t);
    Future<void> checkDrawer(String draft) async {
      await tap(t, find.byIcon(Icons.menu));
      final drawer = find.byType(Drawer);
      expect(find.descendant(of: drawer, matching: find.textContaining('MCP')),
          findsNothing);
      await tap(
          t, find.descendant(of: drawer, matching: find.text('Инструменты')));
      expect(find.text('Добавить инструмент'), findsOneWidget);
      await back(t);
      expect(find.text(draft), findsOneWidget);
    }

    await t.enterText(find.byKey(const Key('workspace-prompt')), 'На главной');
    await checkDrawer('На главной');
    await tap(t, find.text('История'));
    await tap(t, find.text('План'));
    await t.enterText(find.byType(TextField), 'В диалоге');
    await checkDrawer('В диалоге');
    expect(store.current?.id, 'one');
  });

  testWidgets('Search settings stay independent of integration management',
      (t) async {
    await start(t);
    await tap(t, find.byTooltip('Открыть настройки'));
    await t.drag(find.text('Подключения'), const Offset(0, -240));
    await t.pumpAndSettle();
    await tap(t, find.text('Поиск в интернете'));
    expect(find.text('Режим поиска'), findsOneWidget);
    expect(find.text('MCP-серверы'), findsNothing);
    await back(t);
    await tap(t, find.text('Интеграции'));
    expect(find.text('Режим поиска'), findsNothing);
    expect(find.text('Инструменты'), findsNothing);
    await tap(t, find.text('Коннекторы'));
    expect(find.text('DeepWiki'), findsOneWidget);
    expect(find.text('Добавить сервер'), findsNothing);
    await back(t);
    await tap(t, find.text('MCP-серверы'));
    expect(find.text('Добавить сервер'), findsOneWidget);
    expect(find.text('DeepWiki'), findsNothing);
    await tap(t, find.text('Каталог коннекторов'));
    expect(find.text('DeepWiki'), findsOneWidget);
    await back(t);
    expect(find.text('Добавить сервер'), findsOneWidget);
  });

  testWidgets('Back from OAuth settings and MCP restores the chat draft',
      (t) async {
    await start(t);
    await tap(t, find.byTooltip('Открыть настройки'));
    await tap(t, find.text('Подключения'));
    expect(find.text('Войти через Polza'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await back(t);
    await back(t);
    await tap(t, find.text('История'));
    await tap(t, find.text('План'));
    await t.enterText(find.byType(TextField), 'Текст вопроса');
    await tap(t, find.byKey(const Key('chat-settings')));
    expect(find.byType(SettingsScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(SettingsScreen), findsOneWidget);
    await tap(t, find.text('Подключения'));
    expect(find.text('Войти через RouterAI'), findsOneWidget);
    await back(t);
    await tap(t, find.text('Интеграции'));
    await tap(t, find.text('MCP-серверы'));
    expect(find.byType(McpScreen, skipOffstage: false), findsOneWidget);
    expect(find.byType(McpScreen), findsOneWidget);
    await back(t);
    expect(find.text('MCP-серверы'), findsOneWidget);
    await back(t);
    await back(t);
    expect(find.text('Текст вопроса'), findsOneWidget);
    expect(store.current?.id, 'one');
  });

  testWidgets(
      'Model picker opens the shared connections form and returns to chat',
      (t) async {
    await start(t);
    await tap(t, find.text('История'));
    await tap(t, find.text('План'));
    await tap(t, find.text('Выбрать модель'));
    await tap(t, find.text('Подключения'));
    expect(find.text('Войти через Polza'), findsOneWidget);
    expect(find.text('Base URL'), findsNothing);
    await tap(t, find.byType(BackButton));
    expect(find.text('Модели и пресеты'), findsOneWidget);
    await tap(t, find.byType(BackButton));
    expect(find.text('План'), findsOneWidget);
    expect(find.text('Быстрый доступ'), findsNothing);
  });

  testWidgets('History filters, saves a rename and confirms deletion',
      (t) async {
    await start(t);
    await tap(t, find.text('История'));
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
