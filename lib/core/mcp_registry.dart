import 'package:flutter/foundation.dart';

import '../app_state.dart' show newId;
import '../models/mcp_server.dart';
import '../models/tool.dart';
import '../services/mcp_client.dart';
import 'storage.dart';
import 'mcp_access.dart';

final mcpRegistry = McpRegistry(storage, McpClient());

/// The catalog and the manual editor manage the same saved servers.
/// Opening either screen reads local data only.
class McpRegistry extends ChangeNotifier {
  McpRegistry(this._storage, this._client);
  final Storage _storage;
  final McpClient _client;
  List<McpServer> _servers = [];
  List<Tool> _tools = [];
  int _revision = 0;
  bool loaded = false;
  String? readError;
  String? activeUrl;
  bool get busy => activeUrl != null;
  List<McpServer> get servers => List.unmodifiable(_servers);

  static String _key(String url) => url.trim().replaceFirst(RegExp(r'/+$'), '');
  McpServer? find(String url) =>
      _servers.where((s) => _key(s.url) == _key(url)).firstOrNull;

  static String _safe(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
  static String _prefix(McpServer s) => 'mcp_${_safe(s.name)}_';

  // Old entries only have a name prefix. Never adopt a manual HTTP tool.
  bool _belongs(Tool tool, McpServer server) {
    if (tool.mcpServerId != null) return tool.mcpServerId == server.id;
    if (tool.isModel ||
        tool.endpoint.isNotEmpty ||
        !tool.name.startsWith(_prefix(server))) return false;
    return !_servers.any((other) =>
        other.id != server.id &&
        _prefix(other).length >= _prefix(server).length &&
        tool.name.startsWith(_prefix(other)));
  }

  int available(McpServer server) =>
      _tools.where((t) => t.mcpServerId == server.id && t.callableMcp).length;

  List<String> names(McpServer server) => [
        for (final t in _tools)
          if (_belongs(t, server)) t.name.replaceFirst(_prefix(server), ''),
      ];

  Future<void> reload() async {
    final revision = ++_revision;
    try {
      final servers = await _storage.getMcpServers(strict: true);
      final tools = await _storage.getTools(strict: true);
      if (revision != _revision) return;
      _servers = servers;
      _tools = tools;
      readError = null;
    } catch (_) {
      if (revision != _revision) return;
      readError = 'Не удалось прочитать подключения. Данные не изменены.';
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _write(List<McpServer> servers, List<Tool> tools) async {
    if (!await _storage.saveMcpData(servers, tools)) {
      throw McpClientException('Не удалось сохранить изменения на устройстве.');
    }
    _revision++;
    _servers = servers;
    _tools = tools;
  }

  Future<void> _run(McpServer server, Future<void> Function() action) async {
    if (busy) throw McpClientException('Дождитесь завершения загрузки.');
    if (readError != null) throw McpClientException(readError!);
    activeUrl = server.url;
    notifyListeners();
    try {
      await action();
    } on McpClientException {
      rethrow;
    } catch (_) {
      throw McpClientException(
          'Не удалось обновить подключение. Повторите попытку.');
    } finally {
      activeUrl = null;
      notifyListeners();
    }
  }

  void _validate(McpServer server) {
    if (_servers.any((s) =>
        s.id != server.id &&
        (_key(s.url) == _key(server.url) || _prefix(s) == _prefix(server)))) {
      throw McpClientException(
          'Сервер с таким именем или адресом уже добавлен.');
    }
  }

  List<McpServer> _upsert(McpServer server) => [
        for (final s in _servers)
          if (s.id != server.id) s,
        server,
      ];

  List<Tool> permissions(McpServer server) =>
      _tools.where((t) => McpAccess.canRemember(server, t)).toList();

  Future<void> setAccess(McpServer server,
          {bool? enabled, Tool? tool, bool? remember}) =>
      _run(server, () async {
        final servers = await _storage.getMcpServers(strict: true);
        final current = servers
            .where((s) =>
                s.id == server.id &&
                s.url == server.url &&
                s.token == server.token)
            .firstOrNull;
        if (current == null)
          throw McpClientException('Подключение изменилось.');
        final tools = await _storage.getTools(strict: true);
        if (enabled != null) current.enabled = enabled;
        if (tool != null) {
          final saved = tools
              .where((t) =>
                  t.id == tool.id &&
                  t.mcpRemoteName == tool.mcpRemoteName &&
                  t.parametersSchema == tool.parametersSchema &&
                  t.description == tool.description &&
                  McpAccess.canRemember(current, t))
              .firstOrNull;
          if (saved == null || !current.enabled)
            throw McpClientException('Обновите список инструментов.');
          saved.mcpRemembered = remember == true;
        }
        if (!current.enabled) {
          for (final t in tools.where((t) => t.mcpServerId == current.id)) {
            t.mcpRemembered = false;
          }
        }
        await _write(servers, tools);
      });

  Future<void> save(McpServer server) => _run(server, () async {
        _validate(server);
        final old = _servers.where((s) => s.id == server.id).firstOrNull;
        final tools = await _storage.getTools(strict: true);
        if (old != null) {
          // A new address must not inherit the previous endpoint's capabilities.
          server.enabled =
              old.enabled && old.url == server.url && old.token == server.token;
          if (old.url != server.url || old.token != server.token) {
            tools.removeWhere((t) => _belongs(t, old));
          } else if (old.name != server.name) {
            for (final t in tools.where((t) => _belongs(t, old))) {
              t.name = t.name.replaceFirst(_prefix(old), _prefix(server));
            }
          }
        }
        await _write(_upsert(server), tools);
      });

  Future<void> remove(McpServer server) => _run(server, () async {
        final tools = await _storage.getTools(strict: true);
        tools.removeWhere((t) => _belongs(t, server));
        await _write(_servers.where((s) => s.id != server.id).toList(), tools);
      });

  /// A failed discovery never creates a new connection or clears a working one.
  Future<void> discover(McpServer server) => _run(server, () async {
        _validate(server);
        final fetched = await _client.fetchTools(server);
        if (fetched.isEmpty) {
          throw McpClientException('Сервис не предоставил инструментов.');
        }
        final tools = await _storage.getTools(strict: true);
        final previous = _servers.where((s) => s.id == server.id).firstOrNull;
        final same = previous != null &&
            previous.url == server.url &&
            previous.token == server.token;
        server.enabled = same && previous.enabled;
        final existing = {
          for (final t in tools)
            if (_belongs(t, server)) t.name: t
        };
        tools.removeWhere((t) => _belongs(t, server));
        final names = tools.map((t) => t.name).toSet();
        for (final remote in fetched) {
          final name = '${_prefix(server)}${_safe(remote.name)}';
          if (!names.add(name)) {
            throw McpClientException(
                'Имена инструментов совпадают. Измените название сервера.');
          }
          final old = existing[name];
          tools.add(Tool(
            id: old?.id ?? newId(),
            mcpReadOnly: remote.mcpReadOnly,
            mcpUnsafe: remote.mcpUnsafe,
            mcpRemembered: same &&
                old != null &&
                old.mcpRemembered &&
                old.mcpRemoteName == remote.name &&
                old.parametersSchema == remote.parametersSchema &&
                old.description == remote.description &&
                old.mcpReadOnly == remote.mcpReadOnly &&
                old.mcpUnsafe == remote.mcpUnsafe,
            mcpServerId: server.id,
            mcpRemoteName: remote.name,
            name: name,
            description: remote.description,
            parametersSchema: remote.parametersSchema,
          ));
        }
        await _write(_upsert(server), tools);
      });
}
