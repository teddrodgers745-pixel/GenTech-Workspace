// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_state.dart';
import 'core/access/workspace_access.dart';
import 'features/access/access_screen.dart';
import 'core/auth/polza_auth_service.dart';
import 'core/auth/routerai_auth_service.dart';
import 'core/catalog/provider_catalog_service.dart';
import 'core/generation/generation_capability_resolver.dart';
import 'core/generation/reasoning_capability_resolver.dart';
import 'core/generation/search_capability_resolver.dart';
import 'core/storage.dart';
import 'core/workspace_history.dart';
import 'models/tool.dart';
import 'features/workspace/workspace_screen.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      const ['JetBrains Mono'],
      await rootBundle.loadString('assets/fonts/OFL.txt'),
    );
  });
  await _startWorkspace();
}

Future<void> _startWorkspace() async {
  try {
    await storage.init();
  } catch (_) {
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(palettes.first),
      home: const _VaultRetry(),
    ));
    return;
  }
  await settings.load();
  try {
    final db = await WorkspaceHistory.database();
    try {
      await store.load(database: db);
    } catch (_) {
      await db.close();
      rethrow;
    }
  } catch (_) {
    runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildTheme(settings.palette),
      home: const _VaultRetry(history: true),
    ));
    return;
  }
  await presets.load();
  await polzaAuth.load();
  await routerAiAuth.load();
  await workspaceAccess.initialize();
  await _seedDefaultTools();
  runApp(const GenTechChatApp());

  // Фоновая синхронизация уровней reasoning с каталогом OpenRouter:
  // запуск приложения не блокируется, сбой сети не влияет на работу.
  unawaited(_syncReasoningCapabilities());
  // Фоновая синхронизация медиа-параметров (видео/картинки) с OpenRouter:
  // TTL кэша 7 дней, сбой сети не влияет на запуск приложения.
  unawaited(_syncMediaCapabilities());
  // Фоновая синхронизация данных о нативном веб-поиске с OpenRouter:
  // TTL кэша 7 дней, сбой сети не влияет на запуск приложения.
  unawaited(_syncSearchCapabilities());
  // Фоновая синхронизация каталога моделей по подключениям (пресеты,
  // глобальные настройки, Polza-сессия): TTL 24 часа на подключение,
  // сбой сети не влияет на запуск приложения.
  unawaited(_syncProviderCatalog());
}

/// Загружает кэш каталога моделей по подключениям и обновляет его
/// (GET {baseUrl}/models для каждого подключения, TTL 24 часа).
/// Любая ошибка игнорируется: прежний кэш остаётся в силе.
Future<void> _syncProviderCatalog() async {
  try {
    await providerCatalog.syncAll();
  } catch (_) {
    // Не критично: каталог недоступен до следующей успешной синхронизации.
  }
}

/// Загружает сохранённый кэш данных о нативном поиске и обновляет его
/// по публичному эндпоинту OpenRouter /models. Любая ошибка игнорируется:
/// supportsNativeSearch в этом случае работает по fallback-префиксу.
Future<void> _syncSearchCapabilities() async {
  try {
    await SearchCapabilityResolver.loadCache();
    await SearchCapabilityResolver.syncCapabilities();
  } catch (_) {
    // Не критично: определение поиска продолжает работать по fallback.
  }
}

/// Загружает сохранённый кэш медиа-параметров и обновляет его по
/// эндпоинтам OpenRouter (видео и изображения). Любая ошибка игнорируется:
/// getCapability в этом случае вернёт null.
Future<void> _syncMediaCapabilities() async {
  try {
    await GenerationCapabilityResolver.loadCache();
    await GenerationCapabilityResolver.syncCapabilities();
  } catch (_) {
    // Не критично: параметры недоступны до следующей успешной синхронизации.
  }
}

/// Загружает сохранённый кэш уровней reasoning и обновляет его по
/// публичному эндпоинту OpenRouter /models. Любая ошибка игнорируется:
/// getCapability в этом случае отдаёт fallback.
Future<void> _syncReasoningCapabilities() async {
  try {
    await ReasoningCapabilityResolver.loadCache();
    await ReasoningCapabilityResolver.syncCapabilities();
  } catch (_) {
    // Не критично: интерфейс продолжает работать с fallback-уровнями.
  }
}

/// Базовые инструменты, которые появляются в списке по умолчанию:
/// «Погода», «Википедия» и «Калькулятор» (открытые GET-эндпоинты без ключей).
/// Инструмент добавляется, только если инструмента с таким именем ещё нет,
/// поэтому пользовательские инструменты никогда не перезаписываются.
Future<void> _seedDefaultTools() async {
  try {
    final tools = await storage.getTools(strict: true);
    final names = <String>{for (final t in tools) t.name};
    final defaults = <Tool>[
      Tool(
        id: newId(),
        name: 'Погода',
        description: 'Текущая погода: температура и ветер по открытому API.',
        endpoint:
            'https://api.open-meteo.com/v1/forecast?latitude=55.75&longitude=37.61&current_weather=true',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {}, "required": []}',
      ),
      Tool(
        id: newId(),
        name: 'Википедия',
        description: 'Поиск статей в энциклопедии по запросу.',
        endpoint:
            'https://ru.wikipedia.org/w/api.php?action=query&list=search&utf8=&format=json&srsearch={query}',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {"query": {"type": "string", '
            '"description": "Поисковый запрос"}}, "required": ["query"]}',
      ),
      Tool(
        id: newId(),
        name: 'Калькулятор',
        description: 'Вычисление математических выражений.',
        endpoint: 'https://api.mathjs.org/v4/?expr={query}',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {"query": {"type": "string", '
            '"description": "Математическое выражение, например 2*(3+4)"}}, '
            '"required": ["query"]}',
      ),
      Tool(
        id: newId(),
        name: 'Курсы валют',
        description: 'Актуальные курсы мировых валют относительно доллара США.',
        endpoint: 'https://open.er-api.com/v6/latest/USD',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {}, "required": []}',
      ),
      Tool(
        id: newId(),
        name: 'IP Геолокация',
        description: 'Определяет страну, город и провайдера по IP-адресу.',
        endpoint: 'http://ip-api.com/json/{query}',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {"query": {"type": "string", '
            '"description": "IP-адрес для проверки"}}, "required": ["query"]}',
      ),
      Tool(
        id: newId(),
        name: 'arXiv',
        description: 'Поиск научных статей и препринтов по запросу.',
        endpoint: 'http://export.arxiv.org/api/query?search_query=all:{query}',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {"query": {"type": "string", '
            '"description": "Поисковый запрос"}}, "required": ["query"]}',
      ),
      Tool(
        id: newId(),
        name: 'Hacker News',
        description: 'Идентификаторы самых популярных новостей сообщества.',
        endpoint: 'https://hacker-news.firebaseio.com/v0/topstories.json',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {}, "required": []}',
      ),
      Tool(
        id: newId(),
        name: 'Чтение страниц',
        description:
            'Загружает страницу по указанному URL и возвращает её текст (fetch).',
        endpoint: '{query}',
        method: 'GET',
        parametersSchema:
            '{"type": "object", "properties": {"query": {"type": "string", '
            '"description": "Полный URL страницы, начиная с http:// или '
            'https://"}}, "required": ["query"]}',
      ),
    ];
    var changed = false;
    for (final t in defaults) {
      if (names.contains(t.name)) continue;
      tools.add(t);
      changed = true;
    }
    if (changed) await storage.setTools(tools);
  } catch (_) {
    // Хранилище недоступно — не блокируем запуск приложения.
  }
}

class _VaultRetry extends StatefulWidget {
  final bool history;
  const _VaultRetry({this.history = false});

  @override
  State<_VaultRetry> createState() => _VaultRetryState();
}

class _VaultRetryState extends State<_VaultRetry> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.lock_outline,
                color: Theme.of(context).colorScheme.primary, size: 40),
            const SizedBox(height: 16),
            Text(widget.history ? 'Не удалось открыть историю чатов' : 'Не удалось открыть защищённое хранилище',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            const Text(
                'Проверьте, что устройство разблокировано и есть свободное место. Не очищайте данные приложения.',
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      await _startWorkspace();
                      if (mounted) setState(() => _busy = false);
                    },
              child: const Text('Повторить'),
            ),
          ]),
        ))),
      );
}

class GenTechChatApp extends StatelessWidget {
  const GenTechChatApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        return MaterialApp(
          title: 'GenTech Workspace',
          debugShowCheckedModeBanner: false,
          theme: buildTheme(settings.palette),
          builder: (context, navigator) => ValueListenableBuilder<bool>(
            valueListenable: storage.vault.unsaved,
            child: navigator,
            builder: (context, failed, child) => Column(children: [
              if (failed)
                Material(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: SafeArea(
                      bottom: false,
                      child: ListTile(
                        title: const Text(
                            'Изменения не сохранены. Повторите запись до выхода из приложения.'),
                        trailing: TextButton(
                          onPressed: storage.vault.flush,
                          child: const Text('Повторить'),
                        ),
                      )),
                ),
              ValueListenableBuilder<bool>(
                valueListenable: store.unsaved,
                builder: (context, pending, _) => pending
                    ? Material(child: SafeArea(bottom: false, child: ListTile(
                        title: const Text('Изменения в чатах и проектах не сохранены'),
                        trailing: TextButton(onPressed: store.save, child: const Text('Повторить')),
                      )))
                    : const SizedBox.shrink(),
              ),
              Expanded(child: child!),
            ]),
          ),
          home: const SplashScreen(),
        );
      },
    );
  }
}

/// Flutter-заставка использует уже загруженную тему.
/// Через 500 мс плавный переход на WorkspaceScreen.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  static void _enter(BuildContext context, bool connect) {
    unawaited(storage.setString('welcome_oauth_v1', 'seen'));
    Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => WorkspaceScreen(initialConnections: connect)));
  }

  @override
  void initState() {
    super.initState();
    Timer(const Duration(milliseconds: 500), () async {
      final welcome = await storage.getString('welcome_oauth_v1') != 'seen';
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          pageBuilder: (routeContext, _, __) => welcome
              ? WelcomeScreen(onContinue: (connect) => _enter(routeContext, connect))
              : const WorkspaceScreen(),
          transitionsBuilder: (_, anim, __, child) {
            return FadeTransition(opacity: anim, child: child);
          },
          transitionDuration: const Duration(milliseconds: 400),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: palettes.first.bg,
      body: Center(
        child: Container(
          width: 104,
          height: 104,
          decoration: BoxDecoration(
            color: palettes.first.card,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Center(
            child: Icon(
              Icons.auto_awesome,
              size: 52,
              color: palettes.first.accent,
            ),
          ),
        ),
      ),
    );
  }
}

// build trigger
// build trigger re-run
// build trigger 3
