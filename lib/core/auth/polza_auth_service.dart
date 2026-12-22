// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_state.dart';
import 'oauth_callback.dart';
import '../catalog/provider_catalog_service.dart';
import '../storage.dart';
import '../providers/polza_api.dart';
import '../network/network_diagnostics.dart';

/// Глобальный экземпляр сервиса авторизации Polza AI.
final PolzaAuthService polzaAuth = PolzaAuthService();

/// Состояния процесса авторизации Polza AI.
enum PolzaAuthStatus { unauthenticated, authenticating, authenticated, error }

/// Профиль, баланс и лимиты авторизованного пользователя Polza AI.
class PolzaAccountInfo {
  final String userId;
  final String email;
  final String label;
  final double? balance;
  final String currency;
  final double? creditLimit;
  final double? usedCredits;
  final double? available, reserved, remainingLimit, usageDaily, usageWeekly, usageMonthly;
  final String? limitReset;
  final bool limitKnown;
  final DateTime updatedAt;

  const PolzaAccountInfo({
    this.userId = '',
    this.email = '',
    this.label = 'Polza AI Аккаунт',
    this.balance,
    this.currency = 'RUB',
    this.creditLimit,
    this.usedCredits,
    this.available,
    this.reserved,
    this.remainingLimit,
    this.usageDaily,
    this.usageWeekly,
    this.usageMonthly,
    this.limitReset,
    this.limitKnown = false,
    required this.updatedAt,
  });

  /// Values belong to different scopes. Account funds, spendable funds and
  /// remaining key allowance must never be inferred from each other.
  factory PolzaAccountInfo.fromApi(Map? wallet, Map? key, {String userId = ''}) {
    final limit = _toDouble(key?['limit']);
    return PolzaAccountInfo(
      userId: userId,
      balance: _toDouble(wallet?['amount']),
      available: _toDouble(wallet?['available']),
      reserved: _toDouble(wallet?['reservedAmount']),
      creditLimit: limit,
      remainingLimit: _toDouble(key?['limit_remaining']),
      limitKnown: limit != null || (key != null && key.containsKey('limit') && key['limit']==null),
      limitReset: key?['limit_reset']?.toString(),
      usedCredits: _toDouble(key?['usage']),
      usageDaily: _toDouble(key?['usage_daily']),
      usageWeekly: _toDouble(key?['usage_weekly']),
      usageMonthly: _toDouble(key?['usage_monthly']),
      updatedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'userId': userId,
        'email': email,
        'label': label,
        'balance': balance,
        'currency': currency,
        'creditLimit': creditLimit,
        'usedCredits': usedCredits,
        'available': available,
        'reserved': reserved,
        'remainingLimit': remainingLimit,
        'limitKnown': limitKnown,
        'limitReset': limitReset,
        'usageDaily': usageDaily,
        'usageWeekly': usageWeekly,
        'usageMonthly': usageMonthly,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory PolzaAccountInfo.fromJson(Map<String, dynamic> json) {
    return PolzaAccountInfo(
      userId: (json['userId'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      label: (json['label'] ?? 'Polza AI Аккаунт').toString(),
      balance: _toDouble(json['balance']),
      currency: (json['currency'] ?? 'RUB').toString(),
      creditLimit: _toDouble(json['creditLimit']),
      usedCredits: _toDouble(json['usedCredits']),
      available: _toDouble(json['available']),
      reserved: _toDouble(json['reserved']),
      remainingLimit: _toDouble(json['remainingLimit']),
      limitKnown: json['limitKnown']==true,
      limitReset: json['limitReset']?.toString(),
      usageDaily: _toDouble(json['usageDaily']),
      usageWeekly: _toDouble(json['usageWeekly']),
      usageMonthly: _toDouble(json['usageMonthly']),
      updatedAt: DateTime.tryParse((json['updatedAt'] ?? '').toString()) ??
          DateTime.now(),
    );
  }

  static double? _toDouble(Object? v) {
    final value = v is num ? v.toDouble() : v is String ? double.tryParse(v.trim().replaceAll(',', '.')) : null;
    return value != null && value.isFinite ? value : null;
  }

}

/// Параметры рукопожатия OAuth 2.0 PKCE (RFC 7636).
class PkcePair {
  final String codeVerifier;
  final String codeChallenge;
  final String state;

  const PkcePair({
    required this.codeVerifier,
    required this.codeChallenge,
    required this.state,
  });

  /// code_verifier: 64 случайных байта -> base64url без паддинга (86
  /// символов [A-Za-z0-9-_], допустимо 43-128). state: 16 случайных
  /// байта. code_challenge: BASE64URL(SHA256(ASCII(verifier))).
  static PkcePair generate() {
    final rnd = Random.secure();
    final verifierBytes = List<int>.generate(64, (_) => rnd.nextInt(256));
    final stateBytes = List<int>.generate(16, (_) => rnd.nextInt(256));
    final verifier = _b64u(verifierBytes);
    final state = _b64u(stateBytes);
    final digest = sha256.convert(ascii.encode(verifier)).bytes;
    return PkcePair(
      codeVerifier: verifier,
      codeChallenge: _b64u(digest),
      state: state,
    );
  }

  static String _b64u(List<int> bytes) =>
      base64UrlEncode(bytes).replaceAll('=', '');
}

/// Хранилище OAuth-ключа Polza AI и кэша профиля.
class SecureTokenStore {
  static const String _kAccessKey = 'polza_secure_access_token_v1';
  static const String _kAccountKey = 'polza_account_info_v1';

  Future<void> saveTokens({required String accessToken}) =>
      storage.setString(_kAccessKey, accessToken);

  Future<String?> readAccessToken() async {
    final raw = await storage.getString(_kAccessKey);
    if (raw == null || raw.isEmpty) return null;
    if (!raw.startsWith('pza_')) {
      await storage.setString(_kAccessKey, '');
      return null;
    }
    return raw;
  }

  Future<void> saveAccount(PolzaAccountInfo info) =>
      storage.setString(_kAccountKey, jsonEncode(info.toJson()));

  Future<PolzaAccountInfo?> readAccount() async {
    final raw = await storage.getString(_kAccountKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PolzaAccountInfo.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> clear() async {
    await storage.vault.update({_kAccessKey: '', _kAccountKey: ''});
  }
}

/// Сервис авторизации через Polza AI по OAuth 2.0 PKCE.
class PolzaAuthService extends ChangeNotifier {
  static const String polzaBaseUrl = PolzaApi.base;
  static const String polzaAuthEndpoint = 'https://polza.ai/api/auth/authorize';
  static const String polzaTokenEndpoint = 'https://polza.ai/api/auth/token';
  static const String polzaBillingUrl = 'https://polza.ai/dashboard/billing';
  static const String defaultModel = 'deepseek/deepseek-chat';

  /// Имя приложения, которое Polza ожидает в параметре app_name.
  static const String appName = 'GenTech Workspace';

  final SecureTokenStore _tokenStore = SecureTokenStore();
  final Dio _dio = Dio(
    BaseOptions(
      followRedirects: false,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
    ),
  );

  PolzaAuthStatus _status = PolzaAuthStatus.unauthenticated;
  String? _accessToken;
  PolzaAccountInfo? _account;
  String? _errorMessage;
  bool _loadingBalance = false;
  int _revision = 0;
  bool _partialAccount = false;
  bool get partialAccount => _partialAccount;

  PkcePair? _pendingPkce;
  String? _pendingRedirectUri;
  HttpServer? _loopbackServer;
  Timer? _timeoutTimer;
  bool _isExchanging = false;

  PolzaAuthStatus get status => _status;

  String get accessToken => _accessToken ?? '';

  bool get isAuthenticated =>
      _status == PolzaAuthStatus.authenticated &&
      (_accessToken != null && _accessToken!.isNotEmpty);
  bool get isAuthenticating => _status == PolzaAuthStatus.authenticating;
  bool get isLoadingBalance => _loadingBalance;
  PolzaAccountInfo? get account => _account;
  String? get errorMessage => _errorMessage;

  /// Маскированное представление токена для показа в UI.
  String get maskedToken {
    final t = _accessToken ?? '';
    if (t.isEmpty) return '';
    if (t.length <= 10) return '••••••••';
    final prefix = t.substring(0, min(7, t.length));
    final suffix = t.substring(t.length - 4);
    return '$prefix••••$suffix';
  }

  /// Алиас: запуск входа в один клик.
  Future<void> login() => startOAuthPkceFlow();

  /// Восстановление сессии при старте приложения.
  Future<void> load() async {
    try {
      _accessToken = await _tokenStore.readAccessToken();
      _account = await _tokenStore.readAccount();

      if (_accessToken != null && _accessToken!.isNotEmpty) {
        _status = PolzaAuthStatus.authenticated;
        if (settings.apiKey.trim().isEmpty) applyToSettings();
        notifyListeners();
        unawaited(refreshAccountStatus());
        _syncCatalog(_accessToken!);
      }
    } catch (_) {
      _status = PolzaAuthStatus.unauthenticated;
    }
  }

  /// Автозагрузка каталога моделей Polza (providerCatalog.sync):
  /// вызывается при восстановлении сессии на старте приложения и после
  /// успешного OAuth-входа — пользователю не нужно каждый раз нажимать
  /// «Загрузить модели». Ошибки сети игнорируются.
  void _syncCatalog(String token) {
    try {
      unawaited(providerCatalog.sync(
        CatalogConnection(
          id: 'polza',
          baseUrl: polzaBaseUrl,
          apiKey: token,
        ),
        force: true,
      ));
    } catch (_) {}
  }

  /// Запуск входа в один клик.
  Future<void> startOAuthPkceFlow() async {
    if (_accessToken != null && _accessToken!.isNotEmpty) {
      _status = PolzaAuthStatus.authenticated;
      _errorMessage = null;
      notifyListeners();
      return;
    }

    await _stopLoopbackServer();
    _isExchanging = false;
    _errorMessage = null;
    _status = PolzaAuthStatus.authenticating;
    notifyListeners();

    final pkce = PkcePair.generate();
    _pendingPkce = pkce;

    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } catch (_) {
      cancelAuthFlow(
        error: 'Не удалось запустить локальный callback-сервер. '
            'Проверьте сеть и повторите.',
      );
      return;
    }
    if (!identical(pkce, _pendingPkce)) {
      await server.close(force: true);
      return;
    }
    _loopbackServer = server;
    final redirectUri = 'http://127.0.0.1:${server.port}/auth/polza/callback';
    _pendingRedirectUri = redirectUri;

    // Передаем pkce и redirectUri локально в слушатель, чтобы исключить рассинхрон
    unawaited(_listenLoopback(server, pkce, redirectUri));

    _timeoutTimer?.cancel();
    _timeoutTimer = Timer(const Duration(minutes: 5), () {
      if (_status == PolzaAuthStatus.authenticating) {
        cancelAuthFlow(
          error: 'Время ожидания входа в браузере истекло. Попробуйте снова.',
        );
      }
    });

    final authUri = Uri.parse(polzaAuthEndpoint).replace(
      queryParameters: <String, String>{
        'response_type': 'code',
        'callback_url': redirectUri,
        'code_challenge': pkce.codeChallenge,
        'code_challenge_method': 'S256',
        'state': pkce.state,
        'app_name': appName,
      },
    );

    try {
      final launched = await launchUrl(
        authUri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched) {
        cancelAuthFlow(error: 'Не удалось открыть браузер для входа.');
      }
    } catch (_) {
      cancelAuthFlow(error: 'Ошибка запуска браузера. Проверьте его наличие.');
    }
  }

  Future<void> _listenLoopback(
    HttpServer server,
    PkcePair sessionPkce,
    String sessionRedirectUri,
  ) async {
    try {
      await for (final HttpRequest request in server) {
        final uri = request.uri;

        // Игнорируем запросы иконок (favicon.ico) и preflight-запросы браузера
        if (request.method == 'OPTIONS' || uri.path.contains('favicon')) {
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
          continue;
        }

        if (request.method != 'GET' ||
            !identical(sessionPkce, _pendingPkce) ||
            !validCallback(uri, sessionRedirectUri, sessionPkce.state)) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          continue;
        }

        request.response.headers.set('Cache-Control', 'no-store');
        request.response.headers.set('Referrer-Policy', 'no-referrer');
        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType =
            ContentType('text', 'html', charset: 'utf-8');
        request.response.write(_callbackHtml);
        await request.response.close();

        await handleCallbackUri(uri);
        break;
      }
    } catch (_) {
      // Сервер закрыт либо соединение оборвано — не критично.
    } finally {
      if (_loopbackServer == server) {
        await _stopLoopbackServer();
      } else {
        try {
          await server.close(force: true);
        } catch (_) {}
      }
    }
  }

  static const String _callbackHtml = '''
<!DOCTYPE html>
<html lang="ru">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>GenTech Workspace — Polza AI</title>
  <style>
    body { background:#1B1A19; color:#F5F2EB; font-family:system-ui,sans-serif;
           display:flex; align-items:center; justify-content:center;
           height:100vh; margin:0; text-align:center; }
    .card { background:#262422; padding:32px; border-radius:24px;
            border:1px solid #3D3935; max-width:380px; }
    h2 { color:#D99A6C; margin-top:0; }
    p { color:#A8A096; line-height:1.5; }
  </style>
</head>
<body>
  <div class="card">
    <h2>Вернитесь в GenTech Workspace</h2>
    <p>Проверьте результат входа в приложении. Эту вкладку можно закрыть.</p>
  </div>
</body>
</html>
''';

  /// Обрабатывает редирект от провайдера.
  Future<bool> handleCallbackUri(Uri uri) async {
    final session = _pendingPkce;
    final redirect = _pendingRedirectUri;
    if (_isExchanging || session == null || redirect == null ||
        !validCallback(uri, redirect, session.state)) return false;
    if (uri.queryParameters.containsKey('error')) {
      cancelAuthFlow(error: 'Вход отклонён. Попробуйте снова.');
      return false;
    }
    return _exchangeCodeForToken(uri.queryParameters['code']!.trim());
  }

  Future<bool> _exchangeCodeForToken(String code) async {
    if (_isExchanging) return false;
    _isExchanging = true;

    final pkce = _pendingPkce;
    final callbackUrl = _pendingRedirectUri ?? '';
    final codeVerifier = pkce?.codeVerifier ?? '';

    if (callbackUrl.isEmpty || codeVerifier.isEmpty) {
      _isExchanging = false;
      cancelAuthFlow(error: 'PKCE-сессия истекла. Запустите вход заново.');
      return false;
    }

    final payload = <String, dynamic>{
      'grant_type': 'authorization_code',
      'code': code,
      'code_verifier': codeVerifier,
      'callback_url': callbackUrl,
    };

    try {
      // 1. Основной запрос в формате JSON (согласно документации Polza AI)
      var response = await _dio.post<String>(
        polzaTokenEndpoint,
        data: jsonEncode(payload),
        options: Options(
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
        ),
      );

      if (!identical(pkce, _pendingPkce)) return false;
      var body = response.data ?? '';
      var status = response.statusCode ?? 0;

      // 2. Если сервер вернул 400 и жалуется на redirect_uri или формат,
      // пробуем x-www-form-urlencoded с дублированием redirect_uri (стандарт RFC 6749)
      if (status == 400 &&
          (body.contains('redirect_uri') ||
              body.contains('invalid_request') ||
              body.contains('grant_type'))) {
        final fallbackPayload = <String, String>{
          'grant_type': 'authorization_code',
          'code': code,
          'code_verifier': codeVerifier,
          'callback_url': callbackUrl,
          'redirect_uri': callbackUrl,
        };
        final retryRes = await _dio.post<String>(
          polzaTokenEndpoint,
          data: fallbackPayload,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: const <String, String>{
              'Accept': 'application/json',
            },
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
          ),
        );
        if (!identical(pkce, _pendingPkce)) return false;
        if ((retryRes.statusCode ?? 0) >= 200 &&
            (retryRes.statusCode ?? 0) < 300) {
          response = retryRes;
          body = retryRes.data ?? '';
          status = retryRes.statusCode ?? 0;
        }
      }

      if (status >= 200 && status < 300) {
        Map<String, dynamic> data = <String, dynamic>{};
        try {
          final decoded = jsonDecode(body);
          if (decoded is Map) {
            data = Map<String, dynamic>.from(decoded);
            if (data['data'] is Map) {
              data = Map<String, dynamic>.from(data['data'] as Map);
            }
          }
        } catch (_) {}

        final key = (data['key'] ??
                data['api_key'] ??
                data['access_token'] ??
                '')
            .toString()
            .trim();
        final userId = (data['user_id'] ?? data['id'] ?? '').toString().trim();

        if (key.startsWith('pza_')) {
          _isExchanging = false;
          return _finalizeLogin(accessToken: key, userId: userId);
        }

        _isExchanging = false;
        cancelAuthFlow(
          error: 'Сервер Polza вернул ответ без ключа pza_. '
              'HTTP $status.',
        );
        return false;
      }

      _isExchanging = false;
      cancelAuthFlow(
        error: 'Не удалось обменять код авторизации на токен Polza AI. '
            'HTTP $status.',
      );
      return false;
    } catch (e) {
      if (!identical(pkce, _pendingPkce)) return false;
      _isExchanging = false;
      final dns = NetworkDiagnostics.isDnsFailure(e);
      cancelAuthFlow(
        error: dns
            ? 'Не удалось определить IP-адрес polza.ai. Проверьте VPN, '
                'частный DNS и интернет, затем войдите заново.'
            : 'Не удалось связаться с Polza AI при авторизации. '
                'Проверьте подключение и попробуйте снова.',
      );
      return false;
    }
  }

  Future<bool> _finalizeLogin({
    required String accessToken,
    String userId = '',
  }) async {
    _timeoutTimer?.cancel();
    _pendingPkce = null;
    _pendingRedirectUri = null;
    _isExchanging = false;
    await _stopLoopbackServer();

    _accessToken = accessToken;
    _status = PolzaAuthStatus.authenticated;
    _errorMessage = null;

    _revision++;
    _loadingBalance = false;
    _partialAccount = false;
    _account = PolzaAccountInfo(userId:userId, updatedAt: DateTime.now());

    await _tokenStore.saveTokens(accessToken: accessToken);
    await _tokenStore.saveAccount(_account!);
    applyToSettings();
    notifyListeners();
    unawaited(refreshAccountStatus());
    _syncCatalog(accessToken);
    return true;
  }

  /// Прописывает URL, ключ Polza AI и модель в активные настройки.
  void applyToSettings() {
    final token = _accessToken;
    if (token == null || token.isEmpty) return;
    final currentModel = settings.model.trim();
    settings.setConnection(
      url: polzaBaseUrl,
      key: token,
      mdl: currentModel.isEmpty ? defaultModel : currentModel,
    );
  }

  /// Запрашивает актуальный баланс и лимиты аккаунта из API Polza.
  Future<void> refreshAccountStatus() async {
    final token = _accessToken;
    if (token == null || token.isEmpty || _loadingBalance) return;
    final revision = ++_revision;
    _loadingBalance = true;
    notifyListeners();

    Future<Map?> read(String endpoint) async {
      try {
        final response = await _dio.get<dynamic>(endpoint, options:Options(
          followRedirects:false,
          headers:{'Authorization':'Bearer $token','Accept':'application/json'},
        ));
        if(response.statusCode==200 && response.data is Map) return response.data as Map;
      } catch (_) {
        // A failure of one endpoint does not invalidate the other or the login.
      }
      return null;
    }

    try {
      final results = await Future.wait([read(PolzaApi.balance), read(PolzaApi.key)]);
      if (revision != _revision || token != _accessToken) return;
      final updated = PolzaAccountInfo.fromApi(results.first,results.last,userId:_account?.userId??'');
      _partialAccount = updated.available==null || updated.balance==null || !updated.limitKnown;
      _account = updated;
      await _tokenStore.saveAccount(updated);
    } finally {
      if(revision==_revision){
        _loadingBalance = false;
        notifyListeners();
      }
    }
  }

  /// Отмена текущего ожидания авторизации.
  void cancelAuthFlow({String? error}) {
    _timeoutTimer?.cancel();
    _pendingPkce = null;
    _pendingRedirectUri = null;
    _isExchanging = false;
    unawaited(_stopLoopbackServer());
    _errorMessage = error;
    _status = error != null
        ? PolzaAuthStatus.error
        : (_accessToken != null && _accessToken!.isNotEmpty
            ? PolzaAuthStatus.authenticated
            : PolzaAuthStatus.unauthenticated);
    notifyListeners();
  }

  /// Выход из аккаунта Polza AI с очисткой хранилища.
  Future<void> logout() async {
    _timeoutTimer?.cancel();
    _pendingPkce = null;
    _pendingRedirectUri = null;
    _isExchanging = false;
    await _stopLoopbackServer();

    _revision++;
    _loadingBalance = false;
    _partialAccount = false;
    final oldToken = _accessToken;
    _accessToken = null;
    _account = null;
    _errorMessage = null;
    _status = PolzaAuthStatus.unauthenticated;
    await _tokenStore.clear();
    if (oldToken != null) await presets.clearCredential(oldToken);

    if (oldToken != null &&
        oldToken.isNotEmpty &&
        settings.apiKey.trim() == oldToken.trim()) {
      settings.setConnection(key: '');
      await settings.saveNow();
    }
    notifyListeners();
  }

  Future<void> _stopLoopbackServer() async {
    final s = _loopbackServer;
    _loopbackServer = null;
    if (s != null) {
      try {
        await s.close(force: true);
      } catch (_) {}
    }
  }
}
