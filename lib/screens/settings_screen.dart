// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_state.dart';
import '../core/auth/routerai_auth_service.dart';
import '../features/workspace/workspace_links.dart';
import '../core/storage.dart';
import '../core/utils/currency_format.dart';
import '../models.dart';
import '../services/tts_service.dart';
import 'preset_edit_screen.dart';
import '../theme.dart';
import '../core/access/workspace_access.dart';
import '../features/access/access_screen.dart';
import '../widgets/polza_auth_section.dart';
import '../widgets/routerai_auth_section.dart';
import '../widgets/search_settings_section.dart';
import '../ui/screens/mcp_screen.dart';
import '../ui/screens/connectors_screen.dart';
import '../widgets/message_view.dart';
import '../widgets/theme_toggle_action.dart';

const String _sampleMd = '''
Так будет выглядеть текст ответа модели: **жирный**, *курсив* и `инлайн-код`.

- Первый пункт списка
- Второй пункт списка

```dart
void main() {}
```
''';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.initialArea, this.onAreaChanged});
  final ValueChanged<bool>? onAreaChanged;
  final SettingsArea? initialArea;

  static void open(BuildContext context, [SettingsArea? area]) {
    final links = WorkspaceLinks.maybeOf(context);
    if (links != null) {
      links.openSettings(area);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SettingsScreen(initialArea: area),
    ));
  }

  @override
  State<SettingsScreen> createState() => SettingsScreenState();
}

class SettingsScreenState extends State<SettingsScreen> {
  void _snack(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Экспорт: все пресеты из Storage -> JSON без API-ключей -> буфер обмена.
  Future<void> _exportPresets() async {
    final list = await storage.getPresets();
    if (!mounted) return;
    if (list.isEmpty) {
      _snack('Пресетов пока нет');
      return;
    }
    final data = <Map<String, dynamic>>[];
    for (final pr in list) {
      final j = pr.toJson();
      j['apiKey'] = ''; // ключи не покидают устройство
      data.add(j);
    }
    final payload = jsonEncode(<String, dynamic>{
      'app': 'GenTech Chat',
      'type': 'presets',
      'version': 1,
      'presets': data,
    });
    await Clipboard.setData(ClipboardData(text: payload));
    if (!mounted) return;
    _snack('Скопировано пресетов: ${list.length} (без API-ключей)');
  }

  /// Импорт: JSON из буфера обмена -> новые пресеты в Storage.
  Future<void> _importPresets() async {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    final text = (clip?.text ?? '').trim();
    if (text.isEmpty) {
      _snack('Буфер обмена пуст');
      return;
    }
    try {
      final decoded = jsonDecode(text);
      final List<dynamic> list;
      if (decoded is List) {
        list = decoded;
      } else if (decoded is Map && decoded['presets'] is List) {
        list = decoded['presets'] as List;
      } else {
        throw const FormatException('no presets');
      }
      var added = 0;
      for (final item in list) {
        if (item is! Map) continue;
        final src = Preset.fromJson(Map<String, dynamic>.from(item));
        await presets.upsert(Preset(
          id: newId(),
          name: src.name.trim().isEmpty ? 'Импортированный пресет' : src.name,
          providerId: src.providerId,
          baseUrl: src.baseUrl,
          apiKey: '', // ключи не переносятся
          model: src.model,
          stream: src.stream,
          temperature: src.temperature,
          systemPrompt: src.systemPrompt,
        ));
        added++;
      }
      if (!mounted) return;
      setState(() {});
      _snack(
        added > 0 ? 'Импортировано пресетов: $added' : 'В JSON нет пресетов',
      );
    } catch (_) {
      _snack('Не удалось импортировать: неверный формат JSON');
    }
  }

  Future<void> _openPresetEditor(Preset? existing) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PresetEditScreen(existing: existing)),
    );
  }

  Future<void> _pickFont({
    required String title,
    required List<String> fonts,
    required String current,
    required String sample,
    required void Function(String) onPick,
  }) async {
    final p = settings.palette;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: p.surface,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (ctx, scroll) => ListView.builder(
          controller: scroll,
          itemCount: fonts.length + 1,
          itemBuilder: (ctx, i) {
            if (i == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                    color: p.text,
                  ),
                ),
              );
            }
            final f = fonts[i - 1];
            return ListTile(
              selected: f == current,
              title: Text(f, style: fontStyle(f, size: 18, color: p.text)),
              subtitle:
                  Text(sample, style: fontStyle(f, size: 14, color: p.muted)),
              trailing:
                  f == current ? Icon(Icons.check, color: p.accent) : null,
              onTap: () {
                onPick(f);
                Navigator.pop(ctx);
              },
            );
          },
        ),
      ),
    );
  }

  Widget _section(Palette p, String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Text(
        title,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: p.accent,
        ),
      ),
    );
  }

  bool get hasEditor => ModalRoute.of(context)?.isCurrent == false;

  SettingsArea? _area;
  LocalHistoryEntry? _entry;
  final _visited = <SettingsArea>{};

  @override
  void initState() {
    super.initState();
    if (widget.initialArea != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) showArea(widget.initialArea);
      });
    }
  }

  void showArea(SettingsArea? next) {
    FocusScope.of(context).unfocus();
    if (next == null) {
      _entry?.remove();
      return;
    }
    if (_entry == null) {
      _entry = LocalHistoryEntry(onRemove: () {
        widget.onAreaChanged?.call(false);
        _entry = null;
        if (mounted) setState(() => _area = null);
      });
      ModalRoute.of(context)!.addLocalHistoryEntry(_entry!);
      widget.onAreaChanged?.call(true);
    }
    setState(() {
      _area = next;
      _visited.add(next);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([settings, settings.fontSizeN, presets, routerAiAuth]),
      builder: (context, _) {
        final p = settings.palette;
        return Scaffold(
          appBar: AppBar(
            leading: _area == null ? WorkspaceLinks.backButton(context) : null,
            title: Text(_area?.title ?? 'Настройки'),
            actions: const [ThemeToggleAction()],
          ),
          body: IndexedStack(
            index: _area == null ? 0 : _area!.index + 1,
            children: [
              _overview(p),
              for (final area in SettingsArea.values)
                if (_visited.contains(area))
                  TickerMode(
                    enabled: area == _area,
                    child: SingleChildScrollView(
                      key: PageStorageKey(area),
                      primary: false,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _controls(area, p),
                      ),
                    ),
                  )
                else
                  const SizedBox.shrink(),
            ],
          ),
        );
      },
    );
  }

  Widget _overview(Palette p) {
    final model = settings.currentModelId;
    final descriptions = {
      SettingsArea.connections: 'Polza AI и RouterAI через OAuth',
      SettingsArea.profiles:
          presets.active?.name ?? 'Выбор модели и системные инструкции',
      SettingsArea.appearance:
          '${p.name} · ${settings.bodyFont} · ${settings.fontSizeN.value.round()}',
      SettingsArea.chat: 'Озвучка, расходы и валюта',
      SettingsArea.integrations: 'Коннекторы и MCP-серверы',
      SettingsArea.search: 'Режим поиска и источники данных',
    };
    return ListView(
      primary: false,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Card(
          color: p.userBg,
          child: ListTile(
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            leading: Icon(Icons.auto_awesome_outlined, color: p.accent),
            title: Text(model.isEmpty ? 'Подключить модель' : model,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle:
                Text(model.isEmpty ? 'Выберите провайдера' : 'Модель для новых чатов'),
            trailing: const Icon(Icons.arrow_forward_rounded),
            onTap: () => showArea(model.isEmpty
                ? SettingsArea.connections
                : SettingsArea.profiles),
          ),
        ),
        ListenableBuilder(listenable: workspaceAccess, builder: (context, _) => Card(
          child: ListTile(
            leading: Icon(Icons.workspace_premium_outlined, color: p.accent),
            title: const Text('Доступ к GenTech'),
            subtitle: Text(accessSummary(workspaceAccess)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => AccessScreen.open(context),
          ),
        )),
        const SizedBox(height: 18),
        for (final section in SettingsArea.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: Card(
                child: ListTile(
              leading: Icon(section.icon, color: p.accent),
              title: Text(section.title,
                  style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(descriptions[section]!,
                  style: TextStyle(fontSize: 12, color: p.muted)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showArea(section),
            )),
          ),
      ],
    );
  }

  List<Widget> _controls(SettingsArea area, Palette p) => switch (area) {
        SettingsArea.connections => [
            const Padding(padding: EdgeInsets.only(bottom:16), child:Text(providerNotice)),
            const PolzaAuthSection(),
            const RouterAiAuthSection(),
          ],
        SettingsArea.profiles => [
            Card(
                child: ListTile(
              leading: Icon(Icons.hub_outlined, color: p.accent),
              title: const Text('Подключения'),
              subtitle: Text(
                  settings.currentModelId.isEmpty
                      ? 'Подключить модель'
                      : settings.currentModelId,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showArea(SettingsArea.connections),
            )),
            const SizedBox(height: 16),
            Text(
              'Выберите пресет для новых чатов. Чтобы сменить модель в открытом '
              'чате, нажмите на её название вверху.',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            ListenableBuilder(
              listenable: presets,
              builder: (context, _) {
                final active = presets.active;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.tune_rounded, color: p.muted),
                      title: const Text('Без пресета'),
                      subtitle: Text(
                        'Подключение по умолчанию, без профиля',
                        style: TextStyle(color: p.muted, fontSize: 12),
                      ),
                      trailing: active == null
                          ? Icon(Icons.check, color: p.accent)
                          : null,
                      onTap: () => presets.clearActive(),
                    ),
                    for (final pr in presets.items)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.auto_awesome, color: p.accent),
                        title: Text(
                          pr.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          pr.model.trim().isEmpty
                              ? 'Модель не задана'
                              : pr.model,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: p.muted, fontSize: 12),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (active?.id == pr.id)
                              Icon(Icons.check, color: p.accent),
                            IconButton(
                              tooltip: 'Изменить',
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: () => _openPresetEditor(pr),
                            ),
                          ],
                        ),
                        onTap: () => presets.setActive(pr.id),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              onPressed: () => _openPresetEditor(null),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Создать пресет'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _exportPresets,
              icon: const Icon(Icons.upload_outlined, size: 18),
              label: const Text('Экспорт пресетов'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _importPresets,
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Импорт пресетов'),
            ),
            const SizedBox(height: 8),
            Text(
              'Экспорт копирует JSON всех пресетов в буфер обмена без API-ключей. Импорт добавляет пресеты из JSON в буфере обмена.',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
        SettingsArea.appearance => [
            LayoutBuilder(builder: (context, constraints) {
              final two = constraints.maxWidth >= 300 &&
                  MediaQuery.textScalerOf(context).scale(14) <= 16;
              return Wrap(spacing: 8, runSpacing: 8, children: [
                for (final x in palettes)
                  SizedBox(
                    width: two
                        ? (constraints.maxWidth - 8) / 2
                        : constraints.maxWidth,
                    child: Semantics(
                      selected: p.id == x.id,
                      child: Material(
                        color: x.bg,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                              color: p.id == x.id ? p.accent : p.border,
                              width: p.id == x.id ? 2 : 1),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => settings.setPalette(x.id),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    Text('Aa',
                                        style: TextStyle(
                                            color: x.accent,
                                            fontSize: 20,
                                            fontWeight: FontWeight.w700)),
                                    const Spacer(),
                                    if (p.id == x.id)
                                      Icon(Icons.check_circle,
                                          color: x.accent, size: 19),
                                  ]),
                                  const SizedBox(height: 6),
                                  Text(x.name,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          color: x.text,
                                          fontSize: 14)),
                                ]),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]);
            }),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Шрифт текста'),
              subtitle: Text(
                settings.bodyFont,
                style: fontStyle(settings.bodyFont, size: 16, color: p.muted),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickFont(
                title: 'Шрифт текста',
                fonts: bodyFonts,
                current: settings.bodyFont,
                sample: 'Съешь ещё этих мягких французских булок',
                onPick: settings.setBodyFont,
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Шрифт кода'),
              subtitle: Text(
                settings.codeFont,
                style: fontStyle(settings.codeFont, size: 15, color: p.muted),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _pickFont(
                title: 'Шрифт кода',
                fonts: codeFonts,
                current: settings.codeFont,
                sample: 'final x = 42; // 0O 1lI',
                onPick: settings.setCodeFont,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Размер текста: ${settings.fontSizeN.value.toStringAsFixed(0)}',
              style: TextStyle(color: p.text),
            ),
            Slider(
              value: settings.fontSizeN.value.clamp(12.0, 30.0).toDouble(),
              min: 12,
              max: 30,
              divisions: 36,
              activeColor: p.accent,
              onChanged: settings.setFontSize,
              onChangeEnd: (_) => settings.saveNow(),
            ),
            Text(
              'Межстрочный интервал: ${settings.lineHeight.toStringAsFixed(2)}',
              style: TextStyle(color: p.text),
            ),
            Slider(
              value: settings.lineHeight.clamp(1.2, 2.0).toDouble(),
              min: 1.2,
              max: 2.0,
              divisions: 16,
              activeColor: p.accent,
              onChanged: settings.setLineHeight,
              onChangeEnd: (_) => settings.saveNow(),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Пример ответа',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: p.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const RichMarkdown(_sampleMd),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Размер текста также меняется щипком двумя пальцами прямо в чате.',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
          ],
        SettingsArea.chat => [
            _section(p, 'ОЗВУЧКА'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Автоозвучка ответов'),
              subtitle: Text(
                'Новые ответы модели озвучиваются автоматически',
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
              value: settings.autoTts,
              onChanged: (v) {
                settings.setAutoTts(v);
                if (!v) ttsService.stop();
              },
            ),
            Text(
              'Озвучить конкретный ответ можно кнопкой динамика рядом с кнопкой копирования. Повторное нажатие останавливает чтение.',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            _section(p, 'ЭКОНОМИКА'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Показывать стоимость ответов'),
              subtitle: Text(
                'Стоимость ответа под сообщением и суммы в списке чатов',
                style: TextStyle(color: p.muted, fontSize: 12),
              ),
              value: settings.showCost,
              onChanged: (v) => settings.setShowCost(v),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: DropdownButtonFormField<String>(
                initialValue:
                    CurrencyFormat.rubRates.containsKey(settings.currency)
                        ? settings.currency
                        : 'RUB',
                decoration: const InputDecoration(labelText: 'Валюта'),
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: 'RUB',
                    child: Text('RUB'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'USD',
                    child: Text('USD'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'EUR',
                    child: Text('EUR'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'CNY',
                    child: Text('CNY'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) settings.setCurrency(v);
                },
              ),
            ),
          ],
        SettingsArea.integrations => [
            Card(
              child: ListTile(
                leading: Icon(Icons.extension_outlined, color: p.accent),
                title: const Text('Коннекторы'),
                subtitle: Text(
                  'Готовые сервисы для поиска, чтения сайтов и документации',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const ConnectorsScreen()),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Card(
              child: ListTile(
                leading: Icon(Icons.dns_outlined, color: p.accent),
                title: const Text('MCP-серверы'),
                subtitle: Text(
                  settings.mcpEnabled
                      ? 'Управление подключениями и добавление сервера по адресу'
                      : 'Использование серверов выключено',
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: WorkspaceLinks.maybeOf(context)?.openMcp ??
                    () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => const McpScreen()),
                        ),
              ),
            ),
          ],
        SettingsArea.search => [const SearchSettingsSection()],
      };
}
