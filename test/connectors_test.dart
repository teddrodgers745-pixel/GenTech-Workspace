import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart' show settings;
import 'package:gentech_workspace/core/credential_vault.dart';
import 'package:gentech_workspace/core/mcp_registry.dart';
import 'package:gentech_workspace/core/storage.dart';
import 'package:gentech_workspace/models/mcp_server.dart';
import 'package:gentech_workspace/models/tool.dart';
import 'package:gentech_workspace/services/mcp_client.dart';
import 'package:gentech_workspace/ui/screens/connectors_screen.dart';
import 'package:gentech_workspace/ui/screens/mcp_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryVault implements VaultBackend {
  String? data;
  @override
  Future<String?> read() async => data;
  @override
  Future<void> write(String value) async {
    data = value;
  }
}

class _FakeClient extends McpClient {
  bool fail = false, empty = false;
  int requests = 0;
  @override
  Future<List<Tool>> fetchTools(McpServer server) async {
    requests++;
    if (fail) throw McpClientException('Нет доступа');
    return empty ? [] : [Tool(id: 'remote', name: 'search')];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Storage db;
  late _MemoryVault vault;
  late _FakeClient client;
  late McpRegistry registry;
  final server = McpServer(
      id: 'a',
      name: 'Demo',
      url: 'https://example.test/mcp/',
      token: 'test-only');
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    vault = _MemoryVault();
    db = Storage(backend: vault);
    await db.init();
    client = _FakeClient();
    registry = McpRegistry(db, client);
    await registry.reload();
  });

  test('Discovery persists stable tool IDs and a failed refresh preserves data',
      () async {
    await registry.discover(server);
    final id = (await db.getTools()).single.id;
    await registry.discover(server);
    expect((await db.getTools()).single.id, id);
    final data = vault.data;
    client.empty = true;
    await expectLater(
        registry.discover(server), throwsA(isA<McpClientException>()));
    expect(vault.data, data);
    final reopened = Storage(backend: vault);
    await reopened.init();
    final restored = McpRegistry(reopened, client);
    await restored.reload();
    expect(restored.find('https://example.test/mcp')!.token, server.token);
    expect(restored.names(restored.servers.single), ['search']);
    expect(client.requests, 3);
  });

  test('Refresh adopts legacy records but deletion preserves user HTTP tools',
      () async {
    await db.saveMcpData([
      server
    ], [
      Tool(id: 'legacy', name: 'mcp_Demo_search'),
      Tool(
          id: 'manual',
          name: 'mcp_Demo_other',
          endpoint: 'https://example.test/http'),
    ]);
    await registry.reload();
    expect(registry.names(server), ['search']);
    await registry.discover(server);
    final tool = (await db.getTools()).singleWhere((t) => t.isMcp);
    expect(tool.id, 'legacy');
    expect(tool.mcpServerId, server.id);
    await registry.remove(server);
    expect((await db.getTools()).single.id, 'manual');
    expect(await db.getMcpServers(), isEmpty);
  });

  test('Manual edits prevent duplicates and invalidate tools on URL change',
      () async {
    await registry.discover(server);
    await expectLater(
        registry.save(McpServer(
            id: 'b', name: 'Duplicate', url: 'https://example.test/mcp')),
        throwsA(isA<McpClientException>()));
    await registry
        .save(McpServer(id: 'a', name: 'Demo', url: 'https://other.test/mcp'));
    expect(await db.getTools(), isEmpty);
    expect(registry.servers.single.token, isEmpty);
    expect(client.requests, 1);
  });

  test('Corrupt stored data blocks writes and discovery', () async {
    await db.setString('mcp_servers', 'invalid');
    await registry.reload();
    expect(registry.readError, isNotNull);
    await expectLater(
        registry.discover(server), throwsA(isA<McpClientException>()));
    expect(await db.getString('mcp_servers'), 'invalid');
    expect(client.requests, 0);
  });

  testWidgets('A failed catalog connection can be retried and appears in MCP',
      (t) async {
    // Create the vault write queue inside the widget test clock.
    db = Storage(backend: vault);
    await db.init();
    registry = McpRegistry(db, client);
    await t.binding.setSurfaceSize(const Size(340, 720));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(MaterialApp(home: McpScreen(registry: registry)));
    await t.pumpAndSettle();
    await t.tap(find.text('Каталог коннекторов'));
    await t.pumpAndSettle();
    expect(client.requests, 0);
    client.fail = true;
    await t.tap(find.text('Подключить').first);
    await t.pumpAndSettle();
    expect(find.text('Нет доступа'), findsOneWidget);
    expect(await db.getMcpServers(), isEmpty);
    client.fail = false;
    await t.tap(find.text('Повторить'));
    await t.pumpAndSettle();
    expect(find.text('Загружено инструментов: 1'), findsOneWidget);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(find.text('Parallel Search'), findsOneWidget);
    expect(find.text('Инструменты: search'), findsOneWidget);
    expect(client.requests, 2);
  });

  testWidgets(
      'Editing a server never transfers its saved token to a new address',
      (t) async {
    db = Storage(backend: vault);
    await db.init();
    await db.setMcpServers([server]);
    registry = McpRegistry(db, client);
    await t.pumpWidget(MaterialApp(home: McpScreen(registry: registry)));
    await t.pumpAndSettle();
    await t.tap(find.text('Demo'));
    await t.pumpAndSettle();
    await t.enterText(
        find.byType(TextFormField).at(1), 'https://other.test/mcp');
    await t.tap(find.text('Сохранить'));
    await t.pumpAndSettle();
    final saved = (await db.getMcpServers()).single;
    expect(saved.url, 'https://other.test/mcp');
    expect(saved.token, isEmpty);
    expect(client.requests, 0);
  });

  testWidgets('Disabled MCP blocks catalog requests', (t) async {
    final old = settings.mcpEnabled;
    addTearDown(() {
      settings.mcpEnabled = old;
    });
    settings.mcpEnabled = false;
    await t.pumpWidget(MaterialApp(home: ConnectorsScreen(registry: registry)));
    await t.pumpAndSettle();
    expect(find.text('Включить MCP'), findsOneWidget);
    await t.tap(find.text('Подключить').first);
    await t.pumpAndSettle();
    expect(client.requests, 0);
  });
}
