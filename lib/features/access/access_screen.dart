import 'dart:async';
import 'package:flutter/material.dart';
import '../../app_state.dart';
import '../../core/access/billing.dart';
import '../../core/access/workspace_access.dart';
import '../workspace/console_sky.dart';

String _date(DateTime utc) {
  final d = utc.toLocal();
  String pad(int n) => n.toString().padLeft(2, '0');
  return '${pad(d.day)}.${pad(d.month)}.${d.year} в ${pad(d.hour)}:${pad(d.minute)}';
}

String accessSummary(WorkspaceAccess access) => switch (access.stage) {
      AccessStage.ready => '7 дней после первого ответа',
      AccessStage.trial => 'Пробный доступ до ${_date(access.trialEnd!)}',
      AccessStage.expired => 'Пробный период завершён',
      AccessStage.invalid => 'Проверьте дату и время устройства',
      AccessStage.subscribed =>
        'Подписка до ${_date(access.subscription!.until)}',
    };

const providerNotice =
    'Запросы к моделям оплачиваются отдельно с вашего баланса в Polza AI или RouterAI с первого дня.';

class AccessScreen extends StatefulWidget {
  const AccessScreen({super.key, required this.access});
  final WorkspaceAccess access;

  static void open(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
          builder: (_) => AccessScreen(access: workspaceAccess)));

  @override
  State<AccessScreen> createState() => _AccessScreenState();
}

class _AccessScreenState extends State<AccessScreen> {
  late final Timer _ticker;
  @override
  void initState() {
    super.initState();
    unawaited(widget.access.refresh());
    _ticker =
        Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  Future<void> _check([Plan? plan]) async {
    final a = widget.access;
    if (plan == null) {
      await a.refresh();
    } else {
      await a.buy(plan);
    }
    if (!mounted) return;
    final message = a.subscription != null
        ? 'Подписка активна'
        : a.verified
            ? 'Активная подписка не найдена'
            : 'Не удалось проверить подписку';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.access;
    final p = settings.palette;
    return Scaffold(
      appBar: AppBar(title: const Text('Доступ к GenTech')),
      body: SafeArea(
          child: ListenableBuilder(
              listenable: a,
              builder: (context, _) =>
                  ListView(padding: const EdgeInsets.all(20), children: [
                    Icon(Icons.workspace_premium_outlined,
                        size: 48, color: p.accent),
                    const SizedBox(height: 16),
                    Text(accessSummary(a),
                        textAlign: TextAlign.center,
                        style: Theme.of(context)
                            .textTheme
                            .headlineSmall
                            ?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 24),
                    if (a.preview)
                      Card(
                          color: p.userBg,
                          child: const Padding(
                              padding: EdgeInsets.all(16),
                              child: Text(
                                  'Тестовая версия. Покупки отключены. После семи дней доступ останется открытым.'))),
                    if (a.subscription == null) ...[
                      const SizedBox(height: 16),
                      const Text(
                          'Первые 7 дней GenTech бесплатны. Отсчёт начинается с первого успешного ответа, изображения или видео. Карта не нужна, автоматических списаний за пробный период нет.'),
                      const SizedBox(height: 16),
                      const Text(
                          'В версии RuStore после пробного периода для новых запросов потребуется подписка. Чтение и экспорт истории останутся доступными.'),
                    ] else
                      const Text(
                          'Управлять подпиской и автопродлением можно в RuStore.'),
                    const SizedBox(height: 16),
                    const Text(providerNotice),
                    if (!a.preview) ...[
                      const SizedBox(height: 20),
                      if (a.busy) const LinearProgressIndicator(),
                      if (a.unavailable)
                        const Text(
                            'Данные RuStore недоступны. Проверьте подключение и вход в магазин.'),
                      if (a.canBuy) ...[
                        for (final plan in Plan.values)
                          if (a.prices.containsKey(plan))
                            FilledButton(
                                onPressed: () => _check(plan),
                                child: Text(
                                    '${plan == Plan.monthly ? "Месяц" : "Год"} · ${a.prices[plan]}')),
                        const Text(
                            'Подтвердите стоимость и условия продления в RuStore.'),
                      ],
                      TextButton(
                          onPressed: a.busy ? null : () => _check(),
                          child: const Text('Восстановить покупки')),
                    ]
                  ]))),
    );
  }
}

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.onContinue});
  final ValueChanged<bool> onContinue;
  @override
  Widget build(BuildContext context) {
    final p = settings.palette;
    return Scaffold(
        body: SafeArea(
            child: Center(
                child: SingleChildScrollView(
                    child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 480),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              CustomPaint(
                                  painter: const ConsoleSky(),
                                  child: Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                          24, 22, 24, 52),
                                      child: Text('GenTech\nWorkspace',
                                          style: TextStyle(
                                              color: p.text,
                                              fontSize: 29,
                                              height: 1.1,
                                              fontWeight: FontWeight.w700)))),
                              Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 24, vertical: 12),
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text('7 дней бесплатно',
                                            style: TextStyle(
                                                color: p.accent,
                                                fontSize: 27,
                                                fontWeight: FontWeight.w600)),
                                        const SizedBox(height: 10),
                                        const Text(
                                            'Пробный доступ к GenTech начнётся с первого успешного ответа, изображения или видео. Без карты и автосписаний.',
                                            style: TextStyle(
                                                fontSize: 16, height: 1.45)),
                                        const SizedBox(height: 24),
                                        Card(
                                            margin: EdgeInsets.zero,
                                            child: Padding(
                                                padding:
                                                    const EdgeInsets.all(18),
                                                child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Icon(
                                                          Icons
                                                              .account_balance_wallet_outlined,
                                                          color: p.accent),
                                                      const SizedBox(
                                                          height: 12),
                                                      const Text(
                                                          'Ваш аккаунт у провайдера',
                                                          style: TextStyle(
                                                              fontSize: 17,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600)),
                                                      const SizedBox(height: 8),
                                                      const Text(providerNotice,
                                                          style: TextStyle(
                                                              height: 1.4)),
                                                    ]))),
                                        const SizedBox(height: 20),
                                        Text(
                                            workspaceAccess.preview
                                                ? 'Тестовая версия без покупок. Через 7 дней GenTech продолжит работать.'
                                                : 'Через 7 дней для новых запросов потребуется подписка RuStore. История и экспорт останутся доступны.',
                                            style: TextStyle(
                                                color: p.muted, height: 1.4)),
                                        const SizedBox(height: 28),
                                        FilledButton.icon(
                                            onPressed: () => onContinue(true),
                                            icon: const Icon(
                                                Icons.arrow_forward_rounded),
                                            label: const Text(
                                                'Подключить аккаунт')),
                                        TextButton(
                                            onPressed: () => onContinue(false),
                                            child: const Text('На главную')),
                                      ])),
                            ]))))));
  }
}
