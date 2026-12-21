import 'dart:convert';

enum ProjectFileKind { document, code, table }

/// Independent editable copy. File bodies are never part of ProjectContext.
class ProjectFile {
  final String id, projectId, title, body;
  final ProjectFileKind kind;
  final int updatedMs;
  static const maxSize = 100000;
  static const maxRows = 100;
  static const maxColumns = 20;
  const ProjectFile(this.id, this.projectId, this.kind, this.title, this.body,
      this.updatedMs);

  List<List<String>> get cells {
    final values = (jsonDecode(body) as List)
        .map((row) => List<String>.from(row as List))
        .toList();
    if (values.isEmpty ||
        values.length > maxRows ||
        values.first.isEmpty ||
        values.first.length > maxColumns ||
        values.any((r) => r.length != values.first.length)) {
      throw const FormatException('Invalid table dimensions');
    }
    return values;
  }

  String get filename {
    final base = title
        .replaceAll(RegExp(r'[^a-zA-Zа-яА-ЯёЁ0-9._ -]'), '_')
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    final name = base.isEmpty ? 'GenTech' : base;
    final suffix = switch (kind) {
      ProjectFileKind.table => '.csv',
      ProjectFileKind.document => '.md',
      ProjectFileKind.code =>
        RegExp(r'\.[a-zA-Z0-9]{1,10}$').hasMatch(name) ? '' : '.txt',
    };
    return name.toLowerCase().endsWith(suffix) ? name : '$name$suffix';
  }

  /// Human-readable text for copying into a note, without spreadsheet escaping.
  String get text => kind == ProjectFileKind.table
      ? cells.map((r) => r.join('\t')).join('\n')
      : body;

  String get exportText {
    if (kind != ProjectFileKind.table) return body;
    // Spreadsheet readers may execute untrusted model output as a formula.
    String quote(String value) {
      final safe = RegExp(r'^[\s\uFEFF]*[=+@-]|^[\t\r\n]').hasMatch(value) &&
              !RegExp(r'^-\d+(\.\d+)?$').hasMatch(value)
          ? "'$value"
          : value;
      return '"${safe.replaceAll('"', '""')}"';
    }

    return '\uFEFF${cells.map((row) => row.map(quote).join(',')).join('\r\n')}';
  }
}
