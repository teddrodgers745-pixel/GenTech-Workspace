// Copyright (c) 2026 Minkail. All rights reserved.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'credential_vault.dart';
import 'chat_history.dart';
import '../models/chat.dart';
import '../models/mcp_server.dart';
import '../models/preset.dart';
import '../models/provider.dart';
import '../models/tool.dart';

class Storage {
  Storage({VaultBackend? backend})
      : vault = CredentialVault(backend ?? PlatformVault());

  final CredentialVault vault;
  SharedPreferences? _prefs;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    await vault.initialize(prefs);
    _prefs = prefs;
  }

  Future<String?> getString(String key) async {
    if (CredentialVault.fields.contains(key)) return vault.read(key);
    if (CredentialVault.obsolete.contains(key)) return null;
    try {
      return _prefs?.getString(key);
    } catch (_) {
      return null;
    }
  }

  Future<bool> setString(String key, String value) async {
    if (CredentialVault.fields.contains(key)) return vault.update({key: value});
    if (CredentialVault.obsolete.contains(key)) return false;
    try {
      return await _prefs?.setString(key, value) ?? false;
    } catch (_) {
      return false;
    }
  }

  // Provider methods
  Future<Provider?> getProvider() async {
    try {
      final s = await getString('provider');
      if (s == null) return null;
      final map = jsonDecode(s) as Map<String, dynamic>;
      return Provider.fromJson(map);
    } catch (_) {
      return null;
    }
  }

  Future<bool> setProvider(Provider provider) =>
      setString('provider', jsonEncode(provider.toJson()));

  // Preset methods
  Future<List<Preset>> getPresets() async {
    try {
      final s = await getString('presets');
      if (s == null) return [];
      final list = jsonDecode(s) as List;
      return list
          .map((e) => Preset.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<bool> setPresets(List<Preset> presets) =>
      setString('presets', jsonEncode(presets.map((p) => p.toJson()).toList()));

  Future<String?> getActivePresetId() async {
    try {
      return _prefs?.getString('activePresetId');
    } catch (_) {
      return null;
    }
  }

  Future<bool> setActivePresetId(String? id) async {
    try {
      return await _prefs?.setString('activePresetId', id ?? '') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<Preset?> getActivePreset() async {
    final id = await getActivePresetId();
    if (id == null || id.isEmpty) return null;
    final all = await getPresets();
    for (final p in all) {
      if (p.id == id) return p;
    }
    return null;
  }

  // Tool methods
  Future<List<Tool>> getTools({bool strict = false}) async {
    try {
      final s = await getString('tools');
      if (s == null) return [];
      final list = jsonDecode(s) as List;
      return list
          .map((e) => Tool.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      if (strict) rethrow;
      return [];
    }
  }

  Future<bool> setTools(List<Tool> tools) =>
      setString('tools', jsonEncode(tools.map((t) => t.toJson()).toList()));

  // Chat list methods
  Future<List<Chat>> getChats() async {
    try {
      final prefs = _prefs;
      return prefs == null ? [] : ChatHistory.read(prefs).chats;
    } catch (_) {
      return [];
    }
  }

  Future<bool> setChats(List<Chat> chats) async {
    try {
      final prefs = _prefs;
      return prefs != null &&
          await ChatHistory.read(prefs).history.write(prefs, chats);
    } catch (_) {
      return false;
    }
  }

  // Current chat ID methods
  Future<String?> getCurrentChatId() async {
    try {
      return _prefs?.getString('currentChat');
    } catch (_) {
      return null;
    }
  }

  Future<bool> setCurrentChatId(String? id) async {
    try {
      return await _prefs?.setString('currentChat', id ?? '') ?? false;
    } catch (_) {
      return false;
    }
  }

  // MCP server methods
  Future<List<McpServer>> getMcpServers({bool strict = false}) async {
    try {
      final s = await getString('mcp_servers');
      if (s == null) return [];
      final list = jsonDecode(s) as List;
      return list
          .map((e) => McpServer.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      if (strict) rethrow;
      return [];
    }
  }

  /// Keep discovered tools and their server in the same encrypted write.
  Future<bool> saveMcpData(List<McpServer> servers, List<Tool> tools) =>
      vault.update({
        'mcp_servers': jsonEncode(servers.map((s) => s.toJson()).toList()),
        'tools': jsonEncode(tools.map((t) => t.toJson()).toList()),
      });

  Future<bool> setMcpServers(List<McpServer> servers) => setString(
      'mcp_servers', jsonEncode(servers.map((m) => m.toJson()).toList()));
}

final storage = Storage();
