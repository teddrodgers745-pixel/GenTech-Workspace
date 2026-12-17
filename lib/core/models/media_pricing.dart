import '../utils/currency_format.dart';

/// Catalog estimates are in rubles. A missing tariff is distinct from a free one.
abstract final class MediaPricing {
  static double? _amount(Object? value) {
    final n = double.tryParse('$value'.replaceAll(',', '.'));
    return n != null && n.isFinite && n >= 0 ? n : null;
  }

  static double? reportedRub(Object? body, String base) {
    if (body is! Map) return null;
    final host = Uri.tryParse(base)?.host;
    for (final node in [body, body['data'], body['result']]) {
      if (node is! Map) continue;
      for (final usage in [node['usage'], node]) {
        if (usage is! Map) continue;
        final rub = _amount(usage['cost_rub']);
        if (rub != null) return rub;
        final amount = _amount(usage['cost'] ?? usage['total_cost']);
        final code = usage['currency']?.toString().toUpperCase() ??
            (host == 'routerai.ru' || host == 'polza.ai' ? 'RUB' : '');
        final rate = CurrencyFormat.rubRates[code];
        if (amount != null && rate != null) return amount * rate;
      }
    }
    return null;
  }

  static double? estimateVideoRub(
      Map<String, dynamic> media, int? seconds, String? resolution) {
    final res = (resolution ?? media['resolution_default'] ?? '')
        .toString()
        .toLowerCase();
    double? timed(double? price) =>
        price == null || seconds == null || seconds <= 0
            ? null
            : price * seconds;

    final variants = media['video_pricing'];
    if (variants is List) {
      double? generic;
      for (final tier in variants.whereType<Map>()) {
        if (tier['unit'] != 'second' || tier['variant'] != null) continue;
        final price = _amount(tier['price']);
        if (price == null) continue;
        if (tier['resolution'] == null) {
          generic = price;
        } else if (tier['resolution'].toString().toLowerCase() == res) {
          return timed(price);
        }
      }
      if (generic != null) return timed(generic);
    }
    final perSecond = _amount(media['rub_per_second']);
    if (perSecond != null) return timed(perSecond);

    for (final block in [
      media['top_provider_pricing_raw'],
      media['model_pricing_raw']
    ]) {
      if (block is! Map) continue;
      final flat = _amount(block['video_per_second']);
      if (flat != null && block['currency'] == 'RUB') return timed(flat);
      final tiers = block['tiers'];
      if (tiers is! List) continue;
      final values = {
        'resolution': res,
        'mode': res,
        'duration': '$seconds',
        'has_video': 'false'
      };
      int score = -1;
      double? best;
      for (final tier in tiers.whereType<Map>()) {
        final price = _amount(tier['cost_rub']);
        final conditions = tier['conditions'] ?? const [];
        if (price == null || conditions is! List || conditions.length <= score)
          continue;
        if (!conditions.every((condition) {
          final pair = condition.toString().toLowerCase().split('=');
          return pair.length == 2 && values[pair.first] == pair.last;
        })) continue;
        score = conditions.length;
        best = price;
      }
      if (best != null)
        return block['unitParam'] == 'duration' ? timed(best) : best;
    }
    return null;
  }
}
