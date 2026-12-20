// Copyright (c) 2026 Minkail. All rights reserved.

import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../features/workspace/workspace_links.dart';
import '../../core/mcp_registry.dart';
import '../../models/mcp_server.dart';
import '../../services/mcp_client.dart';
import '../../theme.dart';
import '../../widgets/theme_toggle_action.dart';
import '../../widgets/connector_access.dart';
import 'connectors_screen.dart';

/// Advanced management for both manually added and catalog servers.
class McpScreen extends StatefulWidget {
  const McpScreen({super.key, this.registry});
  final McpRegistry? registry;

  @override
  State<McpScreen> createState() => _McpScreenState();
}

class _McpScreenState extends State<McpScreen> {
  late final _registry = widget.registry ?? mcpRegistry;

  @override
  void initState() {
    super.initState();
    _registry.reload();
  }

  Future<void> _perform(Future<void> Function() action) async {
    try {
      await action();
    } on McpClientException catch (e) {
      if (mounted) _snack(e.message);
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _openDialog({McpServer? existing}) async {
    var name = existing?.name ?? '';
    var url = existing?.url ?? '';
    var token = '';
    var tokenEdited = false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(existing == null ? 'Добавить сервер' : 'Изменить сервер'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              initialValue: name,
              onChanged: (v) => name = v,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Название'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: url,
              onChanged: (v) => url = v,
              autocorrect: false,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'URL',
                hintText: 'http://127.0.0.1:8080',
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              initialValue: existing?.token ?? '',
              onChanged: (v) {
                tokenEdited = true;
                token = v.trim();
              },
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Токен (необязательно)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );

    if (saved != true || !mounted) return;

    final n = name.trim();
    final u = url.trim();
    final uri = Uri.tryParse(u);
    if (n.isEmpty) {
      _snack('Введите название сервера');
      return;
    }
    if (u.isEmpty ||
        uri == null ||
        uri.host.isEmpty ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      _snack('URL должен начинаться с http:// или https://');
      return;
    }

    // Never forward an existing credential to a newly entered address.
    if (!tokenEdited && existing != null) {
      if (u == existing.url) {
        token = existing.token;
      } else if (existing.token.isNotEmpty) {
        _snack('Адрес изменён. Для нового подключения введите токен заново.');
      }
    }
    final server = McpServer(
      id: existing?.id ?? newId(),
      name: n,
      url: u,
      token: token,
    );

    await _perform(() => _registry.save(server));
  }

  Future<void> _confirmDelete(McpServer s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить сервер?'),
        content: Text(
            'Подключение «${s.name}» и его загруженные инструменты будут удалены с устройства.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (mounted && ok == true) {
      await _perform(() => _registry.remove(s));
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([settings, _registry]),
        builder: (context, _) => _buildContent(context, settings.palette),
      );

  Widget _buildContent(BuildContext context, Palette p) {
    return Scaffold(
      appBar: AppBar(
          actions: const [ThemeToggleAction()],
          leading: WorkspaceLinks.backButton(context),
          title: const Text('MCP-серверы')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                // Нижний отступ, чтобы кнопка «Добавить сервер»
                // не перекрывала последнюю карточку списка.
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Использовать MCP-серверы'),
                    subtitle: Text(
                      'Разрешить подключение серверов и вызов их инструментов в чатах',
                      style: TextStyle(color: p.muted, fontSize: 12),
                    ),
                    value: settings.mcpEnabled,
                    onChanged: (v) => settings.setMcpEnabled(v),
                  ),
                  const SizedBox(height: 4),
                  Card(
                    child: ListTile(
                      leading: Icon(Icons.extension_outlined, color: p.accent),
                      title: const Text('Каталог коннекторов'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                ConnectorsScreen(registry: _registry),
                          )),
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (!_registry.loaded)
                    const LinearProgressIndicator()
                  else if (_registry.readError != null) ...[
                    Text(_registry.readError!),
                    TextButton(
                        onPressed: _registry.reload,
                        child: const Text('Повторить')),
                  ] else if (_registry.servers.isEmpty)
                    _empty(p)
                  else
                    for (final s in _registry.servers) _tile(s, p),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
              child: SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _registry.busy ||
                          !_registry.loaded ||
                          _registry.readError != null
                      ? null
                      : _openDialog,
                  icon: const Icon(Icons.add),
                  label: const Text('Добавить сервер'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tile(McpServer s, Palette p) {
    final tools = _registry.names(s);
    final toolsLabel = tools.isEmpty
        ? 'Инструменты не загружены'
        : 'Инструменты: ${tools.join(', ')}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
            leading: Icon(Icons.dns_outlined, color: p.accent),
            title: Text(
              s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, color: p.text),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(
                  Uri.tryParse(s.url)?.host ?? 'Адрес сервера',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'JetBrains Mono',
                    fontFamilyFallback: const ['monospace'],
                    fontSize: 12,
                    color: p.muted,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  toolsLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.muted, fontSize: 11.5),
                ),
                Text(
                  s.token.isEmpty ? 'Без токена' : 'Токен сохранён',
                  style: TextStyle(color: p.muted, fontSize: 11),
                ),
              ],
            ),
            trailing: IconButton(
              tooltip: 'Удалить',
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: _registry.busy ? null : () => _confirmDelete(s),
            ),
            onTap: _registry.busy ? null : () => _openDialog(existing: s),
          ),
          Padding(padding:const EdgeInsets.symmetric(horizontal:16),child:ConnectorAccess(_registry,s)),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
            child: Align(
              alignment: Alignment.centerLeft,
              child: _registry.activeUrl == s.url
                  ? const Padding(
                      padding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      child: SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : TextButton.icon(
                      onPressed: _registry.busy || !settings.mcpEnabled
                          ? null
                          : () => _perform(() async {
                                await _registry.discover(s);
                                if (mounted) _snack('Инструменты обновлены');
                              }),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Загрузить инструменты'),
                      style: TextButton.styleFrom(
                        foregroundColor: p.accent,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: const TextStyle(fontSize: 12),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(Palette p) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.dns_outlined, size: 36, color: p.accent),
            const SizedBox(height: 16),
            Text(
              'Серверов пока нет',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: p.text,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Выберите сервис в каталоге коннекторов или добавьте свой сервер по адресу.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}
