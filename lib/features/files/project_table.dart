import 'package:flutter/material.dart';
import 'package:gentech_core/gentech_core.dart';

import '../projects/project_editors.dart';

class ProjectTable extends StatelessWidget {
  final List<List<String>> rows;
  final VoidCallback? onChanged;
  const ProjectTable(this.rows, {super.key, this.onChanged});

  Future<void> _cell(BuildContext context, int y, int x) async {
    var text = rows[y][x];
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Строка ${y + 1} · Столбец ${x + 1}'),
        content: TextFormField(
          initialValue: text,
          autofocus: true,
          minLines: 1,
          maxLines: 6,
          onChanged: (v) => text = v,
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, text),
              child: const Text('Готово')),
        ],
      ),
    );
    if (context.mounted && result != null && result != rows[y][x]) {
      rows[y][x] = result;
      onChanged!();
    }
  }

  Future<void> _remove(BuildContext context, bool row) async {
    final values = row ? rows.last : rows.map((r) => r.last);
    if (values.any((v) => v.isNotEmpty) &&
        !await confirmRemoval(
            context,
            row ? 'Удалить последнюю строку?' : 'Удалить последний столбец?',
            'Текст в ячейках будет удалён.')) return;
    if (!context.mounted) return;
    if (row) {
      rows.removeLast();
    } else {
      for (final r in rows) {
        r.removeLast();
      }
    }
    onChanged!();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final columns = rows.first.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (onChanged != null)
        Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
          TextButton.icon(
              onPressed: rows.length >= ProjectFile.maxRows
                  ? null
                  : () {
                      rows.add(List.filled(columns, '', growable: true));
                      onChanged!();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Строка')),
          TextButton.icon(
              onPressed: columns >= ProjectFile.maxColumns
                  ? null
                  : () {
                      for (final row in rows) {
                        row.add('');
                      }
                      onChanged!();
                    },
              icon: const Icon(Icons.add),
              label: const Text('Столбец')),
          PopupMenuButton<bool>(
              tooltip: 'Размер таблицы',
              itemBuilder: (_) => [
                    PopupMenuItem(
                        value: true,
                        enabled: rows.length > 1,
                        child: const Text('Удалить последнюю строку')),
                    PopupMenuItem(
                        value: false,
                        enabled: columns > 1,
                        child: const Text('Удалить последний столбец')),
                  ],
              onSelected: (row) => _remove(context, row)),
        ]),
      LayoutBuilder(
          builder: (_, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                  defaultColumnWidth: FixedColumnWidth(
                      (constraints.maxWidth / columns)
                          .clamp(144.0, double.infinity)),
                  border: TableBorder.all(color: theme.dividerColor),
                  children: [
                    for (int y = 0; y < rows.length; y++)
                      TableRow(
                          decoration: y == 0
                              ? BoxDecoration(
                                  color: theme.colorScheme.primary
                                      .withValues(alpha: .13))
                              : null,
                          children: [
                            for (int x = 0; x < columns; x++)
                              InkWell(
                                  onTap: onChanged == null
                                      ? null
                                      : () => _cell(context, y, x),
                                  child: Container(
                                      alignment: Alignment.centerLeft,
                                      constraints:
                                          const BoxConstraints(minHeight: 50),
                                      padding: const EdgeInsets.all(10),
                                      child: Text(rows[y][x],
                                          style: y == 0
                                              ? theme.textTheme.titleSmall
                                              : null))),
                          ])
                  ]))),
      if (onChanged != null)
        const Padding(
            padding: EdgeInsets.only(top: 12),
            child: Text(
                'Нажмите на ячейку, чтобы изменить текст. Первая строка содержит заголовки.')),
    ]);
  }
}
