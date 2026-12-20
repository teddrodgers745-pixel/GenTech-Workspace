import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/core/credential_vault.dart';
import 'package:gentech_workspace/core/mcp_registry.dart';
import 'package:gentech_workspace/core/models/message_part.dart';
import 'package:gentech_workspace/core/storage.dart';
import 'package:gentech_workspace/models/chat_message.dart';
import 'package:gentech_workspace/models/mcp_server.dart';
import 'package:gentech_workspace/services/chat_connectors.dart';
import 'package:gentech_workspace/services/chat_service.dart';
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
  setUp(() => SharedPreferences.setMockInitialValues({}));
  group('Local model and MCP servers', () {
    late HttpServer host;
    late Storage db;
    late McpServer server;
    late McpRegistry registry;
    late ChatConnectors connectors;
    late List<Map> rounds, rpc;
    late bool enabled;
    late String args;
    late int callCount;

    setUp(() async {
      enabled = true;
      args = '{"q":"пример"}';
      callCount = 1;
      rounds = [];
      rpc = [];
      host = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      host.listen((req) async {
        final body = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
        final out = req.response;
        out.headers.contentType = ContentType.json;
        if (req.uri.path == '/mcp') {
          rpc.add(body);
          expect(req.headers.value('authorization'), 'Bearer mock-credential');
          if (body['method'] == 'notifications/initialized') {
            out.statusCode = 202;
          } else {
            final result = switch (body['method']) {
              'initialize' => {'protocolVersion': '2025-06-18'},
              'tools/list' => {
                  'tools': [
                    {
                      'name': 'docs.read',
                      'description': 'Read',
                      'annotations': {'readOnlyHint': true},
                      'inputSchema': {'type': 'object'}
                    }
                  ]
                },
              'tools/call' => {
                  'content': [
                    {'type': 'text', 'text': 'Found mock-credential'}
                  ]
                },
              _ => throw StateError('Unexpected method'),
            };
            out.write(jsonEncode(
                {'jsonrpc': '2.0', 'id': body['id'], 'result': result}));
          }
        } else {
          rounds.add(body);
          final message = rounds.length == 1
              ? {
                  'tool_calls': [
                    for (int i = 0; i < callCount; i++)
                      {
                        'index': i,
                        'id': 'call$i',
                        'function': {
                          'name': 'mcp_Docs_docs_read',
                          'arguments': args
                        }
                      }
                  ]
                }
              : {'content': 'Ответ'};
          final streaming = body['stream'] == true;
          final payload = jsonEncode({
            'choices': [
              {(streaming ? 'delta' : 'message'): message}
            ],
            'usage': {'cost_rub': 0.01, 'total_tokens': 5}
          });
          if (streaming) {
            out.headers.contentType =
                ContentType('text', 'event-stream', charset: 'utf-8');
            out.write('data: $payload\n\ndata: [DONE]\n\n');
          } else {
            out.write(payload);
          }
        }
        await out.close();
      });
      db = Storage(backend: _Vault());
      await db.init();
      server = McpServer(
          id: 'demo',
          name: 'Docs',
          url: 'http://127.0.0.1:${host.port}/mcp',
          token: 'mock-credential');
      registry = McpRegistry(db, McpClient());
      await registry.reload();
      await registry.discover(server);
      await registry.setAccess(server, enabled: true);
      rpc.clear();
      connectors = await ChatConnectors.load(
          storage: db,
          registry: registry,
          allowed: (id) => enabled,
          storedTools: await db.getTools(),
          reservedNames: []);
    });
    tearDown(() async {
      await host.close(force: true);
    });

    Future<List<StreamChunk>> send(ToolConsent confirm,
            {bool stream = false}) =>
        ChatService()
            .sendMessage(
                baseUrl: 'http://127.0.0.1:${host.port}',
                apiKey: 'example',
                model: 'gpt-4o',
                messages: [
                  {'role': 'user', 'content': 'Тест'}
                ],
                stream: stream,
                connectors: connectors,
                confirmTool: confirm)
            .toList();

    for (final stream in [false, true]) {
      test(
          'Approved request uses exact remote name and returns result, stream=$stream',
          () async {
        var prompts = 0;
        final chunks = await send((prompt) async {
          prompts++;
          expect(rpc, isEmpty);
          expect(prompt.name, 'Docs · docs.read');
          expect(jsonDecode(prompt.arguments), {'q': 'пример'});
          return true;
        }, stream: stream);
        expect(prompts, 1);
        expect(rpc.map((r) => r['method']),
            ['initialize', 'notifications/initialized', 'tools/call']);
        expect(rpc.last['params'], {
          'name': 'docs.read',
          'arguments': {'q': 'пример'}
        });
        expect(rounds.length, 2);
        expect(rounds.last['messages'].last['content'], 'Found [скрыто]');
        expect(jsonEncode(rounds), isNot(contains('mock-credential')));
        expect(chunks.map((c) => c.content).join(), 'Ответ');
        expect(chunks.where((c) => c.toolName != null).map((c) => c.toolStatus),
            [toolStatusRunning, toolStatusDone]);
        expect(
            chunks.any((c) => c.toolResult?.contains('Found') ?? false), false);
        final cost = MessageCost.sumInRub(
            chunks.map((c) => c.usage).whereType<Map<String, dynamic>>(),
            'localhost')!;
        expect(cost.totalTokens, 10);
        expect(cost.cost, 0.02);
      });
    }
    test('A large batch cannot bypass the per-turn call budget', () async {
      callCount = 6;
      var approvals = 0;
      await send((_) async {
        approvals++;
        return true;
      });
      expect(approvals, 4);
      expect(rpc.where((r) => r['method'] == 'tools/call'), hasLength(4));
    });

    test('Denial sends nothing and stops the entire proposed batch', () async {
      callCount = 3;
      final chunks = await send((_) async => false);
      expect(chunks.last.toolStatus, toolStatusCancelled);
      expect(rpc, isEmpty);
      expect(rounds, hasLength(1));
    });
    test(
        'Revocation or changing the server during approval invalidates consent',
        () async {
      final chunks = await send((_) async {
        await db.setMcpServers([
          McpServer(id: server.id, name: 'Docs', url: 'https://other.test')
        ]);
        return true;
      });
      expect(chunks.last.toolStatus, toolStatusCancelled);
      expect(rpc, isEmpty);
    });
    test('Unexpected argument type cannot trigger a request', () async {
      args = '[]';
      final chunks =
          await send((_) async => fail('No approval for invalid arguments'));
      expect(chunks.last.toolStatus, toolStatusError);
      expect(rpc, isEmpty);
    });
    test('Global and individual off switches prevent exposure', () async {
      for (final on in [true, false]) {
        enabled = !on;
        await registry.setAccess(server, enabled: on);
        final turn = await ChatConnectors.load(
            storage: db,
            allowed: (_) => enabled,
            storedTools: await db.getTools(),
            reservedNames: []);
        expect(turn.tools, isEmpty);
      }
    });
    test(
        'Remembered read permission is scoped, revocable and excludes private data',
        () async {
      await send((prompt) async {
        await prompt.remember!();
        return true;
      });
      expect((await db.getTools()).single.mcpRemembered, isTrue);
      rounds.clear();
      await send((_) async => fail('A routine read should not prompt twice'));
      expect(rounds.length, 2);
      args = '{"q":"token: private"}';
      rounds.clear();
      final blocked = await send((prompt) async {
        expect(prompt.remember, isNull);
        return false;
      });
      expect(blocked.last.toolStatus, toolStatusCancelled);
      await registry.setAccess(server, enabled: false);
      expect((await db.getTools()).single.mcpRemembered, isFalse);
      rounds.clear();
      final disabled = await send((_) async => fail('Access was revoked'));
      expect(disabled.last.toolStatus, toolStatusCancelled);
    });
  });
}
