import 'package:flutter/material.dart';
import '../app_state.dart';
import '../core/mcp_registry.dart';
import '../models/mcp_server.dart';
import '../models/tool.dart';
import '../services/mcp_client.dart';

class ConnectorAccess extends StatelessWidget {
  const ConnectorAccess(this.registry, this.server, {super.key});
  final McpRegistry registry;
  final McpServer server;

  Future<void> _change(BuildContext context, McpServer current, bool value,
      [Tool? tool]) async {
    try {
      await registry.setAccess(current,
          enabled: tool == null ? value : null, tool: tool, remember: value);
    } on McpClientException catch (e) {
      if (context.mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (registry.available(server) == 0) return const SizedBox.shrink();
    final tools = registry.permissions(server);
    final enabled = settings.mcpEnabled && !registry.busy;
    return Column(children: [
      SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: const Text('Использовать в чатах'),
        value: server.enabled && settings.mcpEnabled,
        onChanged: enabled ? (on) => _change(context, server, on) : null,
      ),
      if (server.enabled && settings.mcpEnabled)
        if (tools.isEmpty)
          const Align(
              alignment: Alignment.centerLeft,
              child: Text('Каждый вызов требует подтверждения.',
                  style: TextStyle(fontSize: 13)))
        else
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: const Icon(Icons.shield_outlined),
            title: const Text('Разрешения'),
            subtitle: Text(
                'Без запроса: ${tools.where((t) => t.mcpRemembered).length} из ${tools.length}'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showModalBottomSheet<void>(
              context: context,
              showDragHandle: true,
              useSafeArea: true,
              isScrollControlled: true,
              builder: (ctx) => ListenableBuilder(
                  listenable: registry,
                  builder: (ctx, _) {
                    final current = registry.find(server.url);
                    if (current == null || !current.enabled)
                      return const SizedBox.shrink();
                    return SafeArea(
                        child: ListView(
                            shrinkWrap: true,
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                            children: [
                          Text(current.name,
                              style: Theme.of(ctx).textTheme.titleLarge),
                          const SizedBox(height: 12),
                          const Text('Без подтверждения во всех чатах',
                              style: TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),
                          const Text(
                              'Модель сможет отправлять обычные запросы поиска и чтения. Возможна плата по тарифу сервиса. Остальные действия требуют отдельного разрешения.'),
                          for (final t in registry.permissions(current))
                            SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(t.mcpRemoteName!),
                                value: t.mcpRemembered,
                                onChanged: registry.busy
                                    ? null
                                    : (on) => _change(ctx, current, on, t)),
                          FilledButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: const Text('Готово')),
                        ]));
                  }),
            ),
          ),
    ]);
  }
}
