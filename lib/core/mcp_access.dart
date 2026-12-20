import '../models/mcp_server.dart';
import '../models/tool.dart';

/// Only known public lookup operations can receive a standing grant.
/// A server-provided readOnlyHint alone cannot authorize arbitrary operations.
abstract final class McpAccess {
  static const _lookups = {
    'https://search.parallel.ai/mcp': {
      'web_search',
      'search',
    },
    'https://mcp.deepwiki.com/mcp': {
      'read_wiki_structure',
      'read_wiki_contents',
      'ask_question'
    },
    'https://mcp.firecrawl.dev/mcp': {'firecrawl_search'},
    'https://mcp.exa.ai/mcp': {
      'web_search_exa',
      'web_search',
      'get_code_context_exa',
      'company_research_exa'
    },
    'https://mcp.tavily.com/mcp': {
      'tavily_search',
      'tavily-search',
    },
  };

  static bool canRemember(McpServer server, Tool t) {
    if (!t.callableMcp || t.mcpServerId != server.id || t.mcpUnsafe)
      return false;
    final url = server.url.trim().replaceFirst(RegExp(r'/+$'), '');
    final known = _lookups[url];
    if (known != null) return known.contains(t.mcpRemoteName);
    // Custom servers need an explicit read-only declaration and a lookup name.
    return t.mcpReadOnly &&
        const {
          'web_search',
          'search_web',
          'search_docs',
          'docs.read',
          'search_documentation',
          'read_public_docs'
        }.contains(t.mcpRemoteName);
  }

  static final _private = RegExp(
    r'(?:https?://|@|[\\/]{2}|\b(?:localhost|bearer|password|token|secret|authorization|api[_ -]?key)\b|парол|секрет|токен|паспорт|ключ доступа|\d[ \d()+.-]{7,}\d|[A-Za-z0-9_-]{30,})',
    caseSensitive: false,
  );

  /// Unexpected options (headers, credentials, uploads etc.) need fresh consent.
  static bool ordinaryQuery(Map<String, dynamic> args) {
    const keys = {
      'q',
      'query',
      'question',
      'search_query',
      'repoName',
      'repo_name',
      'numResults',
      'max_results',
      'maxResults',
      'limit',
      'type',
      'topic',
      'search_depth',
      'include_answer',
      'include_raw_content',
      'include_images',
      'livecrawl',
      'tokensNum'
    };
    if (args.isEmpty || !args.keys.every(keys.contains)) return false;
    for (final value in args.values) {
      if (value is bool || value is num) continue;
      if (value is! String ||
          value.length > 512 ||
          _private.hasMatch(value) ||
          value.contains('\n')) return false;
    }
    return true;
  }
}
