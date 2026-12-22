// Copyright (c) 2026 Minkail. All rights reserved.

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../core/auth/polza_auth_service.dart';
import '../theme.dart';
import 'connection_models_panel.dart';
import 'account_metric.dart';
import '../core/utils/currency_format.dart';

/// Карточка аккаунта Polza AI (OAuth 2.0 PKCE) — первая секция настроек.
///
/// До входа: кнопка «Войти через Polza» (системный браузер + локальный
/// loopback-перехват редиректа), состояние ожидания и ручной ввод
/// кода/ключа. После входа видны статус, email,
/// баланс с обновлением, лимиты с прогресс-баром, «Пополнить» и «Выйти».
///
/// Панель «Загрузить модели» рендерится снаружи, сразу под карточкой.
class PolzaAuthSection extends StatefulWidget {
  const PolzaAuthSection({super.key});

  @override
  State<PolzaAuthSection> createState() => _PolzaAuthSectionState();

}

class _PolzaAuthSectionState extends State<PolzaAuthSection> {
  Future<void> _manualCodeDialog(BuildContext context) async {
    final controller = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Завершение входа Polza AI'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Если браузер не вернул вас автоматически, вставьте код '
              'авторизации либо API-ключ Polza AI:',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Код авторизации или ключ',
                hintText: 'sk-...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Подключить'),
          ),
        ],
      ),
    );
    if (submitted != null && submitted.isNotEmpty) {
      await polzaAuth.completeWithCodeOrKey(submitted);
    }
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из Polza AI?'),
        content: const Text(
          'Токен доступа будет удалён с устройства. Войти снова можно '
          'в любой момент одной кнопкой.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Выйти'),
          ),
        ],
      ),
    );
    if (ok == true) await polzaAuth.logout();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[polzaAuth, settings]),
        builder: (context, _) {
          final p = settings.palette;
          final authed = polzaAuth.isAuthenticated;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: authed ? p.accent.withValues(alpha: 0.55) : p.border,
                    width: authed ? 1.4 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    authed
                        ? _buildAuthed(context, p)
                        : _buildUnsigned(context, p),
                  ],
                ),
              ),
              if (authed) ...[
                const SizedBox(height: 8),
                ConnectionModelsPanel(
                  key: const ValueKey<String>('polza_models_panel'),
                  connectionId: 'polza',
                  baseUrl: PolzaAuthService.polzaBaseUrl,
                  apiKey: polzaAuth.accessToken,
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _iconBox(Palette p, IconData icon, Color color) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: color, size: 23),
    );
  }

  Widget _badge(String text, Color color, Palette p) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        softWrap: true,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _buildUnsigned(BuildContext context, Palette p) {
    final busy = polzaAuth.isAuthenticating;
    final err = polzaAuth.errorMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _iconBox(p, Icons.bolt_rounded, p.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Polza AI',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      _badge('OAuth 2.0 PKCE', p.accent, p),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Вход в один клик без ручного копирования ключей',
                    softWrap: true,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: p.muted,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (err != null && err.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.error.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: p.error.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: p.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    err,
                    softWrap: true,
                    style: TextStyle(fontSize: 12.5, color: p.text),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (!busy)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: polzaAuth.startOAuthPkceFlow,
              icon: const Icon(Icons.login_rounded, size: 19),
              label: const Text(
                'Войти через Polza',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
                padding: const EdgeInsets.symmetric(vertical: 13),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          )
        else ...[
          Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Ожидание подтверждения входа в браузере…',
                  softWrap: true,
                  style: TextStyle(fontSize: 13, color: p.text),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => _manualCodeDialog(context),
                icon: const Icon(Icons.key_rounded, size: 17),
                label: const Text('Ввести код / ключ'),
              ),
              TextButton(
                onPressed: polzaAuth.cancelAuthFlow,
                child: const Text('Отмена'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildAuthed(BuildContext context, Palette p) {
    final acc = polzaAuth.account;
    final isPolzaActive = defaultChatModel.connectionId == 'polza';
    String rub(double? amount) => amount == null ? '—' : CurrencyFormat.format(amount, 'RUB');
    final remaining = acc?.remainingLimit;
    final limit = acc?.creditLimit;
    final period = switch(acc?.limitReset) {
      'daily'=>'в день', 'weekly'=>'в неделю', 'monthly'=>'в месяц', 'never'=>'за всё время', _=>''
    };
    final limitText = acc?.limitKnown!=true ? '—' : limit==null ? 'Без лимита'
        : '${rub(remaining)} из ${rub(limit)} $period';
    final progress=limit!=null && limit>0 && remaining!=null ?
        (1 - remaining/limit).clamp(0.0,1.0):null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _iconBox(p, Icons.verified_user_rounded, p.success),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Polza AI',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      _badge('Подключено', p.success, p),
                    ],
                  ),
                  if (acc?.email.isNotEmpty == true)
                    Text(acc!.email, softWrap: true,
                        style: TextStyle(fontSize: 12, color: p.muted)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Обновить баланс и лимиты',
              onPressed: polzaAuth.isLoadingBalance
                  ? null
                  : polzaAuth.refreshAccountStatus,
              icon: polzaAuth.isLoadingBalance
                  ? SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: p.accent,
                      ),
                    )
                  : Icon(Icons.refresh_rounded, color: p.accent),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: accountMetric(p, 'Баланс', rub(acc?.balance))),
            const SizedBox(width: 10),
            Expanded(child: accountMetric(p, 'Доступно', rub(acc?.available))),
          ],
        ),
        ExpansionTile(
          tilePadding:EdgeInsets.zero,
          title:const Text('Расходы и лимит ключа',style:TextStyle(fontSize:14)),
          children:[
            SizedBox(width:double.infinity,child:accountMetric(p,'Остаток лимита',limitText,progress:progress)),
            const SizedBox(height:8),
            Row(children:[
              Expanded(child:accountMetric(p,'Сегодня',rub(acc?.usageDaily))),
              const SizedBox(width:10),
              Expanded(child:accountMetric(p,'За неделю',rub(acc?.usageWeekly))),
            ]),
            const SizedBox(height:8),
            Row(children:[
              Expanded(child:accountMetric(p,'За месяц',rub(acc?.usageMonthly))),
              const SizedBox(width:10),
              Expanded(child:accountMetric(p,'За всё время',rub(acc?.usedCredits))),
            ]),
            if(acc?.reserved!=null)...[
              const SizedBox(height:8),
              SizedBox(width:double.infinity,child:accountMetric(p,'В резерве',rub(acc?.reserved))),
            ],
          ],
        ),
        if(polzaAuth.partialAccount && !polzaAuth.isLoadingBalance)
          Text('Часть данных недоступна. Обновите по кнопке ↻.',style:TextStyle(color:p.muted,fontSize:12)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!isPolzaActive)
              FilledButton.tonalIcon(
                onPressed: () async {
                  await presets.clearActive();
                  polzaAuth.applyToSettings();
                },
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('Для новых чатов'),
              ),
            OutlinedButton.icon(
              onPressed: () => launchUrl(
                Uri.parse(PolzaAuthService.polzaBillingUrl),
                mode: LaunchMode.externalApplication,
              ),
              icon: const Icon(
                Icons.account_balance_wallet_outlined,
                size: 18,
              ),
              label: const Text('Пополнить'),
            ),
            OutlinedButton.icon(
              onPressed: () => _confirmLogout(context),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Выйти'),
            ),
          ],
        ),
      ],
    );
  }

}
