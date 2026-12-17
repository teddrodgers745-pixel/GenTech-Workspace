// Copyright (c) 2026 Minkail. All rights reserved.

import 'package:flutter/material.dart';

import '../app_state.dart';
import '../core/auth/routerai_auth_service.dart';
import '../theme.dart';
import 'connection_models_panel.dart';
import 'account_metric.dart';
import '../core/utils/currency_format.dart';

/// Карточка аккаунта RouterAI (OAuth 2.0 PKCE) — вторая секция настроек,
/// размещается ниже карточки Polza AI.
///
/// До входа: кнопка «Войти через RouterAI» (системный браузер и локальный
/// loopback-перехват редиректа), состояние ожидания и ручной ввод кода
/// или ключа. После входа: статус, баланс, лимиты и выход.
/// Панель «Загрузить модели» рендерится снаружи, сразу под карточкой.
class RouterAiAuthSection extends StatefulWidget {
  const RouterAiAuthSection({super.key});

  @override
  State<RouterAiAuthSection> createState() => _RouterAiAuthSectionState();
}

class _RouterAiAuthSectionState extends State<RouterAiAuthSection> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && routerAiAuth.isAuthenticated) routerAiAuth.refreshUsage();
    });
  }

  Future<void> _manualCodeDialog(BuildContext context) async {
    final controller = TextEditingController();
    final submitted = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Завершение входа RouterAI'),
        content: TextField(
          controller: controller,
          autofocus: true,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Код авторизации или ключ',
            hintText: 'sk-...',
          ),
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
      await routerAiAuth.completeWithCodeOrKey(submitted);
    }
  }

  Future<void> _confirmLogout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Выйти из RouterAI?'),
        content: const Text(
          'Ключ доступа будет удалён с устройства. Войти снова можно '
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
    if (ok == true) await routerAiAuth.logout();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[routerAiAuth, settings]),
        builder: (context, _) {
          final p = settings.palette;
          final authed = routerAiAuth.isAuthenticated;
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
              // Панель «Загрузить модели» рендерится СНАРУЖИ карточки,
              // сразу под ней, и только после успешного OAuth-входа.
              if (authed) ...[
                const SizedBox(height: 8),
                ConnectionModelsPanel(
                  key: const ValueKey<String>('routerai_models_panel'),
                  connectionId: 'routerai',
                  baseUrl: RouterAiAuthService.routeraiBaseUrl,
                  apiKey: routerAiAuth.accessToken,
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
    final busy = routerAiAuth.isAuthenticating;
    final err = routerAiAuth.errorMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _iconBox(p, Icons.hub_outlined, p.accent),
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
                        'RouterAI',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      _badge('OAuth 2.0 PKCE', p.accent, p),
                    ],
                  ),
                  const SizedBox(height: 2),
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
              onPressed: routerAiAuth.startOAuthPkceFlow,
              icon: const Icon(Icons.login_rounded, size: 19),
              label: const Text(
                'Войти через RouterAI',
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
                onPressed: routerAiAuth.cancelAuthFlow,
                child: const Text('Отмена'),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildAuthed(BuildContext context, Palette p) {
    final isActive =
        settings.baseUrl.trim() == RouterAiAuthService.routeraiBaseUrl &&
            settings.apiKey.trim() == routerAiAuth.accessToken.trim();
    final usage = routerAiAuth.usage;
    final busy = routerAiAuth.loadingUsage;
    final limit = usage?.limit;
    final remaining = usage?.remaining;
    final disabled = usage?.disabled ?? false;
    String money(double? amount) =>
        amount == null ? '—' : CurrencyFormat.format(amount, 'RUB');
    final period = switch (usage?.reset) {
      'daily' => 'на день',
      'weekly' => 'на неделю',
      'monthly' => 'на месяц',
      _ => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _iconBox(
              p,
              disabled
                  ? Icons.warning_amber_rounded
                  : Icons.verified_user_rounded,
              disabled ? p.error : p.success,
            ),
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
                        'RouterAI',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          color: p.text,
                        ),
                      ),
                      _badge(disabled ? 'Ключ отключён' : 'Подключено',
                          disabled ? p.error : p.success, p),
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Обновить баланс и лимиты',
              onPressed: busy ? null : routerAiAuth.refreshUsage,
              icon: busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : Icon(Icons.refresh_rounded, color: p.accent),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: accountMetric(p, 'Баланс', money(usage?.credits))),
          const SizedBox(width: 10),
          Expanded(
              child: accountMetric(
                  p,
                  limit == 0 ? 'Лимит ключа' : 'Остаток лимита',
                  limit == 0 ? 'Без ограничений' : money(remaining),
                  progress: limit != null && limit > 0 && remaining != null
                      ? (remaining / limit).clamp(0.0, 1.0)
                      : null)),
        ]),
        if (!busy && (usage?.credits == null || limit == null))
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Часть данных недоступна. Обновите баланс и лимиты.',
                  style: TextStyle(color: p.muted, fontSize: 12))),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          title: const Text('Расходы по ключу', style: TextStyle(fontSize: 14)),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          childrenPadding: const EdgeInsets.only(bottom: 12),
          children: [
            if (limit != null && limit > 0)
              Text('Лимит $period · ${money(limit)}'),
            Text('За месяц · ${money(usage?.monthly)}'),
            Text('За всё время · ${money(usage?.total)}'),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!isActive && !disabled)
              FilledButton.tonalIcon(
                onPressed: routerAiAuth.applyToSettings,
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text('Использовать в чате'),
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
