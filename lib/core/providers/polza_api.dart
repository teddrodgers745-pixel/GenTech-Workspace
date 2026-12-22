/// Contract specific to Polza. Never add Polza flags to an arbitrary proxy.
abstract final class PolzaApi {
  static const base = 'https://polza.ai/api/v1';
  static const balance = 'https://polza.ai/api/v2/balance';
  static const key = '$base/key';

  static bool matches(String url) {
    final host = Uri.tryParse(url.trim())?.host.toLowerCase();
    return host == 'polza.ai' || host == 'api.polza.ai';
  }

  static Uri catalog(Uri uri) => matches(uri.toString())
      ? uri.replace(queryParameters: {
          ...uri.queryParameters,
          'include_providers': 'true',
          'include_capabilities': 'true'
        })
      : uri;

  // The alias already sets the effort. Repeating it in the body is a 400.
  static bool hasEffortAlias(String model) {
    final marker = model.indexOf('@');
    return marker >= 0 &&
        model
            .substring(marker + 1)
            .split('&')
            .any((part) => part.startsWith('reasoning_effort='));
  }

  static bool adaptive(String model) {
    final match =
        RegExp(r'^(?:anthropic/)?claude-opus-(\d+)(?:[.-](\d+))?(?:$|[-:@])')
            .firstMatch(model.trim().toLowerCase());
    if (match == null) return false;
    final major = int.tryParse(match[1]!) ?? 0;
    final minor = int.tryParse(match[2] ?? '') ?? 0;
    return major > 4 || (major == 4 && minor >= 7);
  }

  static const adaptiveLevels = {'low', 'medium', 'high', 'max'};
  static Map<String, dynamic> reasoning(String model, String? selected,
      {bool mandatory = false}) {
    final effort = selected?.toLowerCase().trim() ?? '';
    if (hasEffortAlias(model) || effort.isEmpty || effort == 'auto') return {};
    final off = effort == 'off' || effort == 'none';
    if (off && mandatory) return {};
    if (adaptive(model)) {
      if (off) return {'type': 'disabled'};
      if (!adaptiveLevels.contains(effort))
        throw ArgumentError('Недоступный уровень адаптивного мышления');
      return {'type': 'adaptive', 'effort_level': effort};
    }
    return {'effort': off ? 'none' : effort};
  }
}
