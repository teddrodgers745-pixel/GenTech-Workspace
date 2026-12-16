// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../app_state.dart';
import '../core/storage.dart';
import '../models.dart';
// ignore: unused_import
import '../core/auth/polza_auth_service.dart';
// ignore: unused_import
import '../core/auth/routerai_auth_service.dart';
import '../core/catalog/provider_catalog_service.dart';

/// Секция «НОВОЕ ПОДКЛЮЧЕНИЕ» в настройках: ручной ввод Base URL и
/// API-ключа для сторонних OpenAI-совместимых API.
///
/// Идёт отдельной секцией НИЖЕ карточек OAuth-подключений (Polza AI,
/// RouterAI): у каждого OAuth-подключения своя кнопка «Загрузить модели»
/// ВНУТРИ его карточки, поэтому здесь нет ни глобального статуса
/// «Активное подключение», ни дублирующей кнопки для OAuth-сессий.
/// Загрузка моделей использует исключительно введённые здесь адрес и
/// ключ; после успешной загрузки список моделей остаётся под секцией
/// и не исчезает. Подключение сохраняется отдельным профилем только по кнопке.
class GlobalConnectionSection extends StatefulWidget {
  const GlobalConnectionSection({super.key});

  @override
  State<GlobalConnectionSection> createState() =>
      _GlobalConnectionSectionState();
}

class _GlobalConnectionSectionState extends State<GlobalConnectionSection> {
  late final TextEditingController _url;
  late final TextEditingController _key;
  late final TextEditingController _model;
  bool _showKey = false;
  bool _loadingModels = false;
  String? _modelsError;
  List<String> _models = const <String>[];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController();
    _key = TextEditingController();
    _model = TextEditingController();
  }

  @override
  void dispose() {
    _url.dispose();
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  void _connectionChanged() {
    setState(() {
      _models = const <String>[];
      _modelsError = null;
      _model.clear();
    });
  }

  Uri? _validatedBase() {
    final uri = Uri.tryParse(_url.text.trim().replaceAll(RegExp(r'/+$'), ''));
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
        uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
      _snack('Укажите корректный HTTPS Base URL без логина и параметров');
      return null;
    }
    return uri;
  }

  Future<void> _save() async {
    if (_saving || _loadingModels) return;
    final base = _validatedBase();
    if (base == null) return;
    final key = _key.text.trim();
    final model = _model.text.trim();
    if (key.isEmpty || model.isEmpty) {
      _snack('Введите API-ключ и ID модели');
      return;
    }
    setState(() => _saving = true);
    try {
      final preset = Preset(id: newId(), name: '${base.host} · $model',
        providerId: 'manual', baseUrl: base.toString(), apiKey: key, model: model);
      await presets.upsert(preset);
      await presets.setActive(preset.id);
      unawaited(providerCatalog.sync(CatalogConnection(
        id: 'preset:${preset.id}', baseUrl: preset.baseUrl, apiKey: key), force: true));
      if (!mounted) return;
      _url.clear();
      _key.clear();
      _connectionChanged();
      _snack(storage.vault.unsaved.value
          ? 'Профиль выбран в памяти. Повторите запись в хранилище.'
          : 'Подключение сохранено в профилях и выбрано');
    } catch (_) {
      if (mounted) _snack('Не удалось сохранить подключение');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _snack(String text) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  /// GET {Base URL}/models по ВВЕДЁННЫМ здесь адресу и ключу.
  Future<void> _loadModels() async {
    if (_loadingModels) return;
    final uri = _validatedBase();
    if (uri == null) return;
    final base = uri.toString();
    final key = _key.text.trim();
    if (key.isEmpty) {
      _snack('Введите API-ключ');
      return;
    }
    setState(() { _loadingModels = true; _modelsError = null; _models = const <String>[]; });
    try {
      final resp = await http
          .get(
            Uri.parse('$base/models'),
            headers: <String, String>{'Authorization': 'Bearer $key'},
          )
          .timeout(const Duration(seconds: 30));
      if (!mounted) return;
      if (resp.statusCode != 200) {
        setState(() {
          _loadingModels = false;
          _modelsError =
              'Ошибка ${resp.statusCode}. Проверьте ключ и адрес.';
        });
        return;
      }
      final ids = <String>{};
      try {
        final j = jsonDecode(resp.body);
        if (j is Map && j['data'] is List) {
          for (final e in (j['data'] as List)) {
            String? id;
            if (e is Map) {
              final v = e['id'] ?? e['name'];
              if (v is String && v.trim().isNotEmpty) id = v.trim();
            } else if (e is String && e.trim().isNotEmpty) {
              id = e.trim();
            }
            if (id != null) ids.add(id);
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        if (ids.isNotEmpty) {
          _models = ids.toList()..sort();
          _modelsError = null;
        } else {
          _modelsError = 'Сервер не вернул ни одной модели.';
        }
      });
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _modelsError = 'Сервер не ответил за 30 секунд.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _modelsError =
            'Не удалось загрузить модели: проверьте адрес и сеть.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final p = settings.palette;
        final dropdownValue =
            _models.contains(_model.text.trim()) ? _model.text.trim() : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'НОВОЕ ПОДКЛЮЧЕНИЕ',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: p.accent,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Сторонний OpenAI-совместимый API: введите Base URL и '
              'API-ключ, затем загрузите список моделей.',
              style: TextStyle(color: p.muted, fontSize: 13),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _url,
              autocorrect: false,
              keyboardType: TextInputType.url,
              cursorColor: p.accent,
              enabled: !_loadingModels && !_saving,
              onChanged: (_) => _connectionChanged(),
              decoration: const InputDecoration(
                labelText: 'Base URL',
                hintText: 'https://api.example.com/v1',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _key,
              obscureText: !_showKey,
              autocorrect: false,
              enableSuggestions: false,
              cursorColor: p.accent,
              enabled: !_loadingModels && !_saving,
              onChanged: (_) => _connectionChanged(),
              decoration: InputDecoration(
                labelText: 'API-ключ',
                suffixIcon: IconButton(
                  tooltip: _showKey ? 'Скрыть ключ' : 'Показать ключ',
                  icon: Icon(
                    _showKey ? Icons.visibility_off : Icons.visibility,
                  ),
                  onPressed: () => setState(() => _showKey = !_showKey),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _model,
              autocorrect: false,
              cursorColor: p.accent,
              enabled: !_loadingModels && !_saving,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Модель',
                hintText: 'ID модели',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _loadingModels || _saving ? null : _loadModels,
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: p.accent.withValues(alpha: 0.6),
                  width: 1,
                ),
              ),
              icon: _loadingModels
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.keyboard_double_arrow_down, size: 24),
              label: const Text('Загрузить модели'),
            ),
            if (_modelsError != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  _modelsError!,
                  style: TextStyle(color: p.muted, fontSize: 13),
                ),
              ),
            if (_models.isNotEmpty) ...[
              const SizedBox(height: 4),
              DropdownButtonFormField<String>(
                key: ValueKey<String?>(dropdownValue),
                initialValue: dropdownValue,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Выберите модель',
                ),
                items: [
                  for (final m in _models)
                    DropdownMenuItem<String>(
                      value: m,
                      child: Text(
                        m,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving || _loadingModels ? null : (v) {
                  if (v == null) return;
                  _model.text = v;
                  _model.selection =
                      TextSelection.collapsed(offset: v.length);
                  setState(() {});
                },
              ),
            ],
            const SizedBox(height: 8),
            FilledButton.icon(onPressed: _saving || _loadingModels ? null : _save,
              icon: const Icon(Icons.save_outlined), label: const Text('Сохранить подключение')),
          ],
        );
      },
    );
  }
}

