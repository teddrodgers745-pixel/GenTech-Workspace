import 'package:flutter/material.dart';
import '../../../core/models/message_part.dart';
import '../../../core/utils/currency_format.dart';
import '../../../models/chat_message.dart';

/// Stored request and response metadata only. Never infer the historical model
/// from the current chat selection or add token subsets to the invoice.
class ResponseSummary extends StatelessWidget {
  final ChatMessage message;
  final VoidCallback? onContinue;
  final bool showCost;
  final String currency;
  const ResponseSummary(this.message,
      {super.key,
      this.onContinue,
      required this.showCost,
      required this.currency});

  String? get notice => switch (message.finishReason) {
        'length' => 'Достигнут лимит ответа.',
        'content_filter' => 'Ответ ограничен фильтром провайдера.',
        'interrupted' => 'Соединение прервалось. Ответ может быть неполным.',
        'cancelled' => 'Генерация остановлена.',
        'error' => 'Провайдер сообщил об ошибке генерации.',
        'empty' => 'Модель не вернула текст ответа.',
        _ => null,
      };

  void _details(BuildContext context, MessageCost? cost) {
    final theme = Theme.of(context);
    Widget field(String label, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Text(label,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant))),
          Expanded(
              child: SelectableText(value,
                  textAlign: TextAlign.end, style: theme.textTheme.titleSmall)),
        ]));
    showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => SafeArea(
                child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    children: [
                  Text('Детали ответа', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 20),
                  if (message.providerHost.isNotEmpty)
                    field('Подключение', message.providerHost),
                  if (message.requestedModel.isNotEmpty)
                    field('Запрошена модель', message.requestedModel),
                  field(
                      'Модель в ответе API',
                      message.responseModel.isNotEmpty
                          ? message.responseModel
                          : 'Не указана'),
                  if (message.reasoningEffort.isNotEmpty)
                    field(
                        'Уровень мышления',
                        message.reasoningEffort == 'off'
                            ? 'Выкл.'
                            : message.reasoningEffort),
                  field(
                      'Завершение',
                      notice ??
                          (message.finishReason == 'stop'
                              ? 'Обычное'
                              : message.finishReason.isEmpty
                                  ? 'Не указано'
                                  : message.finishReason)),
                  if (cost != null) ...[
                    const Divider(),
                    const SizedBox(height: 12),
                    field('Входные токены', '${cost.promptTokens}'),
                    if (cost.cachedTokens != null)
                      field('Из кеша', '${cost.cachedTokens}'),
                    field('Выходные токены', '${cost.completionTokens}'),
                    if (cost.reasoningTokens != null)
                      field('На мышление', '${cost.reasoningTokens}'),
                    if (cost.searches != null)
                      field('Веб-поиски', '${cost.searches}'),
                    field('Всего токенов', '${cost.totalTokens}'),
                  ],
                  if (showCost)
                    field(
                        'Стоимость',
                        cost?.priceKnown == true
                            ? CurrencyFormat.format(cost!.cost, 'RUB')
                            : 'Нет данных'),
                ])));
  }

  @override
  Widget build(BuildContext context) {
    final cost = message.parts
        .whereType<TextPart>()
        .map((p) => p.cost)
        .whereType<MessageCost>()
        .firstOrNull;
    final theme = Theme.of(context);
    final text = [
      if (showCost && cost != null && cost.priceKnown)
        '${currency == 'RUB' ? '' : '≈ '}${CurrencyFormat.format(cost.cost, currency)}',
      if (showCost && cost != null && cost.totalTokens > 0)
        '${cost.totalTokens} ток.',
    ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (notice != null)
        Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(notice!,
                style: TextStyle(color: theme.colorScheme.primary))),
      if (onContinue != null)
        TextButton.icon(
            onPressed: onContinue,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Продолжить ответ')),
      if (onContinue != null)
        Text('Продолжение оплачивается как новый запрос.',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      if (text.isNotEmpty || message.requestedModel.isNotEmpty)
        InkWell(
            onTap: () => _details(context, cost),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                      child: Text(text.isEmpty ? 'Детали ответа' : text,
                          style: theme.textTheme.bodySmall)),
                  const Icon(Icons.chevron_right, size: 16)
                ]))),
    ]);
  }
}
