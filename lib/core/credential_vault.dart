import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

abstract interface class VaultBackend {
  Future<String?> read();
  Future<void> write(String value);
}

class PlatformVault implements VaultBackend {
  static const _store = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static const _key = 'gentech.credentials.v1';

  @override
  Future<String?> read() => _store.read(key: _key);

  @override
  Future<void> write(String value) => _store.write(key: _key, value: value);
}

/// Treat the original JSON as opaque: retain unknown fields, IDs and order.
/// Related settings (notably a key and its endpoint) share one encrypted write.
class CredentialVault {
  CredentialVault(this._backend);

  static const fields = {
    'first_success',
    'preview_first_success',
    'baseUrl',
    'apiKey',
    'customSearchApiKey',
    'provider',
    'presets',
    'tools',
    'mcp_servers',
    'active_async_jobs',
    'polza_secure_access_token_v1',
    'polza_account_info_v1',
    'routerai_secure_access_token_v1',
    'routerai_account_info_v1',
  };

  static final obsolete = {
    for (final provider in ['polza', 'routerai'])
      for (final part in ['raw', 'parsed', 'error'])
        '${provider}_oauth_debug_$part',
  };

  final VaultBackend _backend;
  final _values = <String, String>{};
  final unsaved = ValueNotifier(false);
  Future<void> _tail = Future.value();
  bool _ready = false;

  Future<void> _writeVerified(String encoded) async {
    await _backend.write(encoded);
    if (await _backend.read() != encoded) {
      throw StateError('Secure storage verification failed');
    }
  }

  /// Startup only. Until cleanup succeeds no application writes are accepted.
  Future<void> initialize(SharedPreferences prefs) async {
    if (_ready) return;
    // remove() updates the preferences cache even if the native write fails.
    await prefs.reload();
    final encoded = await _backend.read();
    final values = encoded == null
        ? <String, String>{}
        : Map<String, String>.from(jsonDecode(encoded) as Map);
    final legacy = fields.where(prefs.containsKey).toList();
    for (final key in legacy) {
      final original = prefs.getString(key)!;
      if (values.containsKey(key) && values[key] != original) {
        throw StateError('Conflicting credential versions');
      }
      values[key] = original;
    }
    if (legacy.isNotEmpty) {
      final candidate = jsonEncode(values);
      if (candidate != encoded) await _writeVerified(candidate);
    }
    for (final key in [...legacy, ...obsolete.where(prefs.containsKey)]) {
      if (!await prefs.remove(key)) {
        throw StateError('Credential cleanup failed');
      }
    }
    _values.addAll(values);
    _ready = true;
  }

  String? read(String key) => _values[key];

  Future<bool> update(Map<String, String> changes) {
    if (!_ready || !fields.containsAll(changes.keys)) {
      return Future.value(false);
    }
    if (changes.entries.every((e) => _values[e.key] == e.value)) {
      return _tail.then((_) => !unsaved.value);
    }
    _values.addAll(changes);
    return flush();
  }

  /// Serialise writes so a slow earlier save cannot undo logout or key rotation.
  Future<bool> flush() {
    if (!_ready) return Future.value(false);
    final snapshot = jsonEncode(_values);
    final result = _tail.then((_) async {
      try {
        await _writeVerified(snapshot);
        unsaved.value = false;
        return true;
      } catch (_) {
        // Keep the new state in memory for explicit retry. Never log payloads.
        unsaved.value = true;
        return false;
      }
    });
    _tail = result.then<void>((_) {});
    return result;
  }
}
