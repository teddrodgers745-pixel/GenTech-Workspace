import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/core/access/billing.dart';
import 'package:gentech_workspace/core/access/workspace_access.dart';
import 'package:gentech_workspace/core/auth/oauth_callback.dart';
import 'package:gentech_workspace/core/credential_vault.dart';
import 'package:gentech_workspace/core/storage.dart';
import 'package:gentech_workspace/core/chat_export.dart';
import 'package:gentech_workspace/features/access/access_screen.dart';
import 'package:gentech_workspace/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Memory implements VaultBackend {
  String? value;
  @override
  Future<String?> read() async => value;
  @override
  Future<void> write(String value) async => this.value = value;
}

class StoreStub implements Billing {
  Entitlement? active;
  bool offline = false;
  int orders = 0;
  @override
  Future<Map<Plan, String>> prices() async => {Plan.monthly: 'Цена магазина'};
  @override
  Future<Entitlement?> current() async {
    if (offline) throw StateError('offline');
    return active;
  }

  @override
  Future<void> checkout(Plan plan) async {
    orders++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Storage disk;
  late StoreStub shop;
  late DateTime now;
  late WorkspaceAccess access;
  WorkspaceAccess session({bool preview = false}) =>
      WorkspaceAccess(disk, billing: preview ? null : shop, clock: () => now);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    disk = Storage(backend: Memory());
    await disk.init();
    shop = StoreStub();
    now = DateTime.utc(2026, 1, 1);
    access = session();
    await access.initialize();
    await Future<void>.delayed(Duration.zero);
  });
  test('Trial survives restarts, overlapping successes, ends at exactly 168h',
      () async {
    now = now.add(const Duration(days: 45));
    expect(access.stage, AccessStage.ready);
    final first = access.noteSuccess();
    now = now.add(const Duration(hours: 2));
    await access.noteSuccess();
    await first;
    access = session();
    await access.initialize();
    now = now.add(const Duration(hours: 165, minutes: 59));
    expect(access.stage, AccessStage.trial);
    expect(access.canGenerate, isTrue);
    now = now.add(const Duration(minutes: 1));
    expect(access.canGenerate, isFalse);
    expect(shop.orders, 0);
  });
  test('Preview stays usable, cannot charge or consume store trial', () async {
    final preview = session(preview: true);
    await preview.initialize();
    await preview.noteSuccess();
    now = now.add(const Duration(days: 8));
    expect(preview.stage, AccessStage.expired);
    expect(preview.canGenerate, isTrue);
    await preview.buy(Plan.monthly);
    expect(shop.orders, 0);
    access = session();
    await access.initialize();
    expect(access.stage, AccessStage.ready);
  });
  test(
      'Checkout result alone grants nothing, restoration expires and honors clock',
      () async {
    await access.noteSuccess();
    await access.buy(Plan.monthly);
    expect(shop.orders, 0);
    now = now.add(const Duration(days: 9));
    await access.buy(Plan.yearly);
    expect(shop.orders, 0);
    await access.buy(Plan.monthly);
    expect(shop.orders, 1);
    expect(access.canGenerate, isFalse);
    shop.active = (plan: Plan.yearly, until: now.add(const Duration(days: 10)));
    await access.refresh();
    expect(access.stage, AccessStage.subscribed);
    now = shop.active!.until;
    expect(access.canGenerate, isFalse);
    shop.offline = true;
    await access.refresh();
    expect(access.canBuy, isFalse);
    expect(access.canGenerate, isFalse);
  });
  test('Damaged timestamp or clock rollback never starts a fresh store trial',
      () async {
    for (final value in ['broken', DateTime.utc(2030).toIso8601String()]) {
      await disk.setString('first_success', value);
      access = session();
      await access.initialize();
      await access.noteSuccess();
      expect(access.stage, AccessStage.invalid);
      expect(access.canGenerate, isFalse);
    }
  });
  test('Only a matching PKCE response for the expected path is accepted', () {
    const target = 'http://127.0.0.1:8123/auth/polza/callback';
    bool valid(String suffix) =>
        validCallback(Uri.parse(target + suffix), target, 'session');
    expect(valid('?code=ok&state=session'), isTrue);
    expect(valid('?error=denied&state=session'), isTrue);
    for (final s in [
      '?code=ok',
      '?code=x&state=y',
      '?state=session&key=x',
      '?code=x&code=y&state=session',
      '?code=x&error=y&state=session',
      '?code=x&api_key=y&state=session',
      '/wrong?code=x&state=session'
    ]) {
      expect(valid(s), isFalse);
    }
  });
  test('Text export excludes tool internals, error details and media URLs', () {
    final c = Chat(id: 'id', title: 'Title');
    c.messages.addAll([
      ChatMessage(id: 'a', role: 'user', content: 'visible'),
      ChatMessage(
          id: 'b',
          role: 'assistant',
          content: '![изображение](secret)',
          reasoning: 'secret',
          errorText: 'secret'),
      ChatMessage(id: 'c', role: 'tool_call', content: 'secret')
    ]);
    expect(exportChatText(c), contains('visible'));
    expect(exportChatText(c), isNot(contains('secret')));
  });
  testWidgets('Narrow Android welcome and preview show costs and no pay action',
      (t) async {
    await t.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => t.binding.setSurfaceSize(null));
    bool? next;
    await t.pumpWidget(
        MaterialApp(home: WelcomeScreen(onContinue: (value) => next = value)));
    expect(find.text(providerNotice), findsOneWidget);
    final connect = find.text('Подключить аккаунт');
    await t.ensureVisible(connect);
    await t.tap(connect);
    expect(next, true);
    await t.pumpWidget(
        MaterialApp(home: AccessScreen(access: session(preview: true))));
    await t.pumpAndSettle();
    expect(find.textContaining('Покупки отключены'), findsOneWidget);
    expect(find.text('Восстановить покупки'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
