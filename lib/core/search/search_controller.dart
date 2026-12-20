import 'search_strategy.dart';

/// The capsule and the request share the same resolved route.
class SearchPlan {
  final SearchMode mode;
  final bool active;
  final String toolModel;
  final String _host;

  const SearchPlan.off()
      : mode = SearchMode.off,
        active = false,
        toolModel = '',
        _host = '';
  const SearchPlan._(this.mode, this.active, this.toolModel, this._host);
  bool get available => mode != SearchMode.off;

  factory SearchPlan.resolve({
    required String baseUrl,
    required String model,
    required String configured,
    required String toolModel,
    required bool enabled,
    required bool nativeSupported,
  }) {
    final mode = SearchModes.fromId(configured);
    final host = Uri.tryParse(baseUrl)?.host.toLowerCase() ?? '';
    final id = model.trim().toLowerCase();
    final knownFamily = RegExp(
            r'^(openai/|anthropic/|perplexity/|x-ai/|gpt-|claude-|sonar|grok-)')
        .hasMatch(id);
    final native = nativeSupported ||
        (host == 'routerai.ru' && knownFamily) ||
        (host == 'polza.ai' &&
            (knownFamily ||
                id.startsWith('google/') ||
                id.startsWith('gemini-')));
    if (mode == SearchMode.off ||
        mode == SearchMode.customApi ||
        (mode == SearchMode.native && !native) ||
        (mode == SearchMode.modelAsTool && toolModel.trim().isEmpty)) {
      return const SearchPlan.off();
    }
    return SearchPlan._(mode, enabled, toolModel.trim(), host);
  }

  /// RouterAI defaults to native, Polza defaults to its own search.
  /// A plugin is attached once per user turn, never to follow-up tool rounds.
  Map<String, dynamic> get fields {
    if (!active || mode == SearchMode.modelAsTool) return {};
    if (const {'routerai.ru', 'polza.ai', 'openrouter.ai'}.contains(_host)) {
      return {
        'plugins': [
          {
            'id': 'web',
            if (mode == SearchMode.native)
              'engine': 'native'
            else if (_host == 'routerai.ru')
              'engine': 'exa',
          }
        ]
      };
    }
    if (mode == SearchMode.native)
      return {'web_search_options': <String, dynamic>{}};
    return {'web_search': true};
  }
}
