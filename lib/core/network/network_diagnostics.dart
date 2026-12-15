// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:io';

/// No credentials, no generation requests, no automatic retries.
abstract final class NetworkDiagnostics {
  static bool validHost(String host) =>
      host.length <= 253 &&
      RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.-]*$').hasMatch(host);

  static bool isDnsFailure(Object? error) {
    final text = error.toString().toLowerCase();
    return text.contains('failed host lookup') ||
        text.contains('no address associated with hostname') ||
        text.contains('name or service not known') ||
        text.contains('temporary failure in name resolution');
  }

  static String safeHost(String host) => validHost(host) ? host : '';

  /// Проверка системного DNS и HTTPS без ключа, тела и редиректов.
  /// Любой HTTP-статус означает, что сервер ответил, но не проверяет API.
  static Future<String> check(String host) async {
    if (!validHost(host)) return 'Не удалось определить адрес провайдера.';
    try {
      final addresses = await InternetAddress.lookup(host)
          .timeout(const Duration(seconds: 8));
      if (addresses.isEmpty) return 'DNS: адрес не найден ($host).';
    } catch (_) {
      return 'DNS: не удалось найти адрес $host. Проверьте VPN, '
          'частный DNS и подключение к интернету.';
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri(scheme: 'https', host: host, path: '/');
      final request = await client.headUrl(uri).timeout(const Duration(seconds: 8));
      request.followRedirects = false;
      final response = await request.close().timeout(const Duration(seconds: 8));
      return 'DNS: успешно. HTTPS: сервер ответил (HTTP ${response.statusCode}). '
          'Ключ и генерация не проверялись.';
    } catch (_) {
      return 'DNS: успешно. HTTPS: соединение не установлено. '
          'Проверьте VPN, сеть и доступность сервера.';
    } finally {
      client.close(force: true);
    }
  }
}
