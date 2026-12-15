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
    expect(find.text('GenTech Workspace'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Чаты'));
    await tester.pumpAndSettle();
    expect(find.text('Пока нет диалогов'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
