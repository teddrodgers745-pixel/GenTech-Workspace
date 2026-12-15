import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/theme.dart';

void main() {
  testWidgets('workspace displays real navigation on a narrow phone', (tester) async {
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
}
