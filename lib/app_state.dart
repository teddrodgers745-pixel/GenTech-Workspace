// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/auth/polza_auth_service.dart';
import 'core/auth/routerai_auth_service.dart';
import 'core/catalog/provider_catalog_service.dart';
import 'core/search/search_strategy.dart';
import 'core/storage.dart';
import 'core/chat_history.dart';
import 'core/workspace_history.dart';
import 'package:gentech_core/gentech_core.dart';
import 'models.dart';
import 'theme.dart';

final AppSettings settings = AppSettings();
final ChatStore store = ChatStore();
final PresetStore presets = PresetStore();

int _idSeq = 0;

/// Уникальный идентификатор: время плюс счётчик. Только microsecondsSinceEpoch
/// недостаточно: на части устройств точность времени миллисекундная, и
/// инструменты, созданные подряд (например, из MCP-каталога), получали
/// одинаковый id — из-за этого в редакторе пресета тумблеры «слипались».
String newId() {
  _idSeq += 1;
  return '${DateTime.now().microsecondsSinceEpoch}-$_idSeq';
}

/// Итоговая конфигурация запроса: активный пресет либо глобальные настройки.
class EffectiveConfig {
  final String baseUrl;
  final String apiKey;
  final String model;
  final String systemPrompt;
  final bool stream;
  final double? temperature;

  const EffectiveConfig({
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    required this.systemPrompt,
    required this.stream,
    required this.temperature,
  });
}

/// The home screen and settings choose the default for future chats.
ChatModel modelForPreset(Preset? preset) {
  final custom = preset != null && preset.id != PresetStore.defaultPresetId;
  final model = (preset?.model ?? settings.model).trim();
  final host = Uri.tryParse(custom ? preset.baseUrl : settings.baseUrl)?.host;
  final manual = custom && preset.providerId == 'manual';
  final filled = custom && preset.baseUrl.trim().isNotEmpty &&
      preset.apiKey.trim().isNotEmpty;
  final String source;
  if (custom && const {'polza', 'routerai'}.contains(preset.providerId)) {
    source = preset.providerId;
  } else if (manual) {
    source = 'preset:${preset.id}';
  } else if (host == 'routerai.ru') {
    source = 'routerai';
  } else if (host == 'polza.ai') {
    source = 'polza';
  } else if (polzaAuth.isAuthenticated) {
    source = 'polza';
  } else if (routerAiAuth.isAuthenticated) {
    source = 'routerai';
  } else if (filled) {
    source = 'preset:${preset.id}';
  } else {
    source = 'global';
  }
  return (modelId: model, presetId: custom ? preset.id : '', connectionId: source);
}

ChatModel get defaultChatModel => modelForPreset(presets.active);

Preset? presetForModel(ChatModel model) => presets.byId(
    model.presetId.isEmpty ? PresetStore.defaultPresetId : model.presetId);

/// Resolve the saved references at request time, including renewed OAuth keys.
/// A deleted profile must not send its chat to another active profile.
EffectiveConfig configForModel(ChatModel model) {
  final preset = presetForModel(model);
  final custom = model.presetId.isNotEmpty;
  final missing = custom && preset == null;
  final (url, key) = switch (model.connectionId) {
    'polza' => (PolzaAuthService.polzaBaseUrl,
        polzaAuth.isAuthenticated ? polzaAuth.accessToken : ''),
    'routerai' => (RouterAiAuthService.routeraiBaseUrl,
        routerAiAuth.isAuthenticated ? routerAiAuth.accessToken : ''),
    'global' => (settings.baseUrl, settings.apiKey),
    final id when custom && id == 'preset:${model.presetId}' =>
        (preset?.baseUrl ?? '', preset?.apiKey ?? ''),
    _ => ('', ''),
  };
  return EffectiveConfig(
    baseUrl: url.trim(),
    apiKey: missing ? '' : key.trim(),
    model: model.modelId,
    systemPrompt: custom ? (preset?.systemPrompt ?? '') : settings.systemPrompt,
    stream: preset?.stream ?? true,
    temperature: custom ? preset?.temperature : null,
  );
}

/// Legacy connection references stay readable for migration, never for sending.
bool hasModelSession(ChatModel model) =>
    (model.connectionId == 'polza' || model.connectionId == 'routerai') &&
    configForModel(model).apiKey.isNotEmpty;

EffectiveConfig effectiveConfig() => configForModel(defaultChatModel);
EffectiveConfig chatConfig() => configForModel(store.model);

class PresetStore extends ChangeNotifier {
  /// Идентификатор системного дефолтного пресета: создаётся автоматически
  /// при смене модели без активного пресета; удалить его нельзя.
  static const String defaultPresetId = 'system-default';

  final List<Preset> _items = [];
  String _activeId = '';

  List<Preset> get items => List.unmodifiable(_items);

  Preset? get active {
    for (final p in _items) {
      if (p.id == _activeId) return p;
    }
    return null;
  }

  /// Алиас для единообразного доступа к активному пресету.
  Preset? get activePreset => active;

  Preset? byId(String id) {
    for (final p in _items) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> load() async {
    final raw = await storage.getString('presets');
    if (raw != null) {
      try {
        final list = jsonDecode(raw) as List;
        _items
          ..clear()
          ..addAll(list
              .map((e) => Preset.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList());
      } catch (_) {}
    }
    _activeId = await storage.getString('activePresetId') ?? '';
    if (active == null) _activeId = '';
  }

  Future<void> _persist() async {
    await storage.setString(
      'presets',
      jsonEncode(_items.map((p) => p.toJson()).toList()),
    );
  }

  Future<void> clearCredential(String token) async {
    if (token.trim().isEmpty) return;
    var changed = false;
    for (final preset in _items) {
      if (preset.apiKey.trim() == token.trim()) {
        preset.apiKey = '';
        changed = true;
      }
    }
    if (changed) {
      await _persist();
      notifyListeners();
    }
  }

  Future<void> setActive(String id) async {
    if (byId(id) == null) return;
    _activeId = id;
    await storage.setString('activePresetId', id);
    notifyListeners();
  }

  Future<void> clearActive() async {
    _activeId = '';
    await storage.setString('activePresetId', '');
    notifyListeners();
  }

  Future<void> upsert(Preset preset) async {
    final i = _items.indexWhere((x) => x.id == preset.id);
    if (i >= 0) {
      _items[i] = preset;
    } else {
      _items.add(preset);
    }
    await _persist();
    notifyListeners();
  }

  /// Обновляет модель активного пресета и сохраняет его в
  /// защищённом хранилище. Пресет определяет модель новых чатов,
  /// сохранённые диалоги сохраняют собственный выбор.
  ///
  /// Если активного пресета нет, создаётся «Системный дефолтный пресет»
  /// ([defaultPresetId]) — его нельзя удалить, он отражает глобальные
  /// настройки подключения, а модель хранит в себе.
  Future<void> updateActivePresetModel(String newModelId) async {
    final pr = active ?? _ensureDefaultPreset();
    pr.model = newModelId;
    await _persist();
    notifyListeners();
  }

  /// Keep the global choice intact when an older chat uses another profile.
  Future<void> updateStreamFor(ChatModel model, bool value) async {
    final preset = model.presetId.isEmpty
        ? _ensureDefaultPreset(activate: false)
        : byId(model.presetId);
    if (preset == null) return;
    preset.stream = value;
    await _persist();
    notifyListeners();
  }

  /// Создаёт (при отсутствии) системный дефолтный пресет и делает его
  /// активным. Адрес, ключ и промпт берутся из текущих настроек.
  Preset _ensureDefaultPreset({bool activate = true}) {
    var pr = byId(defaultPresetId);
    if (pr == null) {
      pr = Preset(
        id: defaultPresetId,
        name: 'Системный дефолтный пресет',
        baseUrl: settings.baseUrl,
        apiKey: settings.apiKey,
        model: settings.model,
        systemPrompt: settings.systemPrompt,
        stream: true,
      );
      _items.add(pr);
    }
    if (activate && _activeId != defaultPresetId) {
      _activeId = defaultPresetId;
      storage.setString('activePresetId', defaultPresetId);
    }
    return pr;
  }

  /// Системный дефолтный пресет удалить нельзя.
  Future<void> remove(String id) async {
    if (id == defaultPresetId) return;
    _items.removeWhere((x) => x.id == id);
    if (_activeId == id) {
      _activeId = '';
      await storage.setString('activePresetId', '');
    }
    await _persist();
    notifyListeners();
  }
}

class AppSettings extends ChangeNotifier {
  String apiKey = '';

  /// Адрес провайдера и модель вводятся пользователем:
  /// по умолчанию поля пустые (подсказки — в hintText).
  String baseUrl = '';
  String model = '';
  String systemPrompt = '';
  String paletteId = 'dark';
  String bodyFont = 'Roboto';
  String codeFont = 'JetBrains Mono';
  double lineHeight = 1.55;

  /// Экономика: показывать ли стоимость ответов (по умолчанию включено).
  bool showCost = true;

  /// Валюта стоимости ('RUB', 'USD', 'EUR', 'CNY').
  String currency = 'RUB';

  /// Автоозвучка новых ответов модели (TTS), по умолчанию выключена.
  bool autoTts = false;

  /// Встроенный «Базовый поиск в интернете» для пресетов с поддержкой поиска.
  bool webSearchEnabled = true;

  /// Режим поиска в интернете: 'off', 'polza', 'sonar', 'deepseek'.
  String webSearchMode = 'off';

  /// Режим поиска (SearchMode): off, native, provider, modelAsTool,
  /// customApi. Хранится строкой (имя enum) в SharedPreferences.
  String searchMode = 'off';

  /// Ключ пользовательского поискового API (режим customApi).
  String customSearchApiKey = '';

  /// Модель-инструмент поиска (режим modelAsTool): идентификатор модели.
  String searchToolModel = '';

  /// Поддерживает ли активный провайдер серверный инструмент веб-поиска
  /// ('type': 'web_search'). Определяется лёгким probe-запросом при выборе
  /// режима «Провайдер» в настройках; true — инструмент добавляется
  /// в тело каждого запроса /chat/completions.
  bool webSearchSupported = false;

  /// Поддерживает ли активный провайдер поиск в режиме «Провайдер»
  /// (SearchMode.provider). Сохраняется в SharedPreferences под ключом
  /// 'isProviderSearchSupported'; определяется кнопкой «Проверить
  /// поддержку» в настройках поиска.
  bool providerSearchSupported = false;

  /// Уровень размышлений, который уйдёт в следующий POST (Reasoning
  /// Effort). Хранится строкой: значения и список допустимых приходят
  /// из каталога активной модели — здесь не хардкодятся.
  /// Для ненастроенной модели контроллер выставляет default_effort.
  String reasoningLevel = 'off';

  /// Выбор пользователя ПО КАЖДОЙ модели (id модели -> уровень).
  /// Используется, когда модель снова становится активной. Если записи
  /// нет, контроллер берёт default_effort каталога либо первый
  /// допустимый уровень.
  final Map<String, String> reasoningByModel = <String, String>{};

  /// Режим для профи (Advanced): полные настройки вместо быстрой настройки.
  bool advancedMode = true;

  /// Главный тумблер экрана «MCP-серверы»: использовать ли MCP-серверы.
  /// По умолчанию включён — прежнее поведение не меняется.
  bool mcpEnabled = true;

  /// Размер шрифта вынесен отдельно, чтобы щипок не перестраивал всё приложение.
  final ValueNotifier<double> fontSizeN = ValueNotifier<double>(17);

  SharedPreferences? _prefs;

  Palette get palette =>
      palettes.firstWhere((x) => x.id == paletteId, orElse: () => palettes.first);

  /// Текущий идентификатор модели (активный пресет, иначе — настройки).
  String get currentModelId {
    final active = presets.active?.model.trim() ?? '';
    if (active.isNotEmpty) return active;
    return model.trim();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    _prefs = p;
    apiKey = storage.vault.read('apiKey') ?? apiKey;
    baseUrl = storage.vault.read('baseUrl') ?? baseUrl;
    model = p.getString('model') ?? model;
    systemPrompt = p.getString('systemPrompt') ?? systemPrompt;
    final savedPalette = p.getString('paletteId');
    paletteId = palettes.firstWhere((x) => x.id == savedPalette,
        orElse: () => palettes.first).id;
    bodyFont = p.getString('bodyFont') ?? bodyFont;
    codeFont = p.getString('codeFont') ?? codeFont;
    lineHeight = p.getDouble('lineHeight') ?? lineHeight;
    fontSizeN.value = p.getDouble('fontSize') ?? 17;
    autoTts = p.getBool('autoTts') ?? false;
    showCost = p.getBool('showCost') ?? true;
    currency = p.getString('currency') ?? 'RUB';
    webSearchEnabled = p.getBool('webSearchEnabled') ?? true;
    webSearchMode = p.getString('webSearchMode') ?? 'off';
    final rawSearchMode = p.getString('searchMode') ?? 'off';
    searchMode = SearchModes.isKnownId(rawSearchMode) ? rawSearchMode : 'off';
    customSearchApiKey = storage.vault.read('customSearchApiKey') ?? '';
    searchToolModel = p.getString('searchToolModel') ?? '';
    webSearchSupported = p.getBool('webSearchSupported') ?? false;
    providerSearchSupported =
        p.getBool('isProviderSearchSupported') ?? false;
    // Список допустимых усилий — только из каталога; здесь не валидируем,
    // сохраняем строку как есть (незнакомое значение уходит в запрос).
    reasoningLevel = p.getString('reasoningLevel') ?? 'off';
    final rawByModel = p.getString('reasoningByModel');
    if (rawByModel != null && rawByModel.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawByModel);
        if (decoded is Map) {
          reasoningByModel.clear();
          decoded.forEach((k, v) {
            if (v is String) {
              reasoningByModel[k.toString()] = v;
            }
          });
        }
      } catch (_) {
        // Битый JSON — оставляем пустую карту.
      }
    }
    advancedMode = p.getBool('advancedMode') ?? true;
    mcpEnabled = p.getBool('mcpEnabled') ?? true;
  }

  Future<void> _persist() async {
    final p = _prefs;
    if (p == null) return;
    await storage.vault.update({
      'apiKey': apiKey,
      'baseUrl': baseUrl,
      'customSearchApiKey': customSearchApiKey,
    });
    await p.setString('model', model);
    await p.setString('systemPrompt', systemPrompt);
    await p.setString('bodyFont', bodyFont);
    await p.setString('codeFont', codeFont);
    await p.setDouble('lineHeight', lineHeight);
    await p.setDouble('fontSize', fontSizeN.value);
    await p.setBool('autoTts', autoTts);
    await p.setBool('showCost', showCost);
    await p.setString('currency', currency);
    await p.setBool('webSearchEnabled', webSearchEnabled);
    await p.setString('webSearchMode', webSearchMode);
    await p.setString('searchMode', searchMode);
    await p.setString('searchToolModel', searchToolModel);
    await p.setBool('webSearchSupported', webSearchSupported);
    await p.setBool('isProviderSearchSupported', providerSearchSupported);
    await p.setString('reasoningLevel', reasoningLevel);
    await p.setString('reasoningByModel', jsonEncode(reasoningByModel));
    await p.setBool('advancedMode', advancedMode);
    await p.setBool('mcpEnabled', mcpEnabled);
  }

  Future<void> saveNow() => _persist();

  void setConnection({String? key, String? url, String? mdl, String? sys}) {
    final keyChanged = key != null && key.trim() != apiKey.trim();
    final urlChanged = url != null && url.trim() != baseUrl.trim();
    if (key != null) apiKey = key;
    if (url != null) baseUrl = url;
    if (mdl != null) model = mdl;
    if (sys != null) systemPrompt = sys;
    // PresetStore — единственный владелец модели: если активного пресета нет
    // или активен системный дефолтный пресет, модель синхронизируется в него.
    if (mdl != null &&
        (presets.active == null ||
            presets.active?.id == PresetStore.defaultPresetId)) {
      presets.updateActivePresetModel(mdl);
    }
    _persist();
    notifyListeners();
    // Каталог моделей по подключению: сразу после ввода или смены ключа
    // (либо адреса) синхронизируем возможности и цены (force: true).
    // Смена одной только модели синхронизацию не запускает.
    if (keyChanged || urlChanged) {
      try {
        unawaited(providerCatalog.sync(
          CatalogConnection(
            id: 'global',
            baseUrl: baseUrl.trim().replaceAll(RegExp(r'/+$'), ''),
            apiKey: apiKey.trim(),
          ),
          force: true,
        ));
      } catch (_) {}
    }
  }

  void setPalette(String id) {
    if (id == paletteId || !palettes.any((p) => p.id == id)) return;
    paletteId = id;
    unawaited(_prefs?.setString('paletteId', id));
    notifyListeners();
  }

  void setBodyFont(String f) {
    bodyFont = f;
    _persist();
    notifyListeners();
  }

  void setCodeFont(String f) {
    codeFont = f;
    _persist();
    notifyListeners();
  }

  void setLineHeight(double v) {
    lineHeight = v;
    notifyListeners();
  }

  void setFontSize(double v) {
    fontSizeN.value = v.clamp(11.0, 34.0).toDouble();
  }

  void setAutoTts(bool v) {
    autoTts = v;
    _persist();
    notifyListeners();
  }

  void setShowCost(bool v) {
    showCost = v;
    _persist();
    notifyListeners();
  }

  void setCurrency(String v) {
    currency = v;
    _persist();
    notifyListeners();
  }

  void setWebSearch(bool v) {
    webSearchEnabled = v;
    _persist();
    notifyListeners();
  }

  void setWebSearchMode(String v) {
    webSearchMode = v;
    _persist();
    notifyListeners();
  }

  void setSearchMode(String v) {
    if (!SearchModes.isKnownId(v)) return;
    searchMode = v;
    _persist();
    notifyListeners();
  }

  void setCustomSearchApiKey(String v) {
    customSearchApiKey = v;
    _persist();
  }

  void setSearchToolModel(String v) {
    searchToolModel = v;
    _persist();
    notifyListeners();
  }

  void setWebSearchSupported(bool v) {
    webSearchSupported = v;
    _persist();
    notifyListeners();
  }

  void setProviderSearchSupported(bool v) {
    providerSearchSupported = v;
    _persist();
    notifyListeners();
  }

  /// Явный выбор пользователя: сохраняется по текущей модели, чтобы при
  /// возврате к ней применился снова. Значение не валидируется по
  /// захардкоженному списку — список усилий даёт каталог.
  void setReasoningLevel(String v) {
    final trimmed = v.trim();
    if (trimmed.isEmpty) return;
    final model = store.model.modelId;
    if (model.isNotEmpty) {
      reasoningByModel[model] = trimmed;
    }
    reasoningLevel = trimmed;
    _persist();
    notifyListeners();
  }

  /// Вычисленный контроллером уровень для текущей модели — уходит в
  /// следующий POST. Per-model выбор не трогает: это «эффективное»
  /// значение, а не явный выбор пользователя.
  void applyReasoningLevel(String v) {
    final trimmed = v.trim();
    if (trimmed.isEmpty || reasoningLevel == trimmed) return;
    reasoningLevel = trimmed;
    _persist();
    notifyListeners();
  }

  /// Сохранённый пользователем уровень для конкретной модели, либо null.
  String? reasoningForModel(String modelId) {
    final key = modelId.trim();
    if (key.isEmpty) return null;
    return reasoningByModel[key];
  }

  void setAdvancedMode(bool v) {
    advancedMode = v;
    _persist();
    notifyListeners();
  }

  void setMcpEnabled(bool v) {
    mcpEnabled = v;
    _persist();
    notifyListeners();
  }
}

class ChatStore extends ChangeNotifier {
  final List<Chat> chats = [];
  Chat? current;
  ChatModel? _draftModel;
  bool _draftSearch = false;
  bool get searchEnabled => current?.searchEnabled ?? _draftSearch;

  Future<void> setSearchEnabled(bool enabled) async {
    final chat = current;
    if (chat == null) {
      _draftSearch = enabled;
    } else {
      chat.searchEnabled = enabled;
    }
    notifyListeners();
    if (chat != null) await save();
  }

  ChatModel get model => current?.selectedModel ?? _draftModel ?? defaultChatModel;

  /// A choice made in a chat never updates the global preset.
  Future<void> selectModel(ChatModel selection) async {
    if (selection.modelId.isEmpty) return;
    final chat = current;
    if (chat == null) {
      _draftModel = selection;
    } else {
      chat.selectedModel = selection;
    }
    notifyListeners();
    if (chat != null) await save();
  }

  /// Legacy media requests carry a model and a connection reference.
  /// Legacy text messages had no model metadata.
  void pinModel(Chat chat) {
    if (chat.selectedModel != null) return;
    final lastUser = chat.messages.reversed.where((m) => m.role == 'user').firstOrNull;
    final snap = lastUser?.generationSnapshot;
    if (snap != null && snap.modelId.trim().isNotEmpty &&
        snap.connectionId.isNotEmpty) {
      final id = snap.connectionId;
      chat.selectedModel = (
        modelId: snap.modelId.trim(),
        presetId: id.startsWith('preset:') ? id.substring(7) : '',
        connectionId: id,
      );
    } else {
      final selection = defaultChatModel;
      if (selection.modelId.isNotEmpty) chat.selectedModel = selection;
    }
  }

  ChatHistory? _history;
  WorkspaceDatabase? _database;
  bool _recovering = false;
  bool get recovering => _recovering || (_history?.recovering ?? false);
  final unsaved = ValueNotifier(false);
  final List<Project> projects = [];
  final List<MemoryEntry> memories = [];
  final List<ProjectFile> files = [];
  String? _draftProject;
  String? get projectId => current == null ? _draftProject : current!.projectId;
  Project? project(String? id) => projects.where((p) => p.id == id).firstOrNull;

  ProjectContext contextFor(Chat chat) {
    final scope = project(chat.projectId);
    if (chat.projectId != null && scope == null) {
      return const ProjectContext('', '');
    }
    return ProjectContext.resolve(scope, memories);
  }

  Future<void> putProject(Project item) async {
    final index = projects.indexWhere((p) => p.id == item.id);
    if (index < 0) {
      projects.add(item);
    } else {
      projects[index] = item;
    }
    notifyListeners();
    await save();
  }

  Future<void> removeProject(String id) async {
    projects.removeWhere((p) => p.id == id);
    memories.removeWhere((e) => e.projectId == id);
    files.removeWhere((f) => f.projectId == id);
    for (final chat in chats.where((c) => c.projectId == id)) {
      chat.projectId = null;
    }
    if (_draftProject == id) _draftProject = null;
    notifyListeners();
    await save();
  }

  Future<void> assign(Chat chat, String? id) async {
    if (!chats.contains(chat) || (id != null && project(id) == null)) return;
    chat.projectId = id;
    notifyListeners();
    await save();
  }

  Future<bool> putFile(ProjectFile item) async {
    if (project(item.projectId) == null) return false;
    files.removeWhere((f) => f.id == item.id);
    files.insert(0, item);
    notifyListeners();
    await save();
    return !unsaved.value;
  }

  Future<void> removeFile(String id) async {
    files.removeWhere((f) => f.id == id);
    notifyListeners();
    await save();
  }

  Future<void> putMemory(MemoryEntry item) async {
    if (item.projectId != null && project(item.projectId) == null) return;
    final index = memories.indexWhere((e) => e.id == item.id);
    if (index < 0) {
      memories.add(item);
    } else {
      memories[index] = item;
    }
    notifyListeners();
    await save();
  }

  Future<void> forget(String id) async {
    memories.removeWhere((e) => e.id == id);
    notifyListeners();
    await save();
  }

  Future<void> load({WorkspaceDatabase? database}) async {
    final p = await SharedPreferences.getInstance();
    final db = database ?? _database;
    _draftModel = null;
    _draftProject = null;
    _draftSearch = false;
    Object? cur;
    if (db != null) {
      final snapshot = await db.open(() => WorkspaceHistory.importLegacy(p),
          alreadyMigrated: p.getBool(WorkspaceHistory.marker) == true);
      final loaded = snapshot.chats.map(WorkspaceHistory.decode).toList();
      if (p.getBool(WorkspaceHistory.marker) != true &&
          !await p.setBool(WorkspaceHistory.marker, true)) {
        throw StateError('Could not confirm history migration');
      }
      _database = db;
      _history = null;
      _recovering = snapshot.recovering;
      projects..clear()..addAll(snapshot.projects);
      memories..clear()..addAll(snapshot.entries);
      files..clear()..addAll(snapshot.files);
      chats..clear()..addAll(loaded);
      cur = snapshot.current;
    } else {
      // Compatibility for legacy imports and isolated callers without SQLite.
      if (p.getBool(WorkspaceHistory.marker) == true) {
        throw StateError('SQLite history required');
      }
      final snapshot = ChatHistory.read(p);
      _history = snapshot.history;
      chats..clear()..addAll(snapshot.chats);
      cur = p.get('currentChat');
    }
    chats.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    current = chats.where((c) => c.id == cur).firstOrNull;
  }

  Future<void> save() async {
    try {
      final db = _database;
      if (db != null) {
        await db.save(WorkspaceData(
          chats: chats.map(WorkspaceHistory.encode),
          current: current?.id,
          projects: projects, entries: memories, files: files, recovering: recovering,
        ));
      } else {
        final p = await SharedPreferences.getInstance();
        if (p.getBool(WorkspaceHistory.marker) == true) {
          throw StateError('Refusing to overwrite migrated history');
        }
        final history = _history ??= ChatHistory.read(p).history;
        if (!await history.write(p, chats) ||
            !await p.setString('currentChat', current?.id ?? '')) {
          throw StateError('History write failed');
        }
      }
      unsaved.value = false;
    } catch (_) {
      unsaved.value = true;
    }
  }

  Chat createChat() {
    final selection = _draftModel ?? defaultChatModel;
    _draftModel = null;
    final c = Chat(id: newId(), projectId: _draftProject, searchEnabled: _draftSearch,
        selectedModel: selection.modelId.isEmpty ? null : selection);
    _draftSearch = false;
    _draftProject = null;
    chats.insert(0, c);
    current = c;
    notifyListeners();
    return c;
  }

  void open(Chat c) {
    _draftProject = null;
    _draftModel = null;
    _draftSearch = false;
    pinModel(c);
    current = c;
    notifyListeners();
    save();
  }

  void startNew({String? projectId}) {
    _draftProject = project(projectId)?.id;
    _draftModel = null;
    _draftSearch = false;
    current = null;
    notifyListeners();
    save();
  }

  void touch(Chat c) {
    c.updatedAt = DateTime.now();
    chats.remove(c);
    chats.insert(0, c);
    notifyListeners();
  }

  Future<void> rename(Chat chat, String title) async {
    final value = title.trim();
    if (value.isEmpty || value == chat.title || !chats.contains(chat)) return;
    chat.title = value;
    notifyListeners();
    await save();
  }

  Future<void> delete(Chat c) async {
    chats.remove(c);
    if (current == c) current = null;
    notifyListeners();
    await save();
  }
}
