// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app_state.dart';
import '../models/mcp_server.dart';
import '../models/tool.dart';

/// Ошибка MCP-клиента с готовым понятным сообщением для пользователя.
class McpClientException implements Exception {
  final String message;
  McpClientException(this.message);

  @override
  String toString() => message;
}

typedef _Rpc = Future<Map> Function(String method, {Map? params, bool notify});

/// Each operation uses an isolated session. A call is never retried automatically.
class McpClient {
  McpClient({http.Client Function()? createClient})
      : _createClient = createClient ?? http.Client.new;
  final http.Client Function() _createClient;
  http.Client? _active;
  void cancel() => _active?.close();

  Future<List<Tool>> fetchTools(McpServer server) =>
      _session(server, _discover);

  Future<String> callTool(
          McpServer server, String name, Map<String, dynamic> args,
          {required bool Function() stillAllowed}) =>
      _session(server, (rpc) async {
        if (!stillAllowed()) throw McpClientException('Вызов отменён.');
        final result =
            await rpc('tools/call', params: {'name': name, 'arguments': args});
        if (result['isError'] == true) {
          throw McpClientException('Сервис сообщил об ошибке выполнения.');
        }
        final blocks = result['content'];
        final structured = result['structuredContent'];
        var text = structured is Map
            ? jsonEncode(structured)
            : [
                if (blocks is List)
                  for (final part in blocks)
                    if (part is Map &&
                        part['type'] == 'text' &&
                        part['text'] is String)
                      part['text'] as String,
              ].join('\n');
        if (text.trim().isEmpty) {
          throw McpClientException('Сервис не вернул текстовых данных.');
        }
        if (server.token.trim().isNotEmpty) {
          text = text.replaceAll(server.token.trim(), '[скрыто]');
        }
        if (text.length > 16000)
          text =
              '${String.fromCharCodes(text.runes.take(15000))}… [результат сокращён]';
        return text;
      });

  Future<T> _session<T>(
      McpServer server, Future<T> Function(_Rpc) action) async {
    final uri = Uri.tryParse(server.url.trim());
    if (uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw McpClientException('Проверьте адрес сервера.');
    }
    final client = _active = _createClient();
    try {
      return await _initialize(client, uri, server.token.trim(), action)
          .timeout(const Duration(seconds: 30));
    } on McpClientException {
      rethrow;
    } on TimeoutException {
      throw McpClientException('Сервер не ответил за 30 секунд.');
    } on FormatException {
      throw McpClientException('Неверный формат ответа сервера.');
    } catch (_) {
      throw McpClientException(
          'Не удалось соединиться с сервером. Проверьте адрес и сеть.');
    } finally {
      if (identical(_active, client)) _active = null;
      client.close();
    }
  }

  Future<T> _initialize<T>(http.Client client, Uri uri, String token,
      Future<T> Function(_Rpc) action) async {
    final headers = {
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
      if (token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
    int sequence = 0;
    Future<Map> rpc(String method, {Map? params, bool notify = false}) async {
      final id = ++sequence;
      final request = http.Request('POST', uri)
        ..followRedirects = false
        ..headers.addAll(headers)
        ..body = jsonEncode({
          'jsonrpc': '2.0',
          if (!notify) 'id': id,
          'method': method,
          if (params != null) 'params': params,
        });
      final response = await client.send(request);
      final status = response.statusCode;
      if (status == 401 || status == 403) {
        throw McpClientException(
            'Нет доступа. Проверьте токен и права на сервисе.');
      }
      if (status < 200 || status >= 300) {
        throw McpClientException(
            'Ошибка HTTP $status. Проверьте адрес сервера.');
      }
      if (notify) {
        await response.stream.drain<void>();
        return {};
      }
      final message = await _message(response, id);
      final error = message['error'];
      if (error != null) {
        // Older JSON-RPC servers only expose tools/list.
        if (method == 'initialize' && error is Map && error['code'] == -32601) {
          return {};
        }
        // Never echo arbitrary server text, which may contain credentials.
        throw McpClientException('Сервер отклонил запрос $method.');
      }
      final result = message['result'];
      if (result is! Map) throw const FormatException();
      if (method == 'initialize') {
        final session = response.headers['mcp-session-id'];
        if (session != null) headers['Mcp-Session-Id'] = session;
      }
      return result;
    }

    final init = await rpc('initialize', params: {
      'protocolVersion': '2025-06-18',
      'capabilities': {},
      'clientInfo': {'name': 'GenTech Workspace', 'version': '0.3.8'},
    });
    final protocol = init['protocolVersion'];
    if (protocol is String) {
      if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(protocol)) {
        throw const FormatException();
      }
      headers['MCP-Protocol-Version'] = protocol;
      await rpc('notifications/initialized', notify: true);
    }
    return action(rpc);
  }

  Future<List<Tool>> _discover(_Rpc rpc) async {
    final out = <Tool>[];
    final cursors = <String>{};
    String? cursor;
    do {
      final page = await rpc('tools/list',
          params: cursor == null ? null : {'cursor': cursor});
      out.addAll(_parse(page));
      cursor = page['nextCursor'] as String?;
      if (cursor != null && (!cursors.add(cursor) || cursors.length >= 20)) {
        throw McpClientException(
            'Сервер вернул слишком много страниц инструментов.');
      }
    } while (cursor != null);
    return out;
  }

  /// A stream can remain open after the matching JSON-RPC response.
  Future<Map> _message(http.StreamedResponse response, int id) async {
    final mime = response.headers['content-type'] ?? '';
    var bytes = 0;
    final text = response.stream.map((chunk) {
      bytes += chunk.length;
      if (bytes > 4 * 1024 * 1024) {
        throw McpClientException('Слишком большой ответ сервера.');
      }
      return chunk;
    }).transform(utf8.decoder);
    if (!mime.toLowerCase().startsWith('text/event-stream')) {
      final obj = jsonDecode(await text.join());
      if (obj is Map && (obj['id'] == null || obj['id'] == id)) return obj;
    } else {
      final data = <String>[];
      await for (final line in text.transform(const LineSplitter())) {
        if (line.startsWith('data:')) data.add(line.substring(5).trimLeft());
        if (line.isEmpty && data.isNotEmpty) {
          final obj = jsonDecode(data.join('\n'));
          data.clear();
          if (obj is Map && obj['id'] == id) return obj;
        }
      }
    }
    throw const FormatException();
  }

  List<Tool> _parse(Map res) {
    final rawTools = res['tools'];
    if (rawTools is! List) {
      throw McpClientException('Сервер не вернул список инструментов.');
    }

    final out = <Tool>[];
    for (final item in rawTools) {
      if (item is! Map) continue;
      final name = ((item['name'] as String?) ?? '').trim();
      if (name.isEmpty) continue;
      final schema = item['inputSchema'];
      final hints = item['annotations'];
      out.add(Tool(
        id: newId(),
        mcpReadOnly: hints is Map && hints['readOnlyHint']==true,
        mcpUnsafe: hints is Map && (hints['destructiveHint']==true || hints['readOnlyHint']==false),
        name: name,
        description: ((item['description'] as String?) ?? '').trim(),
        parametersSchema: schema == null ? '' : jsonEncode(schema),
      ));
    }
    return out;
  }
}
