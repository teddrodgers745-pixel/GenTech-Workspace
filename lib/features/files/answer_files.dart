import 'dart:convert';
import 'package:gentech_core/gentech_core.dart';
import 'package:markdown/markdown.dart' as md;

typedef FileDraft = ({ProjectFileKind kind, String title, String body});

/// Read the same fenced blocks and GitHub tables that the chat renders.
/// Keep raw code and inline Markdown rather than converting content to HTML.
Iterable<FileDraft> answerFiles(String answer) sync* {
  if (answer.trim().isEmpty || answer.length > ProjectFile.maxSize) return;
  yield (kind: ProjectFileKind.document, title: 'Ответ модели', body: answer);
  final document = md.Document(
      encodeHtml: false,
      withDefaultInlineSyntaxes: false,
      blockSyntaxes: [const md.TableSyntax()]);
  var codeNumber = 0, tableNumber = 0;
  Iterable<md.Element> blocks(Iterable<md.Node> nodes) sync* {
    for (final element in nodes.whereType<md.Element>()) {
      if (element.tag == 'pre' || element.tag == 'table') {
        yield element;
      } else if (element.children != null) {
        yield* blocks(element.children!);
      }
    }
  }

  for (final block in blocks(document.parse(answer))) {
    if (block.tag == 'pre') {
      final code = block.children!.first as md.Element;
      if (code.textContent.trim().isEmpty) continue;
      final language =
          code.attributes['class']?.replaceFirst('language-', '').toLowerCase();
      const names = {
        'javascript': 'js',
        'typescript': 'ts',
        'python': 'py',
        'ruby': 'rb',
        'bash': 'sh',
        'csharp': 'cs',
        'kotlin': 'kt',
        'rust': 'rs',
        'markdown': 'md',
        'plaintext': 'txt'
      };
      final suffix = names[language] ??
          (language != null && RegExp(r'^[a-z0-9]{1,10}$').hasMatch(language)
              ? language
              : 'txt');
      yield (
        kind: ProjectFileKind.code,
        title: 'code-${++codeNumber}.$suffix',
        body: code.textContent
      );
    } else {
      final rows = [
        for (final section in block.children!.whereType<md.Element>())
          for (final row in section.children!.whereType<md.Element>())
            [for (final cell in row.children!) cell.textContent]
      ];
      if (rows.isEmpty ||
          rows.first.isEmpty ||
          rows.first.length > ProjectFile.maxColumns ||
          rows.length > ProjectFile.maxRows) continue;
      final body = jsonEncode(rows);
      if (body.length <= ProjectFile.maxSize) {
        yield (
          kind: ProjectFileKind.table,
          title: 'Таблица ${++tableNumber}',
          body: body
        );
      }
    }
  }
}
