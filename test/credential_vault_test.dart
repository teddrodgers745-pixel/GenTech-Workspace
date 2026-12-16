import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/core/auth/polza_auth_service.dart';
import 'package:gentech_workspace/core/auth/routerai_auth_service.dart';
import 'package:gentech_workspace/core/credential_vault.dart';
import 'package:gentech_workspace/core/generation/active_jobs_store.dart';
import 'package:gentech_workspace/core/storage.dart';
import 'package:gentech_workspace/models/mcp_server.dart';
import 'package:gentech_workspace/models/preset.dart';
import 'package:gentech_workspace/models/provider.dart';
import 'package:gentech_workspace/models/tool.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MemoryBackend implements VaultBackend {
  String? value;
  bool locked = false;
  bool mismatch = false;
  int writes = 0;
  bool writing = false;

  @override
  Future<String?> read() async {
    if (locked) throw StateError('unavailable');
    if (mismatch && writes > 0) return null;
    return value;
  }

  @override
  Future<void> write(String data) async {
    if (locked || writing) throw StateError('unavailable');
    writing = true;
    await Future<void>.delayed(Duration.zero);
    writes++;
    value = data;
    writing = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MemoryBackend backend;
  late SharedPreferences prefs;
  setUp(() async {
    backend = MemoryBackend();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('Migration preserves opaque records and non-secret settings on restart',
      () async {
    final original = {
      for (final key in CredentialVault.fields) key: 'fixture-$key'
    };
    original['presets'] = '[{"id":"one","apiKey":"fixture","future":42}]';
    for (final entry in original.entries) {
      await prefs.setString(entry.key, entry.value);
    }
    for (final key in CredentialVault.obsolete) {
      await prefs.setString(key, 'obsolete');
    }
    await prefs.setString('chats', '[]');
    await prefs.setString('activePresetId', 'one');
    await prefs.setString('paletteId', 'sepia');
    for (var pass = 0; pass < 2; pass++) {
      final local = Storage(backend: backend);
      await local.init();
      for (final e in original.entries) {
        expect(await local.getString(e.key), e.value);
      }
      expect((await local.getActivePreset())!.id, 'one');
      expect(
          await local.setString('polza_oauth_debug_raw', 'obsolete'), isFalse);
      await prefs.reload();
      expect(prefs.getKeys(), {'chats', 'activePresetId', 'paletteId'});
      expect(backend.value, isNot(contains('obsolete')));
    }
    expect(backend.writes, 1);
  });

  test(
      'Failed read-back keeps original until retry, even after partial cleanup',
      () async {
    await prefs.setString('apiKey', 'fixture');
    await prefs.setString('tools', '[]');
    backend.mismatch = true;
    final local = Storage(backend: backend);
    await expectLater(local.init(), throwsStateError);
    expect(prefs.getString('apiKey'), 'fixture');
    expect(prefs.getString('tools'), '[]');
    expect(await local.setString('apiKey', 'replacement'), isFalse);
    backend.mismatch = false;
    await prefs.remove('tools'); // interruption after the first deletion
    await local.init();
    expect(prefs.getKeys(), isEmpty);
    expect(await local.getString('tools'), '[]');
    expect(await local.getString('apiKey'), 'fixture');
  });

  test('Locked storage and conflicting records do not overwrite either source',
      () async {
    await prefs.setString('apiKey', 'old');
    backend.locked = true;
    final local = Storage(backend: backend);
    await expectLater(local.init(), throwsStateError);
    backend.locked = false;
    backend.value = jsonEncode({'apiKey': 'new'});
    await expectLater(local.init(), throwsStateError);
    expect(prefs.getString('apiKey'), 'old');
    expect(backend.writes, 0);
  });

  test(
      'Writes are ordered and failure can be retried without plaintext fallback',
      () async {
    final local = Storage(backend: backend);
    await local.init();
    final pending = [
      local.setString('apiKey', 'first'),
      local.setString('customSearchApiKey', 'search'),
      local.setString('apiKey', 'last'),
    ];
    expect(await Future.wait(pending), everyElement(isTrue));
    backend.locked = true;
    expect(await local.setString('apiKey', ''), isFalse);
    expect(local.vault.unsaved.value, isTrue);
    expect(prefs.getKeys(), isEmpty);
    backend.locked = false;
    expect(await local.vault.flush(), isTrue);
    expect(local.vault.unsaved.value, isFalse);
    final restored = Storage(backend: backend);
    await restored.init();
    expect(await restored.getString('apiKey'), '');
    expect(await restored.getString('customSearchApiKey'), 'search');
  });

  test(
      'Provider, preset, MCP and HTTP headers survive restart in the vault only',
      () async {
    final local = Storage(backend: backend);
    await local.init();
    await local.setProvider(const Provider(
        id: 'p', name: 'P', baseUrl: 'https://example.com', apiKey: 'fixture'));
    await local.setPresets([
      Preset(id: 'p', name: 'P', apiKey: 'fixture', enabledToolIds: ['t'])
    ]);
    await local.setTools([
      Tool(
          id: 't',
          name: 'T',
          apiKey: 'fixture',
          headers: {'Authorization': 'fixture'})
    ]);
    await local
        .setMcpServers([McpServer(id: 'm', name: 'M', token: 'fixture')]);
    final restored = Storage(backend: backend);
    await restored.init();
    expect((await restored.getProvider())!.apiKey, 'fixture');
    expect((await restored.getPresets()).single.enabledToolIds, ['t']);
    expect(
        (await restored.getTools()).single.headers['Authorization'], 'fixture');
    expect((await restored.getMcpServers()).single.token, 'fixture');
    expect(prefs.getKeys(), isEmpty);
  });

  test(
      'Production adapters protect global settings, OAuth, presets and pending video jobs',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    await prefs.setString('apiKey', 'global');
    await storage.init();
    await settings.load();
    expect(settings.apiKey, 'global');
    settings.setCustomSearchApiKey('search');
    await settings.saveNow();
    final polza = SecureTokenStore();
    final router = RouterAiTokenStore();
    await polza.saveTokens(accessToken: 'pza_fixture');
    await router.saveTokens(accessToken: 'sk-fixture');
    expect(await polza.readAccessToken(), 'pza_fixture');
    expect(await router.readAccessToken(), 'sk-fixture');
    await presets.upsert(Preset(id: '1', name: 'One', apiKey: 'pza_fixture'));
    await presets.upsert(Preset(id: '2', name: 'Two', apiKey: 'other'));
    await presets.clearCredential('pza_fixture');
    await polza.clear();
    await router.clear();
    expect(await polza.readAccessToken(), isNull);
    expect(await router.readAccessToken(), isNull);
    final jobs = ActiveJobsStore.instance;
    await jobs.save(AsyncJobRecord(
        jobId: 'job',
        baseUrl: 'https://example.com',
        apiKey: 'video',
        model: 'test',
        prompt: 'sample'));
    await jobs.updateProgress('job', 25);
    expect((await jobs.loadAll()).single.progress, 25);
    final restored = Storage();
    await restored.init();
    expect(await restored.getString('customSearchApiKey'), 'search');
    expect((await restored.getPresets()).map((p) => p.apiKey), ['', 'other']);
    expect(await restored.getString('active_async_jobs'), contains('video'));
    await Future.wait([
      for (final id in ['two', 'three'])
        jobs.save(AsyncJobRecord(
            jobId: id,
            baseUrl: 'https://example.com',
            apiKey: 'fixture',
            model: 'test',
            prompt: 'example')),
    ]);
    expect((await jobs.loadAll()).map((e) => e.jobId), ['job', 'two', 'three']);
    await Future.wait(['job', 'two', 'three'].map(jobs.remove));
    expect(await jobs.loadAll(), isEmpty);
    await prefs.reload();
    expect(prefs.getKeys().intersection(CredentialVault.fields), isEmpty);
  });
}
