import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/core/search/search_controller.dart';
import 'package:gentech_workspace/core/generation/generation_request.dart';
import 'package:gentech_workspace/services/chat_service.dart';
import 'package:gentech_workspace/core/mcp_access.dart';
import 'package:gentech_workspace/models/mcp_server.dart';
import 'package:gentech_workspace/models/tool.dart';

void main() {
  SearchPlan plan(String host, String mode,
          {bool on = true, String tool = 'lookup', bool native = true}) =>
      SearchPlan.resolve(
          baseUrl: 'https://$host/api/v1',
          model: 'test',
          configured: mode,
          toolModel: tool,
          enabled: on,
          nativeSupported: native);

  test('One documented web plugin per provider and no implicit search', () {
    for (final host in ['polza.ai', 'routerai.ru']) {
      for (final mode in ['off', 'native', 'provider', 'modelAsTool']) {
        expect(plan(host, mode, on: false).fields, isEmpty);
        expect(plan(host, mode, on: false).active, isFalse);
      }
      expect(plan(host, 'off').active, isFalse);
      expect(plan(host, 'native', native: false).available, isFalse);
      expect(plan(host, 'modelAsTool', tool: '').available, isFalse);
      expect(plan(host, 'native').fields, {
        'plugins': [
          {'id': 'web', 'engine': 'native'}
        ]
      });
      expect(plan(host, 'provider').fields, {
        'plugins': [
          {'id': 'web', if (host == 'routerai.ru') 'engine': 'exa'}
        ]
      });
      expect(plan(host, 'modelAsTool').fields, isEmpty);
    }
  });

  test(
      'Tool search makes a single prequery, includes results and does not request provider search',
      () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map>[];
    server.listen((req) async {
      final data = jsonDecode(await utf8.decoder.bind(req).join()) as Map;
      requests.add(data);
      req.response.headers.contentType = ContentType.json;
      req.response.write(jsonEncode({
        'choices': [
          {
            'message': {
              'content': data['model'] == 'lookup' ? 'Найдено' : 'Ответ'
            }
          }
        ],
        'usage': {'total_tokens': 4},
      }));
      await req.response.close();
    });
    final service = ChatService();
    Future<List<StreamChunk>> send(SearchPlan p) => service
        .sendMessage(
            baseUrl: 'http://127.0.0.1:${server.port}',
            apiKey: 'fixture',
            model: 'chat',
            messages: [
              {'role': 'user', 'content': 'Что нового?'}
            ],
            stream: false,
            search: p)
        .toList();
    final chunks = await send(plan('routerai.ru', 'modelAsTool'));
    expect(requests.map((b) => b['model']), ['lookup', 'chat']);
    expect(requests.last['messages'].first['content'], contains('Найдено'));
    expect(requests.last['messages'].first['role'], isNot('system'));
    expect(requests.last.containsKey('plugins'), isFalse);
    expect(chunks.where((c) => c.usage != null), hasLength(2));
    requests.clear();
    await send(plan('polza.ai', 'provider', on: false));
    expect(requests.single.keys, isNot(contains('plugins')));
    expect(requests.single.keys, isNot(contains('tools')));
    await send(plan('routerai.ru', 'provider'));
    expect(requests.last['plugins'].single['engine'], 'exa');
    expect(requests.last.keys, isNot(contains('web_search')));
  });

  test(
      'Image references use distinct wire formats and stay out of request logs',
      () {
    const uri = 'data:image/png;base64,ZXhhbXBsZQ==';
    const request = GenerationRequest(
        baseUrl: '',
        apiKey: '',
        model: 'image',
        messages: [],
        referenceImages: [uri]);
    expect(request.inputReferences.single, {
      'type': 'image_url',
      'image_url': {'url': uri}
    });
    expect(request.polzaImages.single, {'type': 'base64', 'data': uri});
    expect(request.toString(), isNot(contains(uri)));
  });

  test(
      'A destructive action cannot become automatic even when marked read-only',
      () {
    final s = McpServer(id: 'x', name: 'Demo', url: 'https://mcp.exa.ai/mcp');
    Tool tool(String name, {bool unsafe = false}) => Tool(
        id: 'a',
        name: 'test',
        mcpRemoteName: name,
        mcpServerId: 'x',
        mcpReadOnly: true,
        mcpUnsafe: unsafe);
    expect(McpAccess.canRemember(s, tool('web_search_exa')), isTrue);
    expect(McpAccess.canRemember(s, tool('web_search_exa', unsafe: true)),
        isFalse);
    expect(McpAccess.canRemember(s, tool('send_payment')), isFalse);
    expect(McpAccess.ordinaryQuery({'query': 'обычный поиск'}), isTrue);
    expect(McpAccess.ordinaryQuery({'query': 'a@b.test'}), isFalse);
    expect(McpAccess.ordinaryQuery({'headers': {}}), isFalse);
  });
}
