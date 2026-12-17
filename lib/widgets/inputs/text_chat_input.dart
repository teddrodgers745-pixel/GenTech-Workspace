// Copyright (c) 2026 Minkail. All rights reserved.

import 'package:flutter/material.dart';
import '../../features/workspace/workspace_links.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../app_state.dart';
import '../../features/composer/widgets/parameter_toggle.dart';
import '../../core/models/active_model_capabilities.dart';
import '../../core/search/search_controller.dart';
import '../../core/search/search_strategy.dart';
import '../../core/utils/reasoning_mapper.dart';
import '../../features/composer/widgets/reasoning_sheet.dart';
import '../../models/model_config.dart';
import '../../screens/settings_screen.dart';
import '../../theme.dart';

/// Панель текстового ввода чата: капсула с полем сообщения,
/// капсулами мышления и поиска, микрофоном, скрепкой и кнопкой отправки.
class TextChatInput extends StatefulWidget {
  final TextModelConfig config;

  /// Возможности активной модели (vision, reasoning, параметры генерации).
  final ActiveModelCapabilities capabilities;
  final TextEditingController? controller;
  final bool streaming;
  final int reasoningLevel;
  final VoidCallback? onCycleReasoning;
  final VoidCallback? onToggleSearch;
  final VoidCallback? onToggleMic;
  final VoidCallback? onAttach;
  final VoidCallback? onSend;
  final VoidCallback? onStop;

  /// Есть ли вложения в обработке: кнопка «Отправить» неактивна.
  final bool attachmentsBusy;

  const TextChatInput({
    super.key,
    this.config = const TextModelConfig(),
    required this.capabilities,
    this.controller,
    this.streaming = false,
    this.reasoningLevel = 0,
    this.onCycleReasoning,
    this.onToggleSearch,
    this.onToggleMic,
    this.onAttach,
    this.onSend,
    this.onStop,
    this.attachmentsBusy = false,
  });

  @override
  State<TextChatInput> createState() => _TextChatInputState();
}

class _TextChatInputState extends State<TextChatInput> {
  bool _expanded = false;
  TextEditingController? _internalController;

  /// Фокус поля сообщения: капсула подсвечивает обводку акцентом.
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  static const double _radius = 18;

  /// Фоны и цвета иконок/текста капсулы для каждого из шести уровней
  /// ([ReasoningLevel]): off — серый, low — голубой, medium — зелёный,
  /// high — красно-жёлтый (огонь), xhigh — красный, max — фиолетовый.
  static const List<Color> _reasoningFills = <Color>[
    Color(0xFF3A3733), // off — серый
    Color(0xFF1A3A54), // low — голубой
    Color(0xFF1B4332), // medium — зелёный
    Color(0xFF5A2612), // high — красно-жёлтый (огонь)
    Color(0xFF5C1922), // xhigh — красный
    Color(0xFF3F1D6B), // max — фиолетовый
  ];

  static const List<Color> _reasoningLevelColors = <Color>[
    Color(0xFF9E9E9E), // off — серый
    Color(0xFF38BDF8), // low — голубой
    Color(0xFF4ADE80), // medium — зелёный
    Color(0xFFFFAB40), // high — красно-жёлтый (огонь)
    Color(0xFFFF9191), // xhigh — красный
    Color(0xFFC084FC), // max — фиолетовый
  ];

  TextEditingController get _effectiveController =>
      widget.controller ?? (_internalController ??= TextEditingController());

  @override
  void dispose() {
    _focus.removeListener(_onFocusChanged);
    _focus.dispose();
    _internalController?.dispose();
    super.dispose();
  }

  /// Тап по капсуле: циклическая смена уровня размышлений ТОЛЬКО по
  /// разрешённым модели уровням ([ActiveModelCapabilities.reasoningLevels]).
  /// Дошли до конца списка — возвращаемся к первому элементу.
  /// Выбор сохраняется в настройках (settings.reasoningLevel) и применяется
  /// к следующим запросам.
  void _cycleLevel() {
    final cb = widget.onCycleReasoning;
    if (cb != null) {
      cb();
      return;
    }
    HapticFeedback.lightImpact();
    final allowed = widget.capabilities.reasoningLevels;
    if (allowed.isEmpty) return;
    final current = settings.reasoningLevel.trim().toLowerCase();
    var idx = -1;
    for (var i = 0; i < allowed.length; i++) {
      if (allowed[i].trim().toLowerCase() == current) {
        idx = i;
        break;
      }
    }
    final nextRaw = allowed[(idx + 1) % allowed.length];
    // 'none' не является сохраняемым идентификатором настроек: приводим
    // через ReasoningMapper ('none' -> 'off', xhigh/max остаются как есть).
    settings.setReasoningLevel(ReasoningMapper.fromId(nextRaw).id);
  }

  /// Эффективный уровень для показа в капсуле: сохранённый в настройках,
  /// если он разрешён модели; иначе первый разрешённый. Если модель
  /// требует размышления (mandatory: true, в списке нет 'none'/'off'),
  /// 'Off' показан не будет — выключить размышления нельзя.
  String _effectiveReasoningId(List<String> allowed) {
    final current = settings.reasoningLevel.trim().toLowerCase();
    for (final l in allowed) {
      if (l.trim().toLowerCase() == current) return l;
    }
    return allowed.first;
  }

  /// Форматирование идентификатора уровня для текста капсулы:
  /// 'off'/'none' -> 'Выкл.', 'xhigh' -> 'X-High', 'max' -> 'Max';
  /// неизвестные значения — с заглавной первой буквы.
  String formatReasoningLabel(String id) {
    if (widget.capabilities.suggestedEfforts && id == 'off') return 'Авто';
    switch (id.trim().toLowerCase()) {
      case 'off':
      case 'none':
        return 'Выкл.';
      case 'low':
        return 'Low';
      case 'medium':
        return 'Medium';
      case 'high':
        return 'High';
      case 'xhigh':
        return 'X-High';
      case 'max':
        return 'Max';
    }
    final t = id.trim();
    if (t.isEmpty) return 'Выкл.';
    return '${t[0].toUpperCase()}${t.substring(1)}';
  }

  /// Долгое нажатие по капсуле: шторка со слайдером уровней размышлений.
  /// Список позиций — уровни, которые разрешает активная модель
  /// ([ActiveModelCapabilities.reasoningLevels]); выбор сохраняется
  /// в настройках (settings.reasoningLevel).
  void _openReasoningSheet() {
    HapticFeedback.lightImpact();
    final levels = ReasoningMapper.levelsFromNames(
      widget.capabilities.reasoningLevels,
    );
    showReasoningSheet(
      context,
      levels: levels.isEmpty
          ? const <ReasoningLevel>[
              ReasoningLevel.off,
              ReasoningLevel.low,
              ReasoningLevel.medium,
              ReasoningLevel.high,
              ReasoningLevel.xhigh,
              ReasoningLevel.max,
            ]
          : levels,
      currentId: settings.reasoningLevel,
      suggestedEfforts: widget.capabilities.suggestedEfforts,
    );
  }

  /// Тап по капсуле «Поиск». Логика по режиму из настроек
  /// (settings.searchMode):
  ///  - off — капсула серая, поиск НЕ включается: SnackBar с подсказкой
  ///    и кнопкой «Настроить» (переход в экран настроек);
  ///  - любой другой режим — переключение локального флага текущего
  ///    чата (ярко-синяя капсула <-> бледно-синяя).
  void _handleToggleSearch() {
    HapticFeedback.lightImpact();
    final nativeSupported = widget.capabilities.supportsNativeSearch;
    final mode = SearchModes.fromId(settings.searchMode);
    // Модель умеет нативный поиск, а режим в настройках выключен:
    // автоматически включаем режим native — капсула сразу активна.
    if (nativeSupported && mode == SearchMode.off) {
      settings.setSearchMode(SearchMode.native.id);
    }
    if (mode == SearchMode.off && !nativeSupported) {
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      final controller = messenger.showSnackBar(
        SnackBar(
          content: const Text('Выберите режим поиска в настройках'),
          duration: const Duration(seconds: 3),
          action: SnackBarAction(
            label: 'Настроить',
            onPressed: _openSearchSettings,
          ),
        ),
      );
      // Страховка автоскрытия: у SnackBar с действием внутренний таймер
      // на ряде устройств не срабатывает — закрываем принудительно.
      Future<void>.delayed(const Duration(seconds: 3), () {
        try {
          controller.close();
        } catch (_) {}
      });
      return;
    }
    chatSearch.setEnabled(!chatSearch.enabled);
    if (mounted) setState(() {});
    widget.onToggleSearch?.call();
  }

  /// Переход в настройки (секция «Поиск» находится на экране настроек).
  void _openSearchSettings() {
    SettingsScreen.open(context, SettingsArea.search);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final p = settings.palette;
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 4),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 160),
            alignment: Alignment.bottomCenter,
            clipBehavior: Clip.none,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOut,
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(_radius),
                border: Border.all(
                  color: _focus.hasFocus
                      ? p.accent.withValues(alpha: 0.45)
                      : p.border,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 15,
                    spreadRadius: 1,
                  ),
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 14,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              clipBehavior: Clip.none,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_expanded)
                    Align(
                        alignment: Alignment.centerLeft,
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (widget.capabilities.reasoning &&
                                widget.capabilities.reasoningLevels.isNotEmpty)
                              _reasoningCapsule(p),
                            _searchCapsule(p),
                          ],
                        )),
                  TextField(
                    controller: _effectiveController,
                    focusNode: _focus,
                    keyboardType: TextInputType.multiline,
                    textCapitalization: TextCapitalization.sentences,
                    cursorColor: p.accent,
                    style: fontStyle(
                      settings.bodyFont,
                      size: 16,
                      color: p.text,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: false,
                      hintText: 'Сообщение',
                      hintStyle: TextStyle(color: p.muted),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                    ),
                    minLines: 1,
                    maxLines: 6,
                  ),
                  const SizedBox(height: 6),
                  OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    overflowAlignment: OverflowBarAlignment.end,
                    overflowSpacing: 6,
                    children: [
                      ParameterToggle(
                        icon: Icons.tune_rounded,
                        summary: _expanded
                            ? 'Скрыть'
                            : [
                                if (widget.capabilities.reasoning &&
                                    widget.capabilities.reasoningLevels
                                        .isNotEmpty)
                                  'Мышление · ${formatReasoningLabel(_effectiveReasoningId(widget.capabilities.reasoningLevels))}',
                                if (chatSearch.enabled) 'Поиск',
                                if (!chatSearch.enabled &&
                                    (!widget.capabilities.reasoning ||
                                        widget.capabilities.reasoningLevels
                                            .isEmpty))
                                  'Параметры',
                              ].join(' · '),
                        expanded: _expanded,
                        onTap: () => setState(() => _expanded = !_expanded),
                      ),
                      // ПРАВАЯ ГРУППА: [Скрепка] -> [Микрофон] -> [Отправить]
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.config.supportsAttachments) ...[
                            _attachButton(p),
                            const SizedBox(width: 2),
                          ],
                          _micButton(p),
                          const SizedBox(width: 8),
                          Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: _sendButton(p),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _attachButton(Palette p) {
    return IconButton(
      tooltip: 'Прикрепить файл',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      visualDensity: VisualDensity.compact,
      iconSize: 24,
      icon: Icon(Icons.attach_file, size: 24, color: p.muted),
      onPressed: widget.streaming ? null : widget.onAttach,
    );
  }

  Widget _micButton(Palette p) {
    return IconButton(
      tooltip: 'Голосовой ввод',
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      visualDensity: VisualDensity.compact,
      iconSize: 24,
      icon: Icon(Icons.mic, size: 24, color: p.muted),
      onPressed: widget.streaming ? null : widget.onToggleMic,
    );
  }

  Widget _sendButton(Palette p) {
    // Отправка недоступна, пока хоть одно вложение обрабатывается.
    final canSend = widget.onSend != null && !widget.attachmentsBusy;
    return IconButton.filled(
      tooltip: widget.streaming ? 'Остановить' : 'Отправить',
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed:
          widget.streaming ? widget.onStop : (canSend ? widget.onSend : null),
      style: IconButton.styleFrom(
        backgroundColor: p.accent,
        foregroundColor: p.onAccent,
        disabledBackgroundColor: p.accent.withValues(alpha: 0.35),
        shape: const CircleBorder(),
      ),
      icon: Icon(
        widget.streaming ? Icons.stop_rounded : Icons.arrow_upward_rounded,
        size: 26,
      ),
    );
  }

  Widget _buildReasoningIcon(ReasoningLevel level, Color levelColor) {
    final raw = level.iconWidget;
    Widget icon;
    if (level == ReasoningLevel.high) {
      final baseChild = raw is Icon
          ? Icon(
              Icons.local_fire_department_rounded,
              size: 24,
              color: levelColor,
            )
          : SizedBox(
              width: 24,
              height: 24,
              child: FittedBox(fit: BoxFit.contain, child: raw),
            );
      icon = ShaderMask(
        shaderCallback: (bounds) => const LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[Color(0xFFFF3D00), Color(0xFFFFEA00)],
        ).createShader(bounds),
        blendMode: BlendMode.srcIn,
        child: baseChild,
      );
    } else if (raw is Icon) {
      icon = Icon(
        raw.icon ?? Icons.psychology_outlined,
        size: 24,
        color: levelColor,
      );
    } else {
      icon = ColorFiltered(
        colorFilter: ColorFilter.mode(levelColor, BlendMode.srcIn),
        child: SizedBox(
          width: 24,
          height: 24,
          child: FittedBox(fit: BoxFit.contain, child: raw),
        ),
      );
    }
    return SizedBox(
      width: 24,
      height: 24,
      child: Center(child: icon),
    );
  }

  Widget _reasoningCapsule(Palette p) {
    // Модель не поддерживает reasoning (список уровней пуст):
    // капсула «Мышление» полностью скрывается.
    final allowed = widget.capabilities.reasoningLevels;
    final effectiveId = _effectiveReasoningId(allowed);
    final label = formatReasoningLabel(effectiveId);
    final level = ReasoningMapper.fromId(effectiveId);
    final inactive = level == ReasoningLevel.off;
    final fill = inactive ? p.card : _reasoningFills[level.index];
    final levelColor = inactive ? p.muted : _reasoningLevelColors[level.index];
    final Widget leading = _buildReasoningIcon(level, levelColor);
    return Tooltip(
      message:
          'Уровень размышлений: $label (тап — сменить, удержание — подробно)',
      child: InkWell(
        borderRadius: BorderRadius.circular(_radius),
        onTap: widget.streaming ? null : _cycleLevel,
        onLongPress: widget.streaming ? null : _openReasoningSheet,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          height: 36,
          constraints: const BoxConstraints(minWidth: 112),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(_radius),
            border: Border.all(color: levelColor.withValues(alpha: 0.35)),
            boxShadow: inactive
                ? null
                : [
                    BoxShadow(
                      color: fill.withValues(alpha: 0.35),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              leading,
              const SizedBox(width: 6),
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                  color: levelColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _searchCapsule(Palette p) {
    final nativeSupported = widget.capabilities.supportsNativeSearch;
    final configuredMode = SearchModes.fromId(settings.searchMode);
    // Модель с нативным поиском: капсула активна, даже если в настройках
    // режим не выбран — при тапе режим native включается автоматически.
    final available = configuredMode != SearchMode.off || nativeSupported;
    final on = available && chatSearch.enabled;
    final Color fill;
    final Color content;
    final Color borderColor;
    if (!available) {
      // Состояние 1: SearchMode.off — серая неактивная капсула.
      fill = p.card;
      content = p.muted;
      borderColor = p.border;
    } else if (configuredMode == SearchMode.native || (nativeSupported && on)) {
      // Состояние 2: режим native либо поиск включён в чате — активная.
      fill = p.accent;
      content = p.onAccent;
      borderColor = p.accent;
    } else {
      // Состояние 3: режим настроен, но временно отключён для чата.
      fill = p.accent.withValues(alpha: 0.14);
      content = p.accent;
      borderColor = p.accent.withValues(alpha: 0.45);
    }
    return InkWell(
      borderRadius: BorderRadius.circular(_radius),
      onTap: widget.streaming ? null : _handleToggleSearch,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(_radius),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              'assets/icons/search.svg',
              width: 20,
              height: 20,
              colorFilter: ColorFilter.mode(content, BlendMode.srcIn),
            ),
            const SizedBox(width: 6),
            Text(
              nativeSupported ? 'Встроенный поиск' : 'Поиск',
              maxLines: 1,
              style: TextStyle(
                fontSize: 13,
                height: 1.2,
                fontWeight: FontWeight.w700,
                color: content,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
