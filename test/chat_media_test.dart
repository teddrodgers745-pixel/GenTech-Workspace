import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/core/auth/routerai_usage.dart';
import 'package:gentech_workspace/core/catalog/catalog_parsing.dart';
import 'package:gentech_workspace/core/generation/chat_media_jobs.dart';
import 'package:gentech_workspace/core/generation/generation_event.dart';
import 'package:gentech_workspace/core/generation/generation_executor.dart';
import 'package:gentech_workspace/core/generation/generation_request.dart';
import 'package:gentech_workspace/core/models/active_model_capabilities.dart';
import 'package:gentech_workspace/core/models/message_part.dart';
import 'package:gentech_workspace/core/models/param_spec.dart';
import 'package:gentech_workspace/core/models/media_pricing.dart';
import 'package:gentech_workspace/core/utils/currency_format.dart';
import 'package:gentech_workspace/features/composer/adaptive_chat_input_bar.dart';
import 'package:gentech_workspace/features/composer/widgets/parameter_toggle.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/models/model_config.dart';
import 'package:gentech_workspace/screens/history_drawer.dart';
import 'package:gentech_workspace/screens/chat_screen.dart';
import 'package:gentech_workspace/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Executor extends GenerationExecutor {
  final events = StreamController<GenerationEvent>();
  bool cancelled = false;
  @override
  Stream<GenerationEvent> run(GenerationRequest request) => events.stream;
  @override
  void cancel() => cancelled = true;
}

const _request =
    GenerationRequest(baseUrl: '', apiKey: '', model: 'video', messages: []);
const _prices = {
  'top_provider_pricing_raw': {
    'unitParam': 'duration',
    'tiers': [
      {'conditions': [], 'cost_rub': '3.0375'},
      {
        'conditions': ['resolution=480p'],
        'cost_rub': '1.62'
      },
      {
        'conditions': ['resolution=720p'],
        'cost_rub': '3.0375'
      },
    ],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('RouterAI credit and key responses can fail independently', () {
    final usage = RouterAiUsage.fromResponses({
      'data': {'credits': '123.4567'}
    }, null);
    expect(usage.credits, 123.4567);
    expect(usage.limit, isNull);
    final key = RouterAiUsage.fromResponses(null, {
      'data': {
        'limit': 0,
        'usage_monthly': '0.0025',
        'usage': 11,
        'disabled': true,
      }
    });
    expect(key.limit, 0);
    expect(key.monthly, .0025);
    expect(key.total, 11);
    expect(key.disabled, isTrue);
    expect(key.credits, isNull);
  });

  test(
      'RouterAI flags do not describe effort levels, speech voices preserve case',
      () {
    final entries = parseModelsList({
      'data': [
        {
          'id': 'test-chat',
          'supported_parameters': ['reasoning', 'reasoning_effort']
        },
        {
          'id': 'test-tts',
          'architecture': {
            'output_modalities': ['speech']
          },
          'supported_tts_voices': ['Zephyr', 'Kore']
        },
        {
          'id': 'test-video',
          'architecture': {
            'output_modalities': ['video']
          },
          'supported_durations': [4, 6, 8],
          'pricing': {'seconds': 1.5},
          'video_pricing': [
            {'unit': 'second', 'price': 3.25, 'resolution': '720p'}
          ]
        },
      ]
    }, 'https://routerai.ru/api/v1');
    expect(entries.first.reasoning, isNull);
    expect(entries.first.reasoningCapabilityKnown, isTrue);
    expect(entries.first.reasoningUnknown, isTrue);
    expect(entries[1].type, 'tts');
    expect(entries[1].mediaParams['supported_tts_voices'], ['Zephyr', 'Kore']);
    expect(entries.last.type, 'video');
    expect(entries.last.durations, [4, 6, 8]);
    expect(MediaPricing.estimateVideoRub(entries.last.mediaParams, 6, '720p'),
        19.5);
    expect(
        MediaPricing.estimateVideoRub(entries.last.mediaParams, 6, '480p'), 9);
  });

  test('Polza conditional tiers, unknown prices and precise usage', () {
    expect(MediaPricing.estimateVideoRub(_prices, 8, '480p'),
        closeTo(12.96, .00001));
    expect(MediaPricing.estimateVideoRub(_prices, 8, '720p'),
        closeTo(24.30, .00001));
    expect(MediaPricing.estimateVideoRub(_prices, null, '720p'), isNull);
    expect(MediaPricing.estimateVideoRub({}, 4, '720p'), isNull);
    expect(
        MediaPricing.reportedRub({
          'data': {
            'usage': {'cost_rub': '0.02345'}
          }
        }, ''),
        .02345);
    expect(CurrencyFormat.format(.123456, 'RUB'), '0,1235 ₽');
    expect(CurrencyFormat.format(1.50, 'RUB'), '1,50 ₽');
  });

  test('Concurrent jobs keep their owner and stop targets only one chat',
      () async {
    final chats = ChatStore();
    final jobs = ChatMediaJobs(chats);
    final a = chats.createChat();
    final video = _Executor();
    final image = _Executor();
    final first = jobs.start(a, video, _request, video: true);
    chats.startNew();
    final b = chats.createChat();
    final second = jobs.start(b, image, _request, video: false);
    expect(jobs.busy(a), isTrue);
    expect(jobs.busy(b), isTrue);
    jobs.cancel(b);
    expect(image.cancelled, isTrue);
    expect(video.cancelled, isFalse);
    video.events.add(const GenProgress(jobId: 'v', percent: 5));
    video.events.add(const GenCompleted(
        jobId: 'v', localPath: 'movie.mp4', costRub: 4.1234));
    await video.events.close();
    await first;
    expect(chats.current, same(b));
    expect(jobs.busy(b), isTrue);
    expect(a.totalCost, 4.1234);
    expect(a.messageCount, 1);
    expect(b.totalCost, 0);
    await chats.delete(b);
    image.events.add(const GenerationDelta(content: 'image'));
    await image.events.close();
    await second;
    expect(chats.chats, [a]);
    final saved = ChatStore();
    await saved.load();
    expect(saved.chats.single.messages.single.parts.first, isA<VideoPart>());
    expect(saved.chats.single.totalCost, 4.1234);
  });

  testWidgets('History counts each chat independently and omits the time',
      (t) async {
    final a = Chat(
        id: 'a',
        title: 'Один',
        updatedAt: DateTime(2026, 12, 17, 22, 16),
        messages: [
          ChatMessage(id: 'u', role: 'user', content: 'тест'),
          ChatMessage(id: 'tool', role: 'tool_call'),
          ChatMessage(
              id: 'pending',
              role: 'assistant',
              parts: [const PendingPart(name: 'Видео')]),
        ]);
    final b = Chat(id: 'b', title: 'Два', totalCost: .1234, messages: [
      ChatMessage(id: 'u', role: 'user', content: 'тест'),
      ChatMessage(id: 'a', role: 'assistant', content: 'да', parts: [
        TextPart('',
            cost: MessageCost.fromUsage(
                {'total_tokens': 320, 'cost_rub': .1234})),
      ]),
    ]);
    store.chats.addAll([a, b]);
    addTearDown(store.chats.clear);
    await t.pumpWidget(
        MaterialApp(home: Scaffold(body: ChatHistoryList(onOpen: (_) {}))));
    expect(find.textContaining('17.12 · — · 1 сообщ.'), findsOneWidget);
    expect(
        find.textContaining('0,1234 ₽ · 2 сообщ. · 320 ток.'), findsOneWidget);
    expect(find.textContaining('22:16'), findsNothing);
  });

  testWidgets(
      'Range default, time chips and price survive collapsing and expanding',
      (t) async {
    await t.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    int? duration;
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(settings.palette),
        home: Scaffold(
          body: Align(
              alignment: Alignment.bottomCenter,
              child: AdaptiveChatInputBar(
                config: const TextModelConfig(),
                modelType: 'video',
                onDurationChanged: (v) => duration = v,
                capabilities: ActiveModelCapabilities(
                    modelId: 'video',
                    normalizedId: 'video',
                    kind: ActiveModelKind.video,
                    mediaParams: _prices,
                    params: ModelParameters(
                      aspectRatios: ['1:1', '16:9'],
                      resolutions: ['480p', '720p'],
                      durations:
                          DurationRange(min: 1, max: 15, defaultValue: 8),
                    )),
              )),
        )));
    expect(duration, 8);
    expect(find.text('≈ 12,96 ₽'), findsOneWidget);
    expect(find.text('4 с'), findsNothing);
    await t.tap(find.byType(ParameterToggle));
    await t.pumpAndSettle();
    expect(find.text('15 с'), findsOneWidget);
    await t.tap(find.text('4 с'));
    await t.pumpAndSettle();
    await t.tap(find.byType(ParameterToggle));
    await t.pumpAndSettle();
    expect(duration, 4);
    expect(find.text('4 с'), findsNothing);
    expect(find.text('Видео · 1:1 · 4 с · 480p'), findsOneWidget);
    expect(find.text('≈ 6,48 ₽'), findsOneWidget);
  });

  testWidgets(
      'Media survives switching conversations and disposing chat screen',
      (t) async {
    final key = GlobalKey<ChatScreenState>();
    final chat = store.createChat();
    final video = _Executor();
    addTearDown(() {
      store.chats.clear();
      store.current = null;
    });
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(settings.palette), home: ChatScreen(key: key)));
    await t.pumpAndSettle();
    final pending = mediaJobs.start(chat, video, _request, video: true);
    await t.pump();
    expect(key.currentState!.workspaceBusy, isFalse);
    expect(key.currentState!.openFromWorkspace(null, 'Новый запрос'), isTrue);
    await t.pump();
    expect(store.current, isNull);
    expect(find.text('Новый запрос'), findsOneWidget);
    expect(key.currentState!.openFromWorkspace(chat, ''), isTrue);
    await t.pump();
    expect(find.byTooltip('Остановить'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
    expect(video.cancelled, isFalse);
    video.events.add(
        const GenCompleted(jobId: 'v', localPath: '/video.mp4', costRub: 4.12));
    await video.events.close();
    await pending;
    await t.pump();
    expect(chat.totalCost, 4.12);
    expect(mediaJobs.busy(chat), isFalse);
  });

  testWidgets(
      'Text stays visible, image controls collapse without losing a draft',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => t.binding.setSurfaceSize(null));
    for (final image in [false, true]) {
      final draft = TextEditingController(text: 'Черновик');
      addTearDown(draft.dispose);
      await t.pumpWidget(MaterialApp(
          theme: buildTheme(settings.palette),
          home: Scaffold(
            body: AdaptiveChatInputBar(
              key: ValueKey(image),
              controller: draft,
              config: const TextModelConfig(),
              capabilities: ActiveModelCapabilities(
                modelId: 'test',
                normalizedId: 'test',
                kind: image ? ActiveModelKind.image : ActiveModelKind.text,
                reasoning: true,
                suggestedEfforts: true,
                reasoningLevels: const ['off', 'low'],
                params: ModelParameters(aspectRatios: ['16:9', '1:1']),
              ),
            ),
          )));
      final chip = find.text(image ? '16:9' : 'Авто');
      expect(find.text('Параметры'), findsNothing);
      expect(find.byTooltip('Задать параметры вручную'), findsNothing);
      if (!image) {
        expect(chip, findsOneWidget);
        expect(find.text('Поиск'), findsOneWidget);
        expect(find.byType(ParameterToggle), findsNothing);
        expect(draft.text, 'Черновик');
        continue;
      }
      expect(chip, findsNothing);
      await t.tap(find.byType(ParameterToggle));
      await t.pumpAndSettle();
      expect(chip, findsOneWidget);
      await t.tap(find.byTooltip('Задать параметры вручную'));
      await t.pumpAndSettle();
      expect(find.text('Сохранить'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byType(ParameterToggle));
      await t.pumpAndSettle();
      expect(chip, findsNothing);
      expect(draft.text, 'Черновик');
    }
  });
  testWidgets('Search reflects the chat switch and attachments open directly',
      (t) async {
    SharedPreferences.setMockInitialValues({});
    final oldMode = settings.searchMode;
    addTearDown(() {
      settings.searchMode = oldMode;
    });
    settings.searchMode = 'provider';
    store.startNew();
    var attached = false;
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(settings.palette),
        home: Scaffold(
            body: AdaptiveChatInputBar(
          config: const TextModelConfig(),
          onAttach: () => attached = true,
          capabilities: const ActiveModelCapabilities(
              modelId: 'test',
              normalizedId: 'test',
              kind: ActiveModelKind.text),
        ))));
    await t.pumpAndSettle();
    expect(find.byIcon(Icons.mic), findsNothing);
    expect(find.byIcon(Icons.add_rounded), findsNothing);
    await t.tap(find.byTooltip('Прикрепить файл'));
    expect(attached, isTrue);
    final chip = find.byKey(const Key('chat-search'));
    Color? fill() => (t
            .widget<AnimatedContainer>(find.descendant(
                of: chip, matching: find.byType(AnimatedContainer)))
            .decoration as BoxDecoration)
        .color;
    expect(fill(), Colors.transparent);
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(store.searchEnabled, isTrue);
    expect(fill()!.b, greaterThan(fill()!.r));
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(fill(), Colors.transparent);
    expect(settings.searchMode, 'provider');
  });
}
