import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('Opening history preserves the independent home draft',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final chat = Chat(id: 'history', title: 'Сохранённый диалог');
    final previous = store.current;
    store.chats.add(chat);
    addTearDown(() {
      store.chats.remove(chat);
      store.current = previous;
    });

    await tester.pumpWidget(const MaterialApp(home: WorkspaceScreen()));
    await tester.pumpAndSettle();
    final prompt = find.byKey(const Key('workspace-prompt'));
    await tester.enterText(prompt, 'Мой черновик');
    await tester.tap(find.text('История'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(chat.title));
    await tester.pumpAndSettle();
    expect(store.current, same(chat));
    expect(find.text('Мой черновик'), findsNothing);
    final suggestion = find.text('Составь краткий план');
    await tester.ensureVisible(suggestion);
    await tester.pumpAndSettle();
    await tester.tap(suggestion);
    await tester.pump();
    expect(find.text('Составь краткий план '), findsOneWidget);

    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Галерея'));
    // Navigation must work even while the gallery index is loading.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.widgetWithText(AppBar, 'Галерея'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Составь краткий план '), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Главная'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(prompt).controller!.text, 'Мой черновик');
  });
}
