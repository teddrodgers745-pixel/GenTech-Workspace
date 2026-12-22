import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/app_state.dart';
import 'package:gentech_workspace/core/auth/polza_auth_service.dart';
import 'package:gentech_workspace/core/catalog/catalog_parsing.dart';
import 'package:gentech_workspace/core/models/message_part.dart';
import 'package:gentech_workspace/core/providers/polza_api.dart';
import 'package:gentech_workspace/core/utils/reasoning_mapper.dart';
import 'package:gentech_workspace/features/chat/widgets/response_summary.dart';
import 'package:gentech_workspace/features/workspace/workspace_links.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/screens/settings_screen.dart';
import 'package:gentech_workspace/services/chat_service.dart';
import 'package:gentech_workspace/widgets/routerai_auth_section.dart';
import 'package:gentech_workspace/widgets/polza_auth_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
      'Polza requests verified provider data without changing third-party URLs',
      () {
    final uri = Uri.parse('https://polza.ai/api/v1/models?type=chat');
    expect(PolzaApi.catalog(uri).queryParameters, {
      'type': 'chat',
      'include_providers': 'true',
      'include_capabilities': 'true'
    });
    final other = Uri.parse('https://polza.ai.example/v1/models');
    expect(PolzaApi.catalog(other), other);
    expect(PolzaApi.balance, 'https://polza.ai/api/v2/balance');
    expect(
        PolzaApi.reasoning('model@provider=name&reasoning_effort=low', 'high'),
        isEmpty);
    expect(
        PolzaApi.reasoning('model@provider=name', 'high'), {'effort': 'high'});
    expect(PolzaApi.key, 'https://polza.ai/api/v1/key');
  });
  test('Wallet, available and key period are independent and zero is known',
      () {
    final account = PolzaAccountInfo.fromApi({
      'amount': '1234.56000000',
      'available': '0.00000000',
      'reservedAmount': '12.50'
    }, {
      'limit': 5000,
      'limit_remaining': 3820.5,
      'limit_reset': 'monthly',
      'usage': 12450.75,
      'usage_monthly': 1179.5,
      'usage_daily': 96.1,
      'usage_weekly': 410.2,
      'label': 'MASK'
    });
    final data = account.toJson();
    expect(data.toString(), isNot(contains('MASK')));
    final loaded = PolzaAccountInfo.fromJson(data);
    expect(loaded.balance, 1234.56);
    expect(loaded.available, 0);
    expect(loaded.remainingLimit, 3820.5);
    expect(loaded.usageDaily, 96.1);
    expect(loaded.usageWeekly, 410.2);
    expect(loaded.limitReset, 'monthly');
    expect(loaded.usedCredits, 12450.75);
    expect(loaded.usageMonthly, 1179.5);
    expect(PolzaAccountInfo.fromApi(null, null).limitKnown, isFalse);
    expect(PolzaAccountInfo.fromApi({'amount': 'NaN'}, null).balance, isNull);
    final partial = PolzaAccountInfo.fromApi(null, {'limit': null, 'usage': 0});
    expect(partial.balance, isNull);
    expect(partial.limitKnown, isTrue);
    expect(partial.creditLimit, isNull);
  });
  test(
      'Polza respects exact verified levels, separate toggle, disabled and Opus adaptive',
      () {
    final entries = parseModelsList({
      'data': [
        for (final id in [
          'openai/gpt-5',
          'anthropic/claude-opus-4.7',
          'test/rejected',
          'test/ignored'
        ])
          {
            'id': id,
            'type': 'chat',
            'top_provider': {
              'supported_parameters': ['reasoning_effort'],
              'capabilities': {
                'reasoning_effort': {
                  'status':
                      id.startsWith('test/') ? id.split('/').last : 'supported',
                  'values': ['minimal', 'low', 'high', 'xhigh', 'max', 'none']
                },
                'reasoning_toggle': {
                  'status': id == 'openai/gpt-5' ? 'ignored' : 'supported'
                }
              }
            },
            'providers': [
              {
                'reasoning': {
                  'supported_efforts': ['medium']
                }
              }
            ]
          },
      ]
    }, PolzaApi.base);
    expect(entries.first.reasoning!.levels,
        ['minimal', 'low', 'high', 'xhigh', 'max']);
    expect(ReasoningMapper.fromId('minimal').name, 'minimal');
    expect(entries[1].reasoning!.levels, ['off', 'low', 'high', 'max']);
    for (final entry in entries.skip(2)) {
      expect(entry.reasoningCapabilityKnown, isFalse);
      expect(entry.reasoning, isNull);
    }
    expect(
        PolzaApi.reasoning('openai/gpt-5', 'minimal'), {'effort': 'minimal'});
    expect(PolzaApi.reasoning('openai/gpt-5', 'off', mandatory: true), isEmpty);
    expect(PolzaApi.reasoning('openai/gpt-5', 'off'), {'effort': 'none'});
    expect(PolzaApi.reasoning('anthropic/claude-opus-4.7', 'max'),
        {'type': 'adaptive', 'effort_level': 'max'});
    expect(PolzaApi.reasoning('claude-opus-4-7', 'off'), {'type': 'disabled'});
    expect(PolzaApi.reasoning('anthropic/claude-opus-5', 'high'),
        {'type': 'adaptive', 'effort_level': 'high'});
    expect(PolzaApi.reasoning('anthropic/claude-opus-4.6', 'high'),
        {'effort': 'high'});
    expect(ChatService.responseTimeout(polza: true, effort: 'max'),
        const Duration(minutes: 10));
  });

  testWidgets('Both OAuth entries appear for new and existing users', (t) async {
    SharedPreferences.setMockInitialValues({});
    await t.pumpWidget(const MaterialApp(
        home: SettingsScreen(initialArea: SettingsArea.connections)));
    await t.pumpAndSettle();
    expect(find.byType(PolzaAuthSection), findsOneWidget);
    expect(find.byType(RouterAiAuthSection), findsOneWidget);
    expect(find.text('Base URL'), findsNothing);
    store.chats.add(Chat(id: 'previous', selectedModel: (
      modelId: 'old',
      connectionId: 'routerai',
      presetId: ''
    )));
    await t.pumpWidget(MaterialApp(
        key: UniqueKey(),
        home: const SettingsScreen(initialArea: SettingsArea.connections)));
    await t.pumpAndSettle();
    expect(find.byType(RouterAiAuthSection), findsOneWidget);
    store.chats.clear();
  });
  testWidgets('Details show provider fields, continuation requires a tap',
      (t) async {
    var taps = 0;
    final m = ChatMessage(
        id: '1',
        role: 'assistant',
        requestedModel: 'asked',
        responseModel: 'returned',
        finishReason: 'length',
        content: 'Часть',
        parts: [
          const TextPart('',
              cost: MessageCost(
                  cost: 0.1234,
                  currency: 'RUB',
                  completionTokens: 20,
                  reasoningTokens: 8))
        ]);
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ResponseSummary(m,
                showCost: true, currency: 'RUB', onContinue: () => taps++))));
    expect(taps, 0);
    await t.tap(find.text('Продолжить ответ'));
    expect(taps, 1);
    await t.tap(find.textContaining('0,1234'));
    await t.pumpAndSettle();
    expect(find.text('returned'), findsOneWidget);
    expect(find.text('asked'), findsOneWidget);
    expect(find.text('8'), findsOneWidget);
  });
}
