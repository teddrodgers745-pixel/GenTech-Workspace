import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/widgets/global_connection_section.dart';

void main() {
  testWidgets('Home draft survives visiting history without a bottom bar',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: WorkspaceScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Черновик');
    await tester.tap(find.text('История'));
    await tester.pumpAndSettle();
    expect(find.text('Пока нет диалогов'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Черновик'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('New connection starts blank and does not mutate active settings',
      (tester) async {
    final previous = settings.model;
    settings.model = 'existing-model';
    addTearDown(() => settings.model = previous);
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(child: GlobalConnectionSection()))));
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    for (final field in tester.widgetList<TextField>(fields)) {
      expect(field.controller!.text, isEmpty);
    }
    await tester.enterText(fields.first, 'https://example.com/v1');
    await tester.pump(const Duration(milliseconds: 800));
    expect(settings.model, 'existing-model');
  });
}
