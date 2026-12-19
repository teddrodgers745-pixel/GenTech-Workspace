import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/models/mcp_server.dart';
import 'package:gentech_workspace/services/mcp_client.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  final server = McpServer(
      id: 'demo',
      name: 'Demo',
      url: 'https://demo.test/mcp',
      token: 'fake-token');
  test('Discovery negotiates a session, reads SSE, and follows pagination',
      () async {
    final methods = <String>[];
    final client = McpClient(
        createClient: () => MockClient((request) async {
              final body = jsonDecode(request.body);
              methods.add(body['method']);
              expect(request.headers['authorization'], 'Bearer fake-token');
              expect(request.headers['accept'], contains('text/event-stream'));
              if (body['method'] == 'initialize') {
                return http.Response(
                    jsonEncode({
                      'id': body['id'],
                      'result': {'protocolVersion': '2025-03-26'}
                    }),
                    200,
                    headers: {'mcp-session-id': 'demo-session'});
              }
              expect(request.headers['mcp-session-id'], 'demo-session');
              expect(request.headers['mcp-protocol-version'], '2025-03-26');
              if (body['method'] == 'notifications/initialized') {
                expect(body.containsKey('id'), false);
                return http.Response('', 202);
              }
              final first = body['params'] == null;
              if (!first) expect(body['params']['cursor'], 'next');
              final event = jsonEncode({
                'id': body['id'],
                'result': {
                  'tools': [
                    {'name': first ? 'search' : 'read'}
                  ],
                  if (first) 'nextCursor': 'next'
                }
              });
              return http.Response(
                  'event: message\ndata: {"method":"notifications/progress"}\n\ndata: $event\n\n',
                  200,
                  headers: {'content-type': 'text/event-stream'});
            }));
    expect((await client.fetchTools(server)).map((t) => t.name),
        ['search', 'read']);
    expect(methods, [
      'initialize',
      'notifications/initialized',
      'tools/list',
      'tools/list'
    ]);
  });

  test('JSON-RPC servers without initialize still return a tool list',
      () async {
    final client = McpClient(
        createClient: () => MockClient((request) async {
              final body = jsonDecode(request.body);
              return http.Response(
                  jsonEncode({
                    'id': body['id'],
                    if (body['method'] == 'initialize')
                      'error': {'code': -32601}
                    else
                      'result': {
                        'tools': [
                          {'name': 'legacy'}
                        ]
                      }
                  }),
                  200);
            }));
    expect((await client.fetchTools(server)).single.name, 'legacy');
  });

  test('Server errors never echo the access token', () async {
    final client = McpClient(
        createClient: () => MockClient((request) async {
              return http.Response(
                  jsonEncode({
                    'error': {'message': server.token}
                  }),
                  200);
            }));
    await expectLater(
        client.fetchTools(server),
        throwsA(isA<McpClientException>().having(
            (e) => e.message, 'message', isNot(contains(server.token)))));
  });
}
