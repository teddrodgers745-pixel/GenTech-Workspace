import 'package:flutter/material.dart';

import '../../app_state.dart';
import '../../core/mcp_registry.dart';
import '../../services/chat_connectors.dart';
import '../../ui/screens/connectors_screen.dart';
import '../../ui/screens/mcp_screen.dart';

/// The picker shares the registry with Settings. No network request on open.
class ChatConnectorsSheet extends StatefulWidget {
  const ChatConnectorsSheet({super.key, this.registry, this.chats});
  final McpRegistry? registry;
  final ChatStore? chats;

  @override
  State<ChatConnectorsSheet> createState() => _ChatConnectorsSheetState();
}

class _ChatConnectorsSheetState extends State<ChatConnectorsSheet> {
  late final registry = widget.registry ?? mcpRegistry;
  late final chats = widget.chats ?? store;

  @override
  void initState() {
    super.initState();
    registry.reload();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([settings, registry, chats]),
      builder: (context, _) {
        final palette = settings.palette;
        final selected = chats.connectors;
        return SafeArea(
            child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          children: [
            ListTile(
              leading: Icon(Icons.attach_file, color: palette.accent),
              title: const Text('Прикрепить файл'),
              onTap: () => Navigator.pop(context, true),
            ),
            const Divider(),
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 2),
                child: Row(children: [
                  const Expanded(
                      child: Text('Коннекторы чата',
                          style: TextStyle(
                              fontSize: 19, fontWeight: FontWeight.w600))),
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Готово')),
                ])),
            Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Text(
                    'Выбор сохранится в этом чате. Перед каждым вызовом приложение спросит разрешение.',
                    style: TextStyle(color: palette.muted, height: 1.35))),
            if (!settings.mcpEnabled)
              SwitchListTile(
                  title: const Text('Включить MCP'),
                  value: false,
                  onChanged: settings.setMcpEnabled)
            else if (!registry.loaded)
              const LinearProgressIndicator()
            else if (registry.readError != null)
              ListTile(
                  title: Text(registry.readError!),
                  trailing: const Icon(Icons.refresh),
                  onTap: registry.reload)
            else ...[
              for (final server in registry.servers)
                if (registry.available(server) > 0)
                  SwitchListTile(
                    title: Text(server.name),
                    subtitle: Text(
                        '${Uri.tryParse(server.url)?.host ?? ''} · Инструментов: ${registry.available(server)}'),
                    value: selected.contains(server.id),
                    onChanged: (on) => chats.setConnector(server.id, on),
                  )
                else
                  ListTile(
                      title: Text(server.name),
                      subtitle: const Text(
                          'Загрузите инструменты в разделе MCP-серверов'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(McpScreen(registry: registry))),
              if (selected
                  .any((id) => !registry.servers.any((s) => s.id == id)))
                ListTile(
                    title: const Text('Удалённые подключения'),
                    trailing: TextButton(
                        onPressed: () async {
                          for (final id in selected.where((id) =>
                              !registry.servers.any((s) => s.id == id))) {
                            await chats.setConnector(id, false);
                          }
                        },
                        child: const Text('Убрать'))),
            ],
            ListTile(
              leading: Icon(Icons.extension_outlined, color: palette.accent),
              title: const Text('Каталог коннекторов'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(ConnectorsScreen(registry: registry)),
            ),
            ListTile(
              leading: Icon(Icons.dns_outlined, color: palette.accent),
              title: const Text('MCP-серверы'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(McpScreen(registry: registry)),
            ),
          ],
        ));
      });

  void _open(Widget page) {
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
  }
}

Future<bool> confirmChatTool(
    BuildContext context, ToolPrompt prompt, String model) async {
  final p = settings.palette;
  return await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          titleTextStyle: Theme.of(ctx).textTheme.titleLarge?.copyWith(
              color: p.text, fontSize: 20, fontWeight: FontWeight.w700),
          contentTextStyle: Theme.of(ctx)
              .textTheme
              .bodyMedium
              ?.copyWith(color: p.text, fontSize: 15),
          title: const Text('Разрешить вызов?'),
          content: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(prompt.name,
                    style: TextStyle(
                        color: p.accent, fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                Text(prompt.destination),
                const SizedBox(height: 16),
                const Text('Данные для отправки'),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      border: Border.all(color: p.border),
                      borderRadius: BorderRadius.circular(12)),
                  child: SelectableText(prompt.arguments,
                      style: const TextStyle(
                          fontFamily: 'JetBrains Mono', fontSize: 13)),
                ),
                const SizedBox(height: 12),
                Text(
                    'Сервис выполнит действие. Результат получит модель $model. Сервис и модель могут взимать плату.',
                    style: TextStyle(color: p.muted, height: 1.35)),
              ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Разрешить один раз')),
          ],
        ),
      ) ??
      false;
}
