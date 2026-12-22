import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/features/workspace/workspace_screen.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/screens/quick_access_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store.chats.clear();
    store.startNew();
    settings.model = 'first-model';
    settings.apiKey = 'fixture-global';
    settings.baseUrl = 'https://example.org/v1';
    await presets.clearActive();
    await presets.upsert(Preset(
      id: 'other',
      name: 'Другой профиль',
      model: 'second-model',
      providerId: 'manual',
      apiKey: 'fixture-other',
      baseUrl: 'https://example.net/v1',
      systemPrompt: 'second prompt',
      enabledToolIds: ['tool'],
    ));
  });

  test(
      'Stored model and connection survive edits, restart and deletion of a profile',
      () async {
    final first = store.createChat();
    await presets.setActive('other');
    await presets.updateStreamFor(store.model, false);
    expect(chatConfig().stream, isFalse);
    expect(effectiveConfig().stream, isTrue);
    expect(presets.active?.id, 'other');
    expect(chatConfig().model, 'first-model');
    expect(chatConfig().apiKey, 'fixture-global');
    expect(hasModelSession(store.model), isFalse);
    store.startNew();
    final second = store.createChat();
    expect(chatConfig().model, 'second-model');
    await presets.updateActivePresetModel('another-model');
    expect(chatConfig().model, 'second-model');
    expect(defaultChatModel.modelId, 'another-model');
    await store.save();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('chats'), isNot(contains('fixture-')));
    expect(prefs.getString('chats'), isNot(contains('second prompt')));
    await store.load();
    expect(store.current?.id, second.id);
    expect(chatConfig().model, 'second-model');
    expect(chatConfig().systemPrompt, 'second prompt');
    expect(chatConfig().apiKey, 'fixture-other');
    expect(presetForModel(store.model)?.enabledToolIds, ['tool']);
    await presets.remove('other');
    expect(chatConfig().apiKey, isEmpty);
    store.open(store.chats.firstWhere((c) => c.id == first.id));
    expect(chatConfig().model, 'first-model');
    expect(chatConfig().apiKey, 'fixture-global');
  });

  test('OAuth presets never fall back to a different provider or stored key',
      () {
    for (final id in ['polza', 'routerai']) {
      final profile = Preset(
          id: 'other',
          name: id,
          providerId: id,
          baseUrl: 'https://example.net',
          apiKey: 'fixture',
          model: 'model');
      final selection = modelForPreset(profile);
      expect(selection.connectionId, id);
      expect(configForModel(selection).apiKey, isEmpty);
      expect(hasModelSession(selection), isFalse);
    }
  });

  test('Legacy chat keeps its last media model or the first available default',
      () async {
    final old = Chat(id: 'legacy', messages: [
      ChatMessage(
          id: 'request',
          role: 'user',
          generationSnapshot: GenerationSnapshot(
              route: 'video',
              modelId: 'veo',
              connectionId: 'preset:other',
              connectionBaseUrl: 'https://example.net/v1',
              prompt: 'test')),
    ]);
    store.open(old);
    expect(chatConfig().model, 'veo');
    expect(chatConfig().apiKey, 'fixture-other');
    final text = Chat(id: 'text');
    store.open(text);
    await presets.setActive('other');
    store.open(text);
    expect(chatConfig().model, 'first-model');
    store.startNew();
    await store.selectModel(modelForPreset(null));
    expect(store.createChat().selectedModel?.modelId, 'first-model');
    store.startNew();
    expect(chatConfig().model, 'second-model');
  });

  testWidgets(
      'Only quick access changes a saved chat, leaving the next chat independent',
      (t) async {
    await t.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final first = store.createChat()..title = 'Первый чат';
    final other = store.createChat()..title = 'Другой чат';
    await t.pumpWidget(const MaterialApp(home: WorkspaceScreen()));
    await t.pumpAndSettle();
    Future<void> tap(Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    Finder option(String id) => find.descendant(
        of: find.byType(QuickAccessSheet), matching: find.text(id));
    await tap(find.text('Модель: first-model'));
    await tap(option('second-model'));
    expect(defaultChatModel.modelId, 'second-model');
    await tap(find.text('История'));
    await tap(find.text(first.title));
    expect(find.text('first-model'), findsOneWidget);
    await tap(find.text('first-model'));
    expect(find.text('Модель только для этого чата'), findsOneWidget);
    await tap(option('second-model'));
    expect(chatConfig().model, 'second-model');
    expect(other.selectedModel?.modelId, 'first-model');
    await tap(find.text('second-model'));
    await tap(option('first-model'));
    expect(chatConfig().model, 'first-model');
    expect(defaultChatModel.modelId, 'second-model');
    final restored = ChatStore();
    await restored.load();
    expect(restored.current?.selectedModel?.modelId, 'first-model');
    await tap(find.byIcon(Icons.menu));
    await tap(find.widgetWithText(ListTile, 'Новый чат'));
    expect(store.current, isNull);
    expect(find.text('second-model'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
