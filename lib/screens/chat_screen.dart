// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../app_state.dart';
import '../core/auth/polza_auth_service.dart';
import '../core/providers/polza_api.dart';
import '../core/models/active_model_capabilities.dart';
import '../core/storage.dart';
import '../core/mcp_registry.dart';
import '../core/search/search_controller.dart';
import '../models.dart';
import '../models/attachment_draft.dart';
import '../models/model_config.dart';
import '../models/tool.dart';
import '../core/generation/active_model_controller.dart';
import '../core/generation/search_capability_resolver.dart';
import '../core/generation/chat_media_jobs.dart';
import '../core/generation/async_job_executor.dart';
import '../core/models/media_pricing.dart';
import '../core/utils/currency_format.dart';
import '../core/catalog/provider_catalog_service.dart';
import '../core/models/gen_error.dart';
import '../core/models/gen_error_mapper.dart';
import '../core/generation/generation_request.dart';
import '../core/generation/images_api_executor.dart';
import '../core/models/cost_estimate.dart';
import '../core/models/message_part.dart';
import '../core/models/model_info.dart';
import '../core/providers/heuristic_rules.dart';
import '../core/generation/artifact_repository.dart';
import '../core/generation/curated_parameter_catalog.dart';
import '../core/generation/model_type_override_store.dart';
import '../core/models/artifact.dart';
import '../core/utils/file_block_extractor.dart';
import '../core/generation/parameter_translator.dart';
import '../core/generation/parameter_validation_exception.dart';
import '../core/generation/user_param_override_store.dart';
import '../core/models/generation_schema.dart';
import '../core/models/param_spec.dart';
import '../features/composer/modes/image_gen_mode.dart';
import '../core/models/model_presets.dart';
import '../core/utils/reasoning_mapper.dart';
import '../services/chat_service.dart';
import '../services/chat_connectors.dart';
import '../widgets/tool_consent.dart';
import '../services/tts_service.dart';
import '../theme.dart';
import '../features/composer/adaptive_chat_input_bar.dart';
import '../widgets/attachment_strip.dart';
import '../widgets/message_view.dart';
import '../widgets/theme_toggle_action.dart';
import 'history_drawer.dart';
import '../core/access/workspace_access.dart';
import '../features/access/access_screen.dart';
import 'quick_access_sheet.dart';
import 'settings_screen.dart';

/// Подключение, восстановленное из снимка для повтора: адрес, ключ и
/// модель именно того запроса, а не текущего выбора пользователя.
class _RetryConn {
  final String baseUrl;
  final String apiKey;
  final String model;

  const _RetryConn({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
  });
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, this.initialDraft = ''});
  final String initialDraft;

  @override
  State<ChatScreen> createState() => ChatScreenState();
}

class ChatScreenState extends State<ChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  final ChatService _chatService = ChatService();

  // Щипок двумя пальцами меняет размер шрифта, а не масштаб картинки.
  final Map<int, Offset> _pts = {};
  double _startDist = 0;
  double _startSize = 17;
  bool _pinching = false;

  bool _textStreaming = false;
  bool _preparing = false;
  int _submission = 0;
  bool get _streaming => _textStreaming || mediaJobs.busy(store.current);

  /// Пользователь у нижнего края списка: автоскролл при стриминге
  /// разрешён, кнопка «Вниз» скрыта.
  bool _atBottom = true;

  /// Пользователь листал вверх: автоскролл стриминга заблокирован,
  /// показывается кнопка «Вниз». Сбрасывается при отправке сообщения,
  /// тапе по «Вниз» либо когда пользователь сам долистал до низа.
  bool _userScrolledUp = false;
  Timer? _uiTimer;

  /// Выбранная пропорция изображения/видео. Пустая строка — дефолт
  /// определит каталог модели; панель ввода сразу перезапишет
  /// выбранным значением из каталога.
  String _aspectRatio = '';

  /// Выбранная длительность видео в секундах (режим генерации видео).
  int? _videoDuration;

  /// Выбранное разрешение и качество генерации (чипсы панели ввода);
  /// null — не выбрано (поле в запрос не отправляется).
  String? _mediaResolution;
  String? _mediaQuality;

  /// Вложения, ожидающие отправки (файлы и картинки) со статусами
  /// обработки: сжатие изображений выполняется в изоляте.
  final List<AttachmentDraft> _attachments = [];

  ModelConfig get _currentConfig {
    final modelId = store.model.modelId.toLowerCase();
    final caps = _activeModel.current;
    if (modelId.contains('live') ||
        modelId.contains('native-audio') ||
        caps.kind == ActiveModelKind.live) {
      return const LiveVoiceModelConfig();
    }
    if (_effectiveModelType == ModelTypes.image ||
        caps.kind == ActiveModelKind.image ||
        _isImageModel(modelId)) {
      final catalogRatios = caps.params?.aspectRatios ?? const <String>[];
      return ImageGenModelConfig(
        availableAspectRatios: catalogRatios.isNotEmpty
            ? catalogRatios
            : <String>[
                for (final c in ImageGenMode.aspectRatios) c.id,
              ],
      );
    }
    return TextModelConfig(
      supportsAttachments: true,
      supportsWebSearch:
          settings.webSearchMode != 'off' || settings.searchMode != 'off',
    );
  }

  /// Эффективный тип модели: ручной override пользователя, затем вид
  /// из [ActiveModelController] (каталог параметров и эвристики), затем авто.
  String get _effectiveModelType {
    if (_modelType == ModelTypes.video || _modelType == ModelTypes.image) {
      return _modelType;
    }
    switch (_activeModel.current.kind) {
      case ActiveModelKind.video:
        return ModelTypes.video;
      case ActiveModelKind.image:
        return ModelTypes.image;
      default:
        break;
    }
    final rawId = store.model.modelId;
    if (ActiveModelController.isHeuristicVideo(rawId)) {
      return ModelTypes.video;
    }
    if (ActiveModelController.isHeuristicImage(rawId)) {
      return ModelTypes.image;
    }
    return _modelType.isNotEmpty ? _modelType : ModelTypes.text;
  }

  /// Модель-картинка: маршрут генерации изображений по эвристике
  /// (dall-e, flux, imagen и т.п.). Каталог провайдера имеет приоритет,
  /// но здесь он недоступен — эвристика консервативна и безопасна.
  static bool _isImageModel(String modelId) =>
      ActiveModelController.isHeuristicImage(modelId) ||
      HeuristicRules.inferRoute(HeuristicRules.normalize(modelId)) ==
          GenerationRoute.imageGeneration;

  /// Эффективный тип активной модели ('text'/'image'/'video') для панели
  /// ввода; '' — ещё не разрешён. Обновляется при смене модели и override.
  String _modelType = '';

  /// Модель, для которой разрешён [_modelType] (защита от гонки await).
  String _typeFor = '';

  /// Хранилище пользовательских override параметров модели.
  late final UserParamOverrideStore _overrideStore;

  /// Реактивный контроллер «что умеет активная модель».
  late final ActiveModelController _activeModel;

  @override
  void initState() {
    super.initState();
    _input.text = widget.initialDraft;
    // Умный автоскролл: следим, находится ли пользователь у нижнего края.
    _scroll.addListener(_onScroll);
    // Восстановление незавершённых видео-задач после перезапуска приложения.
    unawaited(mediaJobs.restoreOnce());
    // Контроллер возможностей активной модели: параметры, vision, reasoning.
    _overrideStore = UserParamOverrideStore();
    _activeModel = ActiveModelController(
      presetController: presets,
      chatConnection: () => store.model.connectionId,
      overrides: _overrideStore,
      supportsNativeSearch: SearchCapabilityResolver.supportsNativeSearch,
    );
    // Смена активной модели (пресет либо общие настройки) -> переопределение
    // эффективного типа модели для панели ввода.
    _lastPaletteId = settings.paletteId;
    settings.addListener(_onSettingsChanged);
    presets.addListener(_onConfigChanged);
    providerCatalog.addListener(_onConfigChanged);
    store.addListener(_onChatChanged);
    _onConfigChanged();
  }

  late String _lastPaletteId;

  void _onSettingsChanged() {
    // setPalette notifies synchronously. Repaint via ListenableBuilder without
    // re-resolving the model or changing the current search mode.
    if (_lastPaletteId != settings.paletteId) {
      _lastPaletteId = settings.paletteId;
      return;
    }
    _onConfigChanged();
  }

  ChatModel? _resolvedSelection;
  int _configRevision = 0;

  void _onChatChanged() {
    if (_resolvedSelection != store.model) _onConfigChanged();
  }

  void _onConfigChanged() {
    final selection = store.model;
    final modelId = selection.modelId;
    _configRevision++;
    if (_resolvedSelection != selection) {
      _resolvedSelection = selection;
      _modelType = '';
      // Смена модели: все выбранные медиа-параметры не должны переживать
      // смену модели. Панель ввода заново сообщит дефолты из каталога.
      // Пустая строка означает «пусть тело запроса возьмёт дефолт модели».
      _aspectRatio = '';
      _videoDuration = null;
      _mediaResolution = null;
      _mediaQuality = null;
    }
    _resolveType(modelId, force: true);
    _syncActiveModel(modelId);
  }

  /// Реактивная синхронизация контроллера текущей моделью без мутации
  /// PresetStore: при переключении пресета подтягиваются параметры
  /// (aspectRatios, durations) именно модели выбранного пресета.
  Future<void> _syncActiveModel(String modelId) async {
    final revision = _configRevision;
    final id = modelId.trim();
    var reasoning = _heuristicReasoning(id);
    if (!reasoning) {
      try {
        final ps = await ModelPresets.load();
        reasoning = ps.forModel(id)?.reasoning ?? false;
      } catch (_) {
        // Пресеты недоступны — остаётся эвристика.
      }
    }
    if (!mounted || revision != _configRevision) return;
    try {
      await _activeModel.syncModel(
        id,
        vision: _heuristicVision(id),
        reasoning: reasoning,
      );
    } catch (_) {
      // Каталог недоступен — контроллер останется с пустыми параметрами.
    }
    if (mounted) setState(() {});
  }

  /// Принимает ли модель изображения на вход (по эвристике).
  static bool _heuristicVision(String modelId) {
    final id = HeuristicRules.normalize(modelId);
    return HeuristicRules.inferInputModalities(id).contains(Modality.image);
  }

  /// Умеет ли модель размышлять (по эвристике).
  static bool _heuristicReasoning(String modelId) =>
      HeuristicRules.inferSupportsReasoning(HeuristicRules.normalize(modelId));

  /// Эффективный тип активной модели для панели ввода.
  Future<void> _resolveType(String modelId, {bool force = false}) async {
    final id = modelId.trim();
    if (!force && id == _typeFor) return;
    _typeFor = id;
    final revision = _configRevision;
    String t;
    try {
      t = await ModelTypeOverrideStore.instance.effectiveType(id);
    } catch (_) {
      t = ModelTypes.text;
    }
    if (!mounted || revision != _configRevision || _typeFor != id) return;
    setState(() => _modelType = t);
  }

  @override
  void dispose() {
    settings.removeListener(_onSettingsChanged);
    presets.removeListener(_onConfigChanged);
    providerCatalog.removeListener(_onConfigChanged);
    store.removeListener(_onChatChanged);
    _activeModel.dispose();
    _uiTimer?.cancel();
    _chatService.cancel();
    ttsService.stop();
    _input.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  // ---------- щипок ----------

  double _dist() {
    final v = _pts.values.toList();
    return (v[0] - v[1]).distance;
  }

  void _down(PointerDownEvent e) {
    _pts[e.pointer] = e.position;
    if (_pts.length == 2) {
      _startDist = _dist();
      _startSize = settings.fontSizeN.value;
      setState(() => _pinching = true);
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pts.containsKey(e.pointer)) return;
    _pts[e.pointer] = e.position;
    if (_pinching && _pts.length == 2 && _startDist > 20) {
      settings.setFontSize(_startSize * (_dist() / _startDist));
    }
  }

  void _up(PointerEvent e) {
    _pts.remove(e.pointer);
    if (_pinching && _pts.length < 2) {
      setState(() => _pinching = false);
      settings.saveNow();
    }
  }

  // ---------- прокрутка ----------

  /// Слушатель ScrollController: в пределах 80 пикселей от нижнего края
  /// пользователь считается «на дне» — автоскролл разрешён; выше —
  /// автоскролл отключается и появляется кнопка «Вниз». setState
  /// вызывается только при изменении значения, чтобы не дёргать
  /// интерфейс на каждый тик прокрутки.
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final atBottom = pos.pixels >= pos.maxScrollExtent - 80;
    if (atBottom != _atBottom) {
      setState(() => _atBottom = atBottom);
    }
  }

  /// Слушатель пользовательской прокрутки (UserScrollNotification):
  /// листание вперёд (палец тянется вниз по экрану — список уходит вверх)
  /// блокирует автоскролл; долистывание назад до низа (в пределах
  /// 20 пикселей от maxScrollExtent) снова включает автоскролл.
  bool _onUserScroll(UserScrollNotification notification) {
    switch (notification.direction) {
      case ScrollDirection.forward:
        if (!_userScrolledUp) {
          setState(() => _userScrolledUp = true);
        }
      case ScrollDirection.reverse:
        if (_userScrolledUp &&
            _scroll.hasClients &&
            _scroll.position.pixels >=
                _scroll.position.maxScrollExtent - 20) {
          setState(() => _userScrolledUp = false);
        }
      case ScrollDirection.idle:
        break;
    }
    return false;
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  bool get isChatTopmost {
    final route = ModalRoute.of(context);
    return route != null && route.isCurrent && !route.willHandlePopInternally;
  }

  bool get workspaceBusy => _preparing || _textStreaming || _attachments.isNotEmpty;

  bool openFromWorkspace(Chat? chat, String draft, {String? projectId}) {
    if (workspaceBusy) return false;
    if (chat == null) { store.startNew(projectId: projectId); } else { store.open(chat); }
    _input.text = draft;
    _opened();
    return true;
  }

  void refreshWorkspaceModel() => _onConfigChanged();

  /// Home submits text via the existing chat pipeline. Media requests retain
  /// their draft so the user can inspect resolution, duration and price first.
  Future<void> sendTextFromWorkspace(String draft) async {
    if (!mounted || workspaceBusy || _input.text.trim() != draft) return;
    final cfg = chatConfig();
    if (cfg.apiKey.trim().isEmpty || cfg.model.trim().isEmpty) {
      _snack('Подключите модель. Запрос сохранён в поле ввода.');
      return;
    }
    String type;
    try {
      type = await ModelTypeOverrideStore.instance.effectiveType(cfg.model.trim());
    } catch (_) {
      if (mounted) _snack('Не удалось определить тип модели. Запрос сохранён.');
      return;
    }
    final active = chatConfig();
    if (!mounted || workspaceBusy || _input.text.trim() != draft ||
        active.model != cfg.model || active.apiKey != cfg.apiKey ||
        active.baseUrl != cfg.baseUrl) return;
    if (type != ModelTypes.text) return;
    await _send();
  }

  void _opened() {
    _atBottom = true;
    _userScrolledUp = false;
    _toEnd();
  }

  void _scheduleUi() {
    if (_uiTimer != null) return;
    _uiTimer = Timer(const Duration(milliseconds: 60), () {
      _uiTimer = null;
      if (!mounted) return;
      setState(() {});
      // Приход новых токенов: если пользователь у дна — держим список
      // прижатым к нижнему краю (после того, как кадр перестроится).
      // Если пользователь листал вверх (_userScrolledUp), автоскролл
      // не выполняется — экран не уносится вниз.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_userScrolledUp) return;
        if (_atBottom && _scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    });
  }

  void _snack(String text) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(text),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Шторка «Быстрый доступ»: список моделей из пресетов и общих настроек
  /// плюс секция «Тип модели» — ручной override типа активной модели.
  void _openQuickAccess() {
    if (_preparing || _textStreaming) return;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => QuickAccessSheet(
        forChat: true,
        onTypeChanged: (_) => _onConfigChanged(),
      ),
    );
  }

  Future<void> _attach() async {
    if (_streaming) return;
    try {
      final media = _effectiveModelType==ModelTypes.image || _effectiveModelType==ModelTypes.video;
      final res = await FilePicker.platform.pickFiles(
        type: media ? FileType.image : FileType.any, allowMultiple:true,
      );
      if (!mounted) return;
      if (res == null) return;
      final fresh =
          res.files.where((f) => f.path != null && f.path!.isNotEmpty).toList();
      if (fresh.isEmpty) {
        _snack('Файлы недоступны для чтения');
        return;
      }
      // Каждое вложение проходит обработку: изображения сжимаются
      // в изоляте, статус виден в чипе вложения.
      final drafts = <AttachmentDraft>[
        for (final f in fresh) AttachmentDraft(file: File(f.path!)),
      ];
      setState(() => _attachments.addAll(drafts));
      for (final d in drafts) {
        final done = await processAttachment(d);
        if (!mounted) return;
        final i = _attachments.indexOf(d);
        if (i < 0) continue;
        setState(() => _attachments[i] = done);
        final st = done.status;
        if (st == AttachmentStatus.failed || st == AttachmentStatus.tooLarge) {
          _snack(done.error ?? 'Не удалось обработать файл');
        }
      }
    } catch (_) {
      if (mounted) _snack('Не удалось открыть выбор файлов');
    }
  }

  // ---------- уровень размышлений ----------

  /// Циклическая смена уровня размышлений только по поддерживаемым моделью
  /// базовым уровням (off -> medium -> high -> off). Если модель не
  /// поддерживает размышления, уровень принудительно остаётся off.
  void _cycleReasoning() {
    final caps = _activeModel.current;
    if (!caps.reasoning) {
      settings.setReasoningLevel(ReasoningLevel.off.id);
      return;
    }
    HapticFeedback.lightImpact();
    final allowed = ReasoningMapper.levelsFromNames(caps.reasoningLevels);
    final current = ReasoningMapper.fromId(settings.reasoningLevel);
    final next = allowed.isNotEmpty
        ? allowed[(allowed.indexOf(current) + 1) % allowed.length]
        : current.next();
    settings.setReasoningLevel(next.id);
  }

  // ---------- отправка ----------

  bool _allowRequest() {
    if (!workspaceAccess.canGenerate) {
      AccessScreen.open(context);
      return false;
    }
    if (!hasModelSession(store.model)) {
      _snack('Подключите Polza AI или RouterAI и выберите модель в быстром доступе.');
      return false;
    }
    return true;
  }

  Future<void> _send() async {
    if (!_allowRequest()) return;
    if (_preparing || _streaming) return;
    final submission = ++_submission;
    _preparing = true;
    try {
      await _prepareRequest();
    } finally {
      if (_submission == submission) _preparing = false;
    }
  }

  bool _attachmentsMatch(List<PickedFileRef> files) =>
      files.length == _attachments.length &&
      files.asMap().entries.every((e)=>e.value.path==_attachments[e.key].file.path);

  Future<void> _prepareRequest() async {
    final txt = _input.text.trim();
    final hasReady =
        _attachments.any((a) => a.status == AttachmentStatus.ready);
    if ((txt.isEmpty && !hasReady) || _streaming) return;
    if (_attachments.any((a) => a.isBusy)) return;
    if (chatConfig().apiKey.isEmpty || store.model.modelId.isEmpty) {
      _snack('Проверьте подключение или выберите модель в быстром доступе');
      return;
    }

    final existing = store.current;
    if (existing != null) store.pinModel(existing);
    final selection = store.model;
    final token = chatConfig().apiKey;
    bool stillCurrent() => mounted && store.current == existing &&
        store.model == selection && chatConfig().apiKey == token && _allowRequest();
    final modelId = selection.modelId;
    String genType;
    try {
      genType = await ModelTypeOverrideStore.instance.effectiveType(modelId);
    } catch (_) {
      if (!mounted) return;
      await _addGenErrorBubble(
        'Не удалось определить тип модели по каталогу. '
        'Обновите каталог и повторите запрос.',
      );
      return;
    }
    if (!mounted) return;

    var references = <String>[];
    if ((genType==ModelTypes.image || genType==ModelTypes.video) && _attachments.isNotEmpty) {
      final host=Uri.tryParse(chatConfig().baseUrl)?.host;
      if(!{'routerai.ru','polza.ai'}.contains(host) &&
          !(host=='openrouter.ai' && genType==ModelTypes.image)) {
        _snack('Для этого подключения передача изображений не настроена.');
        return;
      }
      if (_attachments.any((a)=>!a.isReady || !{'jpg','jpeg','png','webp'}.contains(attachmentExtension(a.file.path)))) {
        _snack('Для генерации прикрепите изображение JPEG, PNG или WebP.');
        return;
      }
      final files = [for(final a in _attachments) PickedFileRef(attachmentName(a.file.path),a.file.path)];
      final parts=await ChatService.buildUserContent('',files);
      if(!mounted) return;
      if(parts is List) {
        references=[for(final entry in parts) if(entry['type']=='image_url') entry['image_url']['url'] as String];
      }
      if(references.length!=files.length || !_attachmentsMatch(files)) {
        _snack('Проверьте вложения и повторите отправку.');
        return;
      }
    }

    // Не пересматриваем текстовый тип через _effectiveModelType:
    // ручной «Текст» и каталожный chat не должны уходить в медиа.
    if (genType == ModelTypes.image) {
      if (!await _validateGenParams(
        modelId,
        isVideo: false,
        aspectRatio: _aspectRatio,
      )) {
        return;
      }
      if (stillCurrent()) await _sendImage(txt, references);
      return;
    }
    if (genType == ModelTypes.video) {
      if (!await _validateGenParams(
        modelId,
        isVideo: true,
        aspectRatio: _aspectRatio,
        duration: _videoDuration,
      )) {
        return;
      }
      if (stillCurrent()) await _sendVideo(txt, references);
      return;
    }
    if (genType != ModelTypes.text) {
      await _addGenErrorBubble(
        'Не удалось определить тип модели по каталогу. '
        'Обновите каталог и повторите запрос.',
      );
      return;
    }

    // Ограничение текущего effectiveType: он возвращает text и для
    // неизвестной модели. Без отдельного признака исходного type в
    // CatalogEntry этот случай здесь нельзя надёжно отличить от chat.
    final picked = <PickedFileRef>[
      for (final a in _attachments)
        if (a.status == AttachmentStatus.ready)
          PickedFileRef(attachmentName(a.file.path), a.file.path),
    ];
    dynamic apiContent;
    try {
      apiContent = await ChatService.buildUserContent(txt, picked);
    } catch (_) {
      apiContent = txt;
    }
    if (!stillCurrent()) return;

    final chat = store.current ?? store.createChat();
    final shown = txt.isEmpty
        ? 'Вложения: ${picked.map((f) => f.name).join(', ')}'
        : txt;
    chat.messages.add(ChatMessage(id: newId(), role: 'user', content: shown));
    if (chat.title == 'Новый чат') {
      chat.title = shown.length > 40 ? '${shown.substring(0, 40)}…' : shown;
    }
    _input.clear();
    setState(() => _attachments.clear());
    _atBottom = true;
    _userScrolledUp = false;
    _preparing = false;
    await _runCompletion(chat, userApiContent: apiContent);
  }

  /// Текущий тип-переопределение модели (null — «Авто»); пишется в снимок.
  Future<String?> _typeOverrideFor(String modelId) async {
    try {
      return await ModelTypeOverrideStore.instance.loadOverride(modelId);
    } catch (_) {
      return null;
    }
  }

  /// Восстанавливает подключение из снимка. Возвращает null, если
  /// подключение сменилось и восстановить его нельзя (тогда повтор
  /// показывает понятную ошибку, а не молча уходит в текстовый чат).
  _RetryConn? _retryConnFor(GenerationSnapshot snap) {
    final cfg = chatConfig();
    final snapId = snap.connectionId.trim();
    final curId = store.model.connectionId;
    final model = snap.modelId.trim().isNotEmpty
        ? snap.modelId.trim()
        : cfg.model.trim();

    // Снимок без id подключения (совместимость) либо совпадение с текущим:
    // используем текущие адрес и ключ.
    if (snapId.isEmpty || snapId == curId) {
      if (cfg.apiKey.trim().isEmpty) return null;
      return _RetryConn(
        baseUrl: cfg.baseUrl.trim(),
        apiKey: cfg.apiKey.trim(),
        model: model,
      );
    }

    // Подключение из снимка отличается от текущего — восстанавливаем его.
    // Polza OAuth восстанавливается независимо от активного пресета.
    if (snapId == 'polza') {
      final token =
          polzaAuth.isAuthenticated ? polzaAuth.accessToken.trim() : '';
      if (token.isEmpty) return null;
      return _RetryConn(
        baseUrl: PolzaAuthService.polzaBaseUrl,
        apiKey: token,
        model: model,
      );
    }
    // Прочие подключения (пресет/global/routerai) при смене недоступны.
    return null;
  }

  /// Понятный текст ошибки, когда подключение из снимка восстановить нельзя.
  String _retryConnectionError(GenerationSnapshot snap) {
    final id = snap.connectionId.trim();
    if (id == 'polza') {
      return 'Сессия Polza истекла. Войдите заново и повторите запрос.';
    }
    return 'Подключение, использованное для этого запроса, больше недоступно. '
        'Выберите его в настройках и повторите.';
  }

  /// Генерация изображения: результат попадает в чат как сообщение
  /// ассистента с markdown-ссылкой на изображение.
  Future<void> _sendImage(String txt,List<String> references) async {
    if (txt.isEmpty) {
      _snack('Опишите изображение');
      return;
    }
    final chat = store.current ?? store.createChat();
    final cfg = chatConfig();
    final modelId = cfg.model.trim();
    final ratio = _aspectRatio.trim();
    final params = <String, dynamic>{
      if (ratio.isNotEmpty) ParamKeys.aspectRatio: ratio,
      if ((_mediaResolution ?? '').trim().isNotEmpty)
        ParamKeys.resolution: _mediaResolution!.trim(),
      if ((_mediaQuality ?? '').trim().isNotEmpty)
        ParamKeys.quality: _mediaQuality!.trim(),
    };
    final override = await _typeOverrideFor(modelId);
    final snap = GenerationSnapshot(
      route: ModelTypes.image,
      modelId: modelId,
      connectionId: store.model.connectionId,
      connectionBaseUrl: cfg.baseUrl.trim(),
      prompt: txt,
      typeOverride: override,
      requiresImages: references.isNotEmpty,
      parameters: params,
    );
    chat.messages.add(ChatMessage(
      id: newId(),
      role: 'user',
      content: txt,
      generationSnapshot: snap,
    ));
    if (chat.title == 'Новый чат') {
      chat.title = txt.length > 40 ? '${txt.substring(0, 40)}…' : txt;
    }
    _input.clear();
    _attachments.clear();
    await _generateImage(
      referenceImages: references,
      chat: chat,
      prompt: txt,
      conn: _RetryConn(
        baseUrl: cfg.baseUrl,
        apiKey: cfg.apiKey,
        model: modelId,
      ),
      parameters: params,
    );
  }

  Future<void> _generateImage({
    required Chat chat,
    required String prompt,
    required _RetryConn conn,
    List<String> referenceImages = const [],
    required Map<String, dynamic> parameters,
  }) async {
    final ratio = parameters[ParamKeys.aspectRatio]?.toString().trim() ?? '';
    final executor = ImagesApiExecutor(aspectRatio: ratio.isEmpty ? '1:1' : ratio);
    final estimate = CostEstimator.estimate(modelId: conn.model, prompt: prompt);
    _toEnd();
    _preparing = false;
    await mediaJobs.start(chat, executor, GenerationRequest(
      baseUrl: conn.baseUrl, apiKey: conn.apiKey, model: conn.model,
      referenceImages: referenceImages,
      messages: [{'role': 'user', 'content': prompt}],
      stream: false, parameters: parameters, estimatedUsd: estimate.estimatedUsd,
    ), video: false);
  }

  /// Генерация видео: асинхронная задача с PendingPart и прогрессом.
  Future<void> _sendVideo(String txt,List<String> references) async {
    if (txt.isEmpty) {
      _snack('Опишите видео');
      return;
    }
    final chat = store.current ?? store.createChat();
    final cfg = chatConfig();
    final modelId = cfg.model.trim();
    final ratio = _aspectRatio.trim();
    final params = <String, dynamic>{
      if (ratio.isNotEmpty) ParamKeys.aspectRatio: ratio,
      if (_videoDuration != null) ParamKeys.duration: _videoDuration!,
      if ((_mediaResolution ?? '').trim().isNotEmpty)
        ParamKeys.resolution: _mediaResolution!.trim(),
      if ((_mediaQuality ?? '').trim().isNotEmpty)
        ParamKeys.quality: _mediaQuality!.trim(),
    };
    final override = await _typeOverrideFor(modelId);
    final snap = GenerationSnapshot(
      route: ModelTypes.video,
      modelId: modelId,
      connectionId: store.model.connectionId,
      connectionBaseUrl: cfg.baseUrl.trim(),
      prompt: txt,
      typeOverride: override,
      requiresImages: references.isNotEmpty,
      parameters: params,
    );
    chat.messages.add(ChatMessage(
      id: newId(),
      role: 'user',
      content: txt,
      generationSnapshot: snap,
    ));
    if (chat.title == 'Новый чат') {
      chat.title = txt.length > 40 ? '${txt.substring(0, 40)}…' : txt;
    }
    _input.clear();
    _attachments.clear();
    await _generateVideo(
      referenceImages: references,
      chat: chat,
      prompt: txt,
      conn: _RetryConn(
        baseUrl: cfg.baseUrl,
        apiKey: cfg.apiKey,
        model: modelId,
      ),
      parameters: params,
    );
  }

  Future<void> _generateVideo({
    required Chat chat,
    required String prompt,
    required _RetryConn conn,
    List<String> referenceImages = const [],
    required Map<String, dynamic> parameters,
  }) async {
    _preparing = true;
    final snap = chat.messages.last.generationSnapshot;
    double? rub;
    try {
      final entry = await providerCatalog.lookup(snap?.connectionId ?? '', conn.model);
      rub = MediaPricing.estimateVideoRub(entry.mediaParams,
          parameters[ParamKeys.duration] as int?, parameters[ParamKeys.resolution] as String?);
    } catch (_) {
      // A missing catalog price must not prevent a request.
    }
    if (!mounted) return;
    _toEnd();
    _preparing = false;
    await mediaJobs.start(chat, AsyncJobExecutor(), GenerationRequest(
      baseUrl: conn.baseUrl, apiKey: conn.apiKey, model: conn.model,
      referenceImages: referenceImages,
      messages: [{'role': 'user', 'content': prompt}],
      stream: false, parameters: parameters,
      estimatedUsd: rub == null ? null : rub / CurrencyFormat.rubRates['USD']!,
      routeHint: ModelTypes.video,
    ), video: true);
  }

  /// Сохраняет файлы из блоков ответа модели.
  Future<void> _materializeResponseFiles(
    ChatMessage reply,
    String modelId,
  ) async {
    final files = FileBlockExtractor.extract(reply.content);
    for (final f in files) {
      try {
        final docs = await getApplicationDocumentsDirectory();
        final dir = Directory('${docs.path}/GenTech/files');
        await dir.create(recursive: true);
        final safe = FileBlockExtractor.sanitizeFileName(f.filename);
        if (safe.isEmpty) continue;
        var file = File('${dir.path}/$safe');
        if (await file.exists()) {
          final dot = safe.lastIndexOf('.');
          final base = dot > 0 ? safe.substring(0, dot) : safe;
          final ext = dot > 0 ? safe.substring(dot) : '';
          file = File(
            '${dir.path}/${base}_${DateTime.now().millisecondsSinceEpoch}$ext',
          );
        }
        await file.writeAsString(f.content, flush: true);
        await ArtifactRepository.instance.register(Artifact(
          id: newId(),
          kind: Artifact.kindFile,
          localPath: file.path,
          prompt: safe,
          modelId: modelId,
        ));
      } catch (_) {
        // Диск недоступен — ответ не ломается.
      }
    }
  }

  /// Добавляет в чат сообщение-ошибку для ErrorBubble.
  Future<void> _addGenErrorBubble(String text) async {
    final chat = store.current ?? store.createChat();
    chat.messages.add(ChatMessage(
      id: newId(),
      role: 'assistant',
      errorCode: 'bad_request',
      errorText: text,
    ));
    store.touch(chat);
    if (mounted) setState(() {});
    _toEnd();
    await store.save();
  }

  /// Валидация отправки для генеративных моделей.
  Future<bool> _validateGenParams(
    String modelId, {
    required bool isVideo,
    String? aspectRatio,
    int? duration,
  }) async {
    try {
      if (!CuratedParameterCatalog.isLoaded) {
        await CuratedParameterCatalog.load();
      }
    } catch (_) {}
    ModelParameters? spec;
    try {
      spec = await ParameterTranslator.resolveParams(
        modelId,
        userParamOverrideStore,
      );
    } catch (_) {
      spec = null;
    }
    spec ??= _activeModel.current.params;
    spec ??= ActiveModelController.defaultMediaParams(
      isVideo ? ActiveModelKind.video : ActiveModelKind.image,
      HeuristicRules.normalize(modelId),
      null,
    );
    try {
      final p = UniversalParams.fromRaw(<String, dynamic>{
        if (aspectRatio != null && aspectRatio.isNotEmpty)
          ParamKeys.aspectRatio: aspectRatio,
        if (duration != null) ParamKeys.duration: duration,
      });
      if (isVideo) {
        ParameterTranslator.toVideoBody(p, spec);
      } else {
        ParameterTranslator.toImageBody(p, spec);
      }
    } on ParameterValidationException catch (e) {
      await _addGenErrorBubble(e.message);
      return false;
    }
    return true;
  }

  /// Повтор последнего запроса. Читает снимок из user-сообщения и
  /// воспроизводит ИСХОДНЫЙ маршрут: видео -> /v1/media, картинка ->
  /// images API, текст -> _runCompletion. Без снимка (старая история) —
  /// ведёт себя как раньше (текстовый повтор), без падения.
  Future<void> _regenerate() async {
    if (!_allowRequest()) return;
    final chat = store.current;
    if (chat == null || chat.messages.isEmpty || _streaming || _preparing) return;
    final original=chat.messages.reversed.where((m)=>m.role=='user').firstOrNull?.generationSnapshot;
    if(original?.requiresImages==true){
      if(_input.text.isEmpty) _input.text=original!.prompt;
      _snack('Для повтора прикрепите исходные изображения заново.');
      return;
    }
    if (chat.messages.last.role == 'assistant') chat.messages.removeLast();
    if (chat.messages.isEmpty) return;
    _atBottom = true;
    _userScrolledUp = false;

    final last = chat.messages.last;
    final snap = last.role == 'user' ? last.generationSnapshot : null;

    // Старая история без снимка либо текстовый маршрут — как раньше.
    if (snap == null) {
      if (chatConfig().apiKey.isEmpty) {
        _snack('Создайте и выберите профиль модели в настройках');
        return;
      }
      await _runCompletion(chat);
      return;
    }

    final route = snap.route.trim().toLowerCase();
    if (route.isEmpty) {
      await _addGenErrorBubble(
        'Не удалось восстановить маршрут запроса из снимка. '
        'Отправьте запрос заново.',
      );
      return;
    }
    if (route == ModelTypes.text) {
      if (chatConfig().apiKey.isEmpty) {
        _snack('Создайте и выберите профиль модели в настройках');
        return;
      }
      await _runCompletion(chat);
      return;
    }
    if (route != ModelTypes.image && route != ModelTypes.video) {
      await _addGenErrorBubble(
        'Не удалось восстановить маршрут запроса из снимка. '
        'Отправьте запрос заново.',
      );
      return;
    }
    if (snap.prompt.trim().isEmpty) {
      await _addGenErrorBubble(
        'В снимке запроса нет промпта — отправьте запрос заново.',
      );
      return;
    }

    // Восстановление подключения из снимка: если сменилось или OAuth истёк —
    // понятная ошибка в карточке, а не молчаливый текстовый чат.
    final conn = _retryConnFor(snap);
    if (conn == null) {
      await _addGenErrorBubble(_retryConnectionError(snap));
      return;
    }

    final params = Map<String, dynamic>.of(snap.parameters);
    if (route == ModelTypes.video) {
      await _generateVideo(
        chat: chat,
        prompt: snap.prompt,
        conn: conn,
        parameters: params,
      );
    } else {
      await _generateImage(
        chat: chat,
        prompt: snap.prompt,
        conn: conn,
        parameters: params,
      );
    }
  }

  void _stop() {
    if (_textStreaming) _chatService.cancel();
    mediaJobs.cancel(store.current);
  }

  Future<({List<Tool> manual, ChatConnectors connectors})> _activeTools(Chat chat) async {
    final ids = presetForModel(store.model)?.enabledToolIds ?? const <String>[];
    final all = await storage.getTools();
    final manual = [for(final t in all) if (!t.isMcp && ids.contains(t.id)) t];
    final connectors = await ChatConnectors.load(
      storage: storage,
      registry: mcpRegistry,
      allowed: (_) => mounted && settings.mcpEnabled && store.current == chat,
      storedTools: all,
      reservedNames: manual.map((t) => t.name),
    );
    return (manual: manual, connectors: connectors);
  }

  Future<void> _continueReply(Chat chat, ChatMessage last) async {
    if (!_allowRequest()) return;
    if (_streaming || _preparing || store.current != chat || chat.messages.lastOrNull != last) return;
    if (chatConfig().apiKey.isEmpty || store.model.modelId.isEmpty || _activeModel.current.kind != ActiveModelKind.text) {
      _snack('Выберите подключённую текстовую модель.');
      return;
    }
    chat.messages.add(ChatMessage(id:newId(), role:'user',
        content:'Продолжи с места обрыва предыдущего ответа без повтора уже написанного.'));
    _atBottom = true;
    _userScrolledUp = false;
    await _runCompletion(chat);
  }

  Future<void> _runCompletion(Chat chat, {dynamic userApiContent}) async {
    final cfg = chatConfig();
    final caps = _activeModel.current;
    final level = settings.reasoningLevel;
    final polza = PolzaApi.matches(cfg.baseUrl);
    final selectable = caps.reasoning && caps.modelId==cfg.model && caps.reasoningLevels.contains(level);
    final String? reasoningEffort = !selectable ? null : level != 'off' ? level :
        (polza && !caps.suggestedEfforts && caps.reasoningNoneAllowed ? 'off' : null);
    final reply = ChatMessage(id: newId(), role: 'assistant',requestedModel:cfg.model,
        providerHost:Uri.tryParse(cfg.baseUrl)?.host??'',reasoningEffort:reasoningEffort??'');
    chat.messages.add(reply);
    setState(() => _textStreaming = true);
    store.touch(chat);
    _toEnd();

    final search = SearchPlan.resolve(
      baseUrl: cfg.baseUrl, model: cfg.model,
      configured: settings.searchMode, toolModel: settings.searchToolModel,
      enabled: chat.searchEnabled, nativeSupported: _activeModel.current.supportsNativeSearch,
    );
    final msgs = <Map<String, dynamic>>[
      ...store.contextFor(chat).prefix(cfg.systemPrompt.trim().isEmpty
          ? '' : '${cfg.systemPrompt.trim()}\n\n$kFileBlockInstruction'),
      for (final m in chat.messages)
        if (!identical(m, reply) && !m.isToolCall && m.content.isNotEmpty)
          <String, dynamic>{'role': m.role, 'content': m.content},
    ];
    if (userApiContent != null) {
      for (int i = msgs.length - 1; i >= 0; i--) {
        if (msgs[i]['role'] == 'user') {
          msgs[i]['content'] = userApiContent;
          break;
        }
      }
    }

    ChatMessage? toolMsg;
    GenError? genError;
    final roundUsage = <Map<String,dynamic>>[];
    final sources = <String>[];
    // Paced chunks are the only source of displayed text. Listening to
    // pacer.displayed as well would append the same characters twice.
    try {
      final tools = await _activeTools(chat);
      await for (final ch in _chatService.sendMessage(
        baseUrl: cfg.baseUrl,
        apiKey: cfg.apiKey,
        model: cfg.model,
        messages: msgs,
        stream: cfg.stream,
        temperature: cfg.temperature,
        reasoningEffort: reasoningEffort,
        search: search,
        tools: tools.manual,
        connectors: tools.connectors,
        confirmTool: (prompt) async {
          if (!mounted || store.current != chat || !isChatTopmost) return false;
          final approved = await confirmChatTool(context, prompt, cfg.model);
          return approved && mounted && store.current == chat;
        },
      )) {
        if (ch.toolName != null) {
          if (ch.toolStatus == toolStatusRunning) {
            toolMsg = ChatMessage(
              id: newId(),
              role: 'tool_call',
              toolName: ch.toolName ?? '',
              toolArgs: ch.toolArgs ?? '',
              toolStatus: toolStatusRunning,
            );
            chat.messages.insert(chat.messages.indexOf(reply), toolMsg);
          } else if (toolMsg != null) {
            toolMsg
              ..toolResult = ch.toolResult ?? ''
              ..toolStatus = ch.toolStatus ?? toolStatusDone;
          }
          _scheduleUi();
          continue;
        }
        if(ch.finishReason!=null)reply.finishReason=ch.finishReason!;
        if(ch.responseModel!=null)reply.responseModel=ch.responseModel!;
        reply.content += ch.content;
        reply.reasoning += ch.reasoning;
        if (ch.usage != null) roundUsage.add(ch.usage!);
        for (final s in ch.sources) {
          if (!sources.contains(s)) sources.add(s);
        }
        _scheduleUi();
      }
    } catch (e) {
      if (!_chatService.wasCancelled) genError = GenErrorMapper.fromException(e);
    }

    _uiTimer?.cancel();
    _uiTimer = null;
    final err = genError;
    if (_chatService.wasCancelled && reply.content.isNotEmpty) {
      reply.finishReason='cancelled';
    } else if(err!=null && reply.content.isNotEmpty) {
      reply.finishReason='interrupted';
    } else if (err != null) {
      reply
        ..errorCode = err.code
        ..errorText = GenErrorMapper.detailsOf(err);
    } else if (!reply.unfinished && reply.content.isEmpty && reply.reasoning.isEmpty) {
      chat.messages.remove(reply);
    }
    // A denied tool request can still have a billed model round.
    final usageOwner = chat.messages.contains(reply) ? reply : toolMsg;
    if (usageOwner != null) {
      final usageCost = MessageCost.sumInRub(
        roundUsage, Uri.tryParse(cfg.baseUrl)?.host,
      );
      if (usageCost != null) {
        usageOwner.parts.add(TextPart(
          '',
          cost: usageCost,
          sources: List<String>.of(sources),
        ));
        chat.totalCost += usageCost.cost;
      } else if (sources.isNotEmpty) {
        usageOwner.parts.add(TextPart('', sources: List<String>.of(sources)));
      }
    }
    if (err == null && !reply.unfinished &&
        chat.messages.contains(reply) &&
        reply.content.trim().isNotEmpty) {
      await workspaceAccess.noteSuccess();
      await _materializeResponseFiles(reply, cfg.model.trim());
    }
    if (!mounted) {
      await store.save();
      return;
    }
    setState(() => _textStreaming = false);
    store.touch(chat);
    await store.save();
    if (err == null && !reply.unfinished &&
        settings.autoTts &&
        reply.content.trim().isNotEmpty) {
      ttsService.speakAuto(reply.id, reply.content);
    }
  }

  // ---------- интерфейс ----------

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[store, settings, presets, mediaJobs]),
      builder: (context, _) {
        final chat = store.current;
        final p = settings.palette;
        final cfg = chatConfig();
        final activeModel = cfg.model
            .trim()
            .replaceFirst(RegExp(r'^models/', caseSensitive: false), '');
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 68,
            titleSpacing: 0,
            title: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _openQuickAccess,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(chat?.title ?? 'Новый чат',
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(Icons.auto_awesome_outlined, size: 15, color: p.accent),
                      const SizedBox(width: 5),
                      Flexible(child: Text(activeModel.isEmpty ? 'Выбрать модель' : activeModel,
                        maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.accent))),
                      Icon(Icons.expand_more, size: 16, color: p.accent),
                    ]),
                  ],
                ),
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Новый чат',
                onPressed: workspaceBusy ? null : () => openFromWorkspace(null, ''),
                icon: const Icon(Icons.add_comment_outlined),
              ),
              const ThemeToggleAction(),
              IconButton(
                key: const Key('chat-settings'),
                tooltip: 'Настройки',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () {
                  ttsService.stop();
                  SettingsScreen.open(context);
                },
              ),
            ],
          ),
          drawer: HistoryDrawer(
            enabled: !workspaceBusy,
            onProjectChat: (id) => openFromWorkspace(null, '', projectId: id),
            onChat: (target) {
              if (target != null && target == store.current) return;
              openFromWorkspace(target, '');
            },
          ),
          body: SafeArea(
            child: Column(
              children: [
                if (store.project(store.projectId) case final project?)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    child: Row(children: [
                      Icon(Icons.folder_outlined, size: 17, color: p.accent),
                      const SizedBox(width: 8),
                      Expanded(child: Text(project.name, maxLines: 1,
                        overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 13))),
                    ]),
                  ),
                Expanded(child: _messages(chat, p)),
                _attachmentActions(p),
                ListenableBuilder(
                  listenable: _activeModel,
                  builder: (ctx, _) {
                    final caps = _activeModel.current;
                    final effType = _effectiveModelType;
                    final effectiveLevel = caps.reasoning
                        ? ReasoningMapper.fromId(settings.reasoningLevel)
                        : ReasoningLevel.off;
                    return AdaptiveChatInputBar(
                      key: ValueKey((store.model, caps.normalizedId, effType)),
                      config: _currentConfig,
                      capabilities: caps,
                      controller: _input,
                      modelType: effType,
                      attachmentsBusy: _attachments.any((a) => a.isBusy),
                      onAspectRatioChanged: (r) => _aspectRatio = r,
                      onDurationChanged: (d) => _videoDuration = d,
                      onResolutionChanged: (r) => _mediaResolution = r,
                      onQualityChanged: (q) => _mediaQuality = q,
                      streaming: _streaming,
                      reasoningLevel: effectiveLevel.index,
                      onCycleReasoning: _cycleReasoning,
                      onAttach: _attach,
                      onSend: _send,
                      onStop: _stop,
                      onStartLive: () => _snack(
                          'Прямой голосовой режим Google недоступен через OAuth провайдера.'),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _messages(Chat? chat, Palette p) {
    if (chat == null || chat.messages.isEmpty) return _empty(p);
    final msgs = chat.messages;
    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: _up,
            child: SelectionArea(
              child: NotificationListener<UserScrollNotification>(
                onNotification: _onUserScroll,
                child: ListView.builder(
                  controller: _scroll,
                  physics: _pinching
                      ? const NeverScrollableScrollPhysics()
                      : const ClampingScrollPhysics(),
                  padding: const EdgeInsets.only(top: 4, bottom: 20),
                  itemCount: msgs.length,
                  itemBuilder: (context, i) {
                    final m = msgs[i];
                    final isLast = i == msgs.length - 1;
                    final live = _streaming && isLast && m.role == 'assistant';
                    final canRegen =
                        !_streaming && isLast && m.role == 'assistant';
                    final view = MessageView(
                      key: ValueKey(m.id),
                      message: m,
                      projectId: chat.projectId,
                      streaming: live,
                      imageStatus: live ? mediaJobs.imageStatus(chat) : null,
                      onRegenerate: canRegen ? _regenerate : null,
                      onContinue: canRegen && m.truncated && m.content.isNotEmpty
                          ? () => _continueReply(chat,m) : null,
                    );
                    if (isLast && !_streaming && m.role == 'user') {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          view,
                          Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: TextButton.icon(
                              onPressed: _regenerate,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Повторить запрос'),
                            ),
                          ),
                        ],
                      );
                    }
                    return view;
                  },
                ),
              ),
            ),
          ),
        ),
        if (_userScrolledUp)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton(
              tooltip: 'Вниз',
              heroTag: 'chat_scroll_to_bottom',
              onPressed: _scrollToBottom,
              child: const Icon(Icons.arrow_downward),
            ),
          ),
      ],
    );
  }

  /// Кнопка «Вниз»: возвращает список к нижнему краю.
  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    setState(() {
      _atBottom = true;
      _userScrolledUp = false;
    });
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
    );
  }

  /// Шторка промптов-пресетов.
  void _showPresetsSheet(BuildContext context, Palette p, List<String> prompts) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: p.surface,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Все подсказки',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: p.text,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final prompt in prompts)
                    ActionChip(
                      label: Text(
                        prompt.trim(),
                        style: TextStyle(fontSize: 12, color: p.text),
                      ),
                      backgroundColor: p.card,
                      side: BorderSide(color: p.border),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _input.text = prompt;
                        _input.selection = TextSelection.collapsed(
                          offset: _input.text.length,
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _empty(Palette p) {
    const prompts = <String>[
      'Объясни простыми словами ',
      'Напиши чистый код для ',
      'Составь краткий план ',
    ];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.auto_awesome_outlined, size: 40, color: p.accent),
            const SizedBox(height: 16),
            Text(
              'GenTech Workspace',
              textAlign: TextAlign.center,
              style: fontStyle(
                settings.bodyFont,
                size: 26,
                weight: FontWeight.w600,
                color: p.text,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Задайте вопрос или начните с подсказки. Размер текста можно менять двумя пальцами.',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            ListenableBuilder(
              listenable: polzaAuth,
              builder: (context, _) {
                if (chatConfig().apiKey.trim().isNotEmpty ||
                    polzaAuth.isAuthenticated) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: FilledButton.icon(
                    onPressed: polzaAuth.isAuthenticating
                        ? null
                        : polzaAuth.startOAuthPkceFlow,
                    icon: const Icon(Icons.bolt_rounded, size: 18),
                    label: Text(
                      polzaAuth.isAuthenticating
                          ? 'Ожидание браузера…'
                          : 'Войти через Polza AI в 1 клик',
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final prompt in prompts.take(4))
                  ActionChip(
                    label: Text(
                      prompt.trim(),
                      style: TextStyle(fontSize: 12, color: p.text),
                    ),
                    backgroundColor: p.surface,
                    side: BorderSide(color: p.border),
                    onPressed: () {
                      _input.text = prompt;
                      _input.selection = TextSelection.collapsed(
                        offset: _input.text.length,
                      );
                    },
                  ),
                if (prompts.length > 4)
                  ActionChip(
                    avatar: Icon(Icons.tune, size: 16, color: p.accent),
                    label: Text(
                      'Ещё подсказки',
                      style: TextStyle(fontSize: 12, color: p.accent),
                    ),
                    backgroundColor: p.surface,
                    side: BorderSide(color: p.accent.withValues(alpha: 0.4)),
                    onPressed: () => _showPresetsSheet(context, p, prompts),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _attachmentActions(Palette p) {
    return AttachmentStrip(
      attachments: _attachments,
      onRemove: (i) => setState(() {
        if (i >= 0 && i < _attachments.length) _attachments.removeAt(i);
      }),
    );
  }
}
