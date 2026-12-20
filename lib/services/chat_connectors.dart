import 'dart:convert';

import '../core/storage.dart';
import '../core/mcp_access.dart';
import '../core/mcp_registry.dart';
import '../models/mcp_server.dart';
import '../models/tool.dart';
import 'mcp_client.dart';

class ToolPrompt {
  final String name, destination, arguments;
  final Future<void> Function()? remember;
  const ToolPrompt(
      {required this.name,
      required this.destination,
      required this.arguments,
      this.remember});
}

typedef ToolConsent = Future<bool> Function(ToolPrompt request);

/// One turn's allowlist. Only tool schemas and aliases go to the model.
class ChatConnectors {
  ChatConnectors._(this._storage, this._client, this._allowed, this._registry);

  final Storage _storage;
  final McpRegistry? _registry;
  final McpClient _client;
  final bool Function(String id) _allowed;
  final _bindings = <Tool, McpServer>{};
  Iterable<Tool> get tools => _bindings.keys;

  static Future<ChatConnectors> load({
    required Storage storage,
    McpRegistry? registry,
    required bool Function(String id) allowed,
    required List<Tool> storedTools,
    required Iterable<String> reservedNames,
    McpClient? client,
  }) async {
    final turn =
        ChatConnectors._(storage, client ?? McpClient(), allowed, registry);

    final servers = {
      for (final s in await storage.getMcpServers(strict: true))
        if (s.enabled && allowed(s.id)) s.id: s,
    };
    final taken = reservedNames.toSet();
    for (final t in storedTools) {
      final server = servers[t.mcpServerId];
      if (server == null || !t.callableMcp) continue;
      if (turn._bindings.length >= 64) break;
      // OpenAI compatible tool names are limited to 64 characters.
      var alias = t.name;
      if (alias.length > 64)
        alias = '${alias.substring(0, 55)}_${turn._bindings.length}';
      if (!taken.add(alias)) continue;
      final exposed = Tool.fromJson(t.toJson())..name = alias;
      turn._bindings[exposed] = server;
    }
    return turn;
  }

  String label(Tool t) => '${_bindings[t]!.name} · ${t.mcpRemoteName}';

  bool _enabled(Tool tool) {
    final server = _bindings[tool];
    return server != null && _allowed(server.id);
  }

  Future<String> call(Tool tool, String raw, ToolConsent confirm,
      bool Function() cancelled) async {
    final server = _bindings[tool];
    if (server == null || !_enabled(tool) || cancelled())
      throw const ToolDeclined();
    final uri = Uri.tryParse(server.url);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                const ['localhost', '127.0.0.1', '::1'].contains(uri.host)))) {
      throw McpClientException('Для внешнего сервера нужен адрес HTTPS.');
    }
    final args = parseToolArguments(raw);
    bool allowed() => _enabled(tool) && !cancelled();
    Future<Tool> current() async {
      final servers = await _storage.getMcpServers(strict: true);
      final tools = await _storage.getTools(strict: true);
      final saved = tools
          .where((t) =>
              t.id == tool.id &&
              t.mcpServerId == server.id &&
              t.mcpRemoteName == tool.mcpRemoteName &&
              t.parametersSchema == tool.parametersSchema &&
              t.description == tool.description &&
              t.mcpUnsafe == tool.mcpUnsafe &&
              t.mcpReadOnly == tool.mcpReadOnly)
          .firstOrNull;
      if (saved == null ||
          !allowed() ||
          !servers.any((s) =>
              s.id == server.id &&
              s.enabled &&
              s.url == server.url &&
              s.token == server.token &&
              s.name == server.name)) {
        throw const ToolDeclined();
      }
      return saved;
    }

    final saved = await current();
    final reusable =
        McpAccess.canRemember(server, saved) && McpAccess.ordinaryQuery(args);
    if (!reusable || !saved.mcpRemembered) {
      final approved = await confirm(ToolPrompt(
        name: label(tool),
        destination: uri.origin,
        arguments: const JsonEncoder.withIndent('  ').convert(args),
        remember: reusable && _registry != null
            ? () => _registry.setAccess(server, tool: saved, remember: true)
            : null,
      ));
      if (!approved || !allowed()) throw const ToolDeclined();
      await current();
    }
    return _client.callTool(server, tool.mcpRemoteName!, args,
        stillAllowed: allowed);
  }

  void cancel() => _client.cancel();
}

class ToolDeclined implements Exception {
  const ToolDeclined();
}

Map<String, dynamic> parseToolArguments(String raw) {
  if (raw.length <= 16384) {
    try {
      final args = jsonDecode(raw);
      if (args is Map<String, dynamic>) return args;
    } on FormatException {
      // Do not show invalid or truncated data in a permission prompt.
    }
  }
  throw McpClientException(
      'Некорректные или слишком длинные параметры инструмента.');
}
