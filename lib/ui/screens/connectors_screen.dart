import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/mcp_registry.dart';
import '../../models/mcp_server.dart';
import '../../services/mcp_client.dart';
import '../../theme.dart';
import '../../widgets/theme_toggle_action.dart';
import '../../widgets/connector_access.dart';

enum _Connector {
  parallel(
      'Parallel Search',
      'https://search.parallel.ai/mcp',
      'Ищет свежие данные в интернете и читает страницы.',
      Icons.travel_explore_rounded),
  deepWiki(
      'DeepWiki',
      'https://mcp.deepwiki.com/mcp',
      'Находит ответы в документации открытых проектов GitHub.',
      Icons.menu_book_rounded),
  firecrawl(
      'Firecrawl',
      'https://mcp.firecrawl.dev/mcp',
      'Извлекает текст и структурированные данные с сайтов.',
      Icons.local_fire_department_outlined),
  exa('Exa', 'https://mcp.exa.ai/mcp', 'Ищет материалы по смыслу запроса.',
      Icons.hub_outlined),
  tavily(
      'Tavily',
      'https://mcp.tavily.com/mcp',
      'Подбирает новости и источники для исследования.',
      Icons.newspaper_rounded);

  const _Connector(this.name, this.url, this.description, this.icon);
  final String name, url, description;
  final IconData icon;
}

class ConnectorsScreen extends StatefulWidget {
  const ConnectorsScreen({super.key, this.registry});
  final McpRegistry? registry;

  @override
  State<ConnectorsScreen> createState() => _ConnectorsScreenState();
}

class _ConnectorsScreenState extends State<ConnectorsScreen> {
  late final _registry = widget.registry ?? mcpRegistry;
  final _errors = <_Connector, String>{};

  @override
  void initState() {
    super.initState();
    _registry.reload();
  }

  Future<void> _connect(_Connector item, {String? token}) async {
    if (_registry.busy || !settings.mcpEnabled) return;
    final saved = _registry.find(item.url);
    final server = McpServer(
      id: saved?.id ?? newId(),
      name: saved?.name ?? item.name,
      url: saved?.url ?? item.url,
      token: token ?? saved?.token ?? '',
    );
    setState(() => _errors.remove(item));
    try {
      await _registry.discover(server);
    } on McpClientException catch (e) {
      if (mounted) setState(() => _errors[item] = e.message);
    }
  }

  Future<void> _withToken(_Connector item) async {
    var value = '';
    final token = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => AlertDialog(
                title: Text(item.name),
                scrollable: true,
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        'Токен будет отправлен на ${Uri.parse(item.url).host} и сохранён на устройстве после подключения.'),
                    const SizedBox(height: 12),
                    TextField(
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      onChanged: (v) => update(() => value = v.trim()),
                      decoration:
                          const InputDecoration(labelText: 'Токен доступа'),
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Отмена')),
                  FilledButton(
                      onPressed: value.isEmpty
                          ? null
                          : () => Navigator.pop(ctx, value),
                      child: const Text('Подключить')),
                ],
              )),
    );
    if (mounted && token != null) await _connect(item, token: token);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([settings, _registry]),
        builder: (context, _) {
          final p = settings.palette;
          return Scaffold(
            appBar: AppBar(
                title: const Text('Коннекторы'),
                actions: const [ThemeToggleAction()]),
            body: SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Text(
                      'Выберите сервис, чтобы загрузить список его инструментов. Для некоторых сервисов нужен токен.',
                      style:
                          TextStyle(color: p.muted, fontSize: 14, height: 1.4)),
                  const SizedBox(height: 16),
                  if (!settings.mcpEnabled)
                    Card(
                        child: SwitchListTile(
                      title: const Text('Включить MCP'),
                      subtitle:
                          const Text('Эти сервисы подключаются через MCP.'),
                      value: false,
                      onChanged: settings.setMcpEnabled,
                    )),
                  if (!_registry.loaded)
                    const LinearProgressIndicator()
                  else if (_registry.readError != null) ...[
                    Text(_registry.readError!),
                    TextButton(
                        onPressed: _registry.reload,
                        child: const Text('Повторить')),
                  ] else
                    for (final item in _Connector.values) _tile(item, p),
                ],
              ),
            ),
          );
        },
      );

  Widget _tile(_Connector item, Palette p) {
    final server = _registry.find(item.url);
    final count = server == null ? 0 : _registry.names(server).length;
    final loading = _registry.activeUrl == (server?.url ?? item.url);
    final error = _errors[item];
    final enabled = settings.mcpEnabled && !_registry.busy;
    final retry = error != null || (server != null && count == 0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 14, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Icon(item.icon, color: p.accent, size: 23),
                const SizedBox(width: 10),
                Expanded(
                    child: Text(item.name,
                        style: TextStyle(
                            color: p.text,
                            fontSize: 17,
                            fontWeight: FontWeight.w600))),
              ]),
              const SizedBox(height: 7),
              Text(item.description,
                  style: TextStyle(color: p.muted, fontSize: 14, height: 1.35)),
              const SizedBox(height: 6),
              if(server!=null) ConnectorAccess(_registry,server),
              if (error != null)
                Text(error, style: TextStyle(color: p.error, fontSize: 13)),
              if (loading)
                const Padding(
                    padding: EdgeInsets.symmetric(vertical: 18),
                    child: LinearProgressIndicator())
              else
                OverflowBar(
                  alignment: MainAxisAlignment.spaceBetween,
                  overflowAlignment: OverflowBarAlignment.start,
                  spacing: 6,
                  children: [
                    if (retry)
                      TextButton(
                          onPressed: enabled ? () => _withToken(item) : null,
                          child: const Text('Ввести токен'))
                    else if (count > 0)
                      Text('Загружено инструментов: $count',
                          style: TextStyle(
                              color: settings.mcpEnabled ? p.success : p.muted,
                              fontSize: 13))
                    else
                      Text(Uri.parse(item.url).host,
                          style: TextStyle(color: p.muted, fontSize: 12)),
                    TextButton.icon(
                      onPressed: enabled ? () => _connect(item) : null,
                      icon: Icon(count > 0 || retry ? Icons.refresh : Icons.add,
                          size: 18),
                      label: Text(retry
                          ? 'Повторить'
                          : count > 0
                              ? 'Обновить'
                              : 'Подключить'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
