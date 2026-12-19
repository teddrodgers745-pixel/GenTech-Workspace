// Copyright (c) 2026 Minkail. All rights reserved.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../features/workspace/workspace_links.dart';
import '../core/generation/model_type_override_store.dart';
import '../models.dart';
import '../theme.dart';

/// Шторка «Быстрый доступ»: список моделей из пресетов и общих настроек
/// и секция «Тип модели» — ручной override типа активной модели
/// (Авто / Текст / Изображение / Видео), сохраняемый в SharedPreferences.
class QuickAccessSheet extends StatefulWidget {
  /// Вызывается после сохранения override типа: экран чата переразрешает
  /// тип активной модели, не дожидаясь следующей пересборки.
  final void Function(String modelId)? onTypeChanged;

  final bool forChat;

  const QuickAccessSheet({super.key, this.onTypeChanged, this.forChat = false});

  @override
  State<QuickAccessSheet> createState() => _QuickAccessSheetState();
}

class _QuickAccessSheetState extends State<QuickAccessSheet> {
  /// Активная модель: к ней применяется override типа.
  late final String _selected;
  ChatModel get _current => widget.forChat ? store.model : defaultChatModel;

  /// Текущий override ('auto' — не задан, работает автораспознавание).
  String _type = ModelTypes.auto;

  @override
  void initState() {
    super.initState();
    _selected = _current.modelId;
    _loadType();
  }

  Future<void> _loadType() async {
    final t = await ModelTypeOverrideStore.instance.loadOverride(_selected);
    if (!mounted || t == null) return;
    setState(() => _type = t);
  }

  Future<void> _pickModel(ChatModel choice) async {
    if (widget.forChat) {
      await store.selectModel(choice);
    } else if (choice.presetId.isNotEmpty) {
      await presets.setActive(choice.presetId);
    } else if (choice.modelId == settings.model.trim()) {
      await presets.clearActive();
    } else {
      await presets.setActive(PresetStore.defaultPresetId);
    }
    if (mounted) Navigator.pop(context);
  }

  /// Сохранение override типа; «Авто» удаляет override из хранилища.
  Future<void> _setType(String t) async {
    setState(() => _type = t);
    final id = _selected.trim();
    if (id.isEmpty) return;
    if (t == ModelTypes.auto) {
      await ModelTypeOverrideStore.instance.clear(id);
    } else {
      await ModelTypeOverrideStore.instance.save(id, t);
    }
    widget.onTypeChanged?.call(id);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[settings, presets]),
      builder: (context, _) {
        final p = settings.palette;
        final links = WorkspaceLinks.maybeOf(context);
        final current = _current;
        final models = <ChatModel>{
          current,
          defaultChatModel,
          for (final pr in presets.items) modelForPreset(pr),
          modelForPreset(null),
        }..removeWhere((m) => m.modelId.isEmpty);

        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Text(
                    'Быстрый доступ',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: p.text,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                      widget.forChat
                          ? 'Модель только для этого чата'
                          : 'Модель для новых чатов',
                      style: TextStyle(color: p.muted, fontSize: 13)),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.zero,
                    children: [
                      if (models.isEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                          child: Text(
                            'Моделей пока нет. Задайте модель в настройках провайдера.',
                            style: TextStyle(color: p.muted, fontSize: 13),
                          ),
                        )
                      else
                        for (final m in models)
                          ListTile(
                            dense: true,
                            title: Text(
                              m.modelId.replaceFirst(
                                RegExp(r'^models/', caseSensitive: false),
                                '',
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14,
                                color: p.text,
                                fontFamily: 'JetBrains Mono',
                                fontFamilyFallback: const ['monospace'],
                              ),
                            ),
                            subtitle: m.presetId.isNotEmpty
                                ? Text(
                                    presetForModel(m)?.name ?? 'Профиль удалён',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)
                                : switch (m.connectionId) {
                                    'polza' => const Text('Polza AI'),
                                    'routerai' => const Text('RouterAI'),
                                    _ => null,
                                  },
                            trailing: m == current
                                ? Icon(Icons.check, size: 18, color: p.accent)
                                : null,
                            onTap: () => _pickModel(m),
                          ),
                      if (links != null)
                        ListTile(
                          leading: Icon(Icons.hub_outlined, color: p.accent),
                          title: const Text('Подключения'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () {
                            Navigator.pop(context);
                            links.openSettings(SettingsArea.connections);
                          },
                        ),
                      _typeSection(p),
                      _streamSection(p),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Поток относится к выбранному профилю, который может отличаться
  /// от используемого для новых диалогов.
  Widget _streamSection(Palette p) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'ГЕНЕРАЦИЯ',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: p.accent,
            ),
          ),
        ),
        SwitchListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          title: const Text('Поток (Stream)'),
          subtitle: Text(
            'Ответ приходит по частям по мере генерации. '
            'Модели без поддержки стриминга получают stream: false '
            'автоматически.',
            style: TextStyle(color: p.muted, fontSize: 12, height: 1.35),
          ),
          value: presetForModel(_current)?.stream ?? true,
          onChanged:
              _current.presetId.isNotEmpty && presetForModel(_current) == null
                  ? null
                  : (v) => presets.updateStreamFor(_current, v),
        ),
      ],
    );
  }

  /// Секция «Тип модели»: четыре чипа — Авто / Текст / Изображение / Видео.
  Widget _typeSection(Palette p) {
    final id = _selected.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'ТИП МОДЕЛИ',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.6,
              color: p.accent,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: id.isEmpty
              ? Text(
                  'Модель не выбрана — тип задаётся после выбора модели.',
                  style: TextStyle(color: p.muted, fontSize: 12.5),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Ручной тип для модели «$id». «Авто» — тип определяется '
                      'автоматически по каталогу и параметрам.',
                      style: TextStyle(
                        color: p.muted,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _typeChip('Авто', ModelTypes.auto, p),
                        _typeChip('Текст', ModelTypes.text, p),
                        _typeChip('Изображение', ModelTypes.image, p),
                        _typeChip('Видео', ModelTypes.video, p),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _typeChip(String label, String value, Palette p) {
    final selected = _type == value;
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _setType(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color:
              selected ? p.accent.withValues(alpha: 0.16) : Colors.transparent,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: selected ? p.accent : p.border,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              Icon(Icons.check_rounded, size: 15, color: p.accent),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: selected ? p.accent : p.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
