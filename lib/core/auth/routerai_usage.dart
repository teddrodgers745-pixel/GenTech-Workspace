import 'package:dio/dio.dart';

/// Account credit and key limits are independent, both denominated in RUB.
class RouterAiUsage {
  final double? credits, limit, remaining, monthly, total;
  final String? reset;
  final bool disabled;

  const RouterAiUsage(
      {this.credits,
      this.limit,
      this.remaining,
      this.monthly,
      this.total,
      this.reset,
      this.disabled = false});

  factory RouterAiUsage.fromResponses(Object? balance, Object? key) {
    Map data(Object? response) => response is Map && response['data'] is Map
        ? response['data'] as Map
        : const {};
    double? amount(Object? v) {
      final n = double.tryParse('$v');
      return n != null && n.isFinite ? n : null;
    }

    final k = data(key);
    return RouterAiUsage(
      credits: amount(data(balance)['credits']),
      limit: amount(k['limit']),
      remaining: amount(k['limit_remaining']),
      monthly: amount(k['usage_monthly']),
      total: amount(k['usage']),
      reset: k['limit_reset']?.toString(),
      disabled: k['disabled'] == true,
    );
  }

  static Future<RouterAiUsage> fetch(String token) async {
    final client = Dio(BaseOptions(
      baseUrl: 'https://routerai.ru/api/v1/',
      headers: {'Authorization': 'Bearer $token'},
      followRedirects: false,
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 10),
    ));
    Future<Object?> read(String path) async {
      try {
        return (await client.get<Object?>(path)).data;
      } on DioException {
        return null;
      }
    }

    try {
      final replies = await Future.wait([read('credits'), read('key')]);
      return RouterAiUsage.fromResponses(replies.first, replies.last);
    } finally {
      client.close();
    }
  }
}
