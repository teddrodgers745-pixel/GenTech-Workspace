import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/core/credential_vault.dart';
import 'package:gentech_workspace/core/mcp_registry.dart';
import 'package:gentech_workspace/core/storage.dart';
import 'package:gentech_workspace/features/composer/chat_connectors_sheet.dart';
import 'package:gentech_workspace/models/mcp_server.dart';
import 'package:gentech_workspace/models/tool.dart';
import 'package:gentech_workspace/services/mcp_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Vault implements VaultBackend {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String value) async {
    data = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('Draft selection is scoped to one chat and restored after restart',
      () async {
    final chats = ChatStore();
    await chats.setConnector('docs', true);
    expect(chats.chats, isEmpty);
    final first = chats.createChat();
    await chats.save();
    chats.startNew();
    expect(chats.connectors, isEmpty);
    chats.createChat();
    await chats.save();
    final restored = ChatStore();
    await restored.load();
    expect(restored.connectors, isEmpty);
    restored.open(restored.chats.singleWhere((c) => c.id == first.id));
    expect(restored.connectors, {'docs'});
  });

  testWidgets('Picker and confirmation keep credentials private', (t) async {
    final chats = ChatStore();
    final db = Storage(backend: _Vault());
    await db.init();
    await db.saveMcpData([
      McpServer(
          id: 'docs',
          name: 'Docs',
          url: 'https://demo.test/mcp',
          token: 'hidden')
    ], [
      Tool(
          id: 'a',
          name: 'mcp_Docs_read',
          mcpRemoteName: 'read',
          mcpServerId: 'docs'),
    ]);
    final registry = McpRegistry(db, McpClient());
    await t.binding.setSurfaceSize(const Size(340, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ChatConnectorsSheet(registry: registry, chats: chats))));
    await t.pumpAndSettle();
    expect(find.text('Прикрепить файл'), findsOneWidget);
    await t.tap(find.text('Docs'));
    await t.pumpAndSettle();
    expect(chats.connectors, {'docs'});
    expect(find.textContaining('hidden'), findsNothing);
    final decision = confirmChatTool(
        t.element(find.text('Docs')),
        (
          name: 'Docs · read',
          destination: 'https://demo.test',
          arguments: '{"query":"пример"}'
        ),
        'demo');
    await t.pumpAndSettle();
    expect(find.text('https://demo.test'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(await decision, isFalse);
  });
}
