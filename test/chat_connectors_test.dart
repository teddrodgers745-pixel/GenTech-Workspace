import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/core/credential_vault.dart';
import 'package:gentech_workspace/core/mcp_registry.dart';
import 'package:gentech_workspace/core/storage.dart';
import 'package:gentech_workspace/widgets/connector_access.dart';
import 'package:gentech_workspace/widgets/tool_consent.dart';
import 'package:gentech_workspace/services/chat_connectors.dart';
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
    await chats.setSearchEnabled(true);
    expect(chats.chats, isEmpty);
    final first = chats.createChat();
    await chats.save();
    chats.startNew();
    expect(chats.searchEnabled, isFalse);
    chats.createChat();
    await chats.save();
    final restored = ChatStore();
    await restored.load();
    expect(restored.searchEnabled, isFalse);
    restored.open(restored.chats.singleWhere((c) => c.id == first.id));
    expect(restored.searchEnabled, isTrue);
  });

  testWidgets('Picker and confirmation keep credentials private', (t) async {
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
          mcpReadOnly: true,
          mcpRemoteName: 'docs.read',
          mcpServerId: 'docs'),
    ]);
    final registry = McpRegistry(db, McpClient());
    await t.binding.setSurfaceSize(const Size(340, 700));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await registry.reload();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListenableBuilder(
                listenable: registry,
                builder: (_, __) =>
                    ConnectorAccess(registry, registry.servers.single)))));
    await t.pumpAndSettle();
    expect(registry.servers.single.enabled, isFalse);
    await t.tap(find.text('Использовать в чатах'));
    await t.pumpAndSettle();
    expect(registry.servers.single.enabled, isTrue);
    expect(find.text('Разрешения'), findsOneWidget);
    var remembered = false;
    expect(find.textContaining('hidden'), findsNothing);
    final decision = confirmChatTool(
        t.element(find.text('Разрешения')),
        ToolPrompt(
            remember: () async {
              remembered = true;
            },
            name: 'Docs · read',
            destination: 'https://demo.test',
            arguments: '{"query":"пример"}'),
        'demo');
    await t.pumpAndSettle();
    expect(find.text('https://demo.test'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    await t.ensureVisible(find.byType(Checkbox));
    await t.pumpAndSettle();
    await t.tap(find.byType(Checkbox));
    await t.pumpAndSettle();
    expect(find.text('Разрешить'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(await decision, isFalse);
    expect(remembered, isFalse);
  });
}
