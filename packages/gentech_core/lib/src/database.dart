import 'dart:ffi';
import 'dart:io';
import 'package:sqlite3/open.dart' as sqlite;
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'workspace.dart';
import 'project_file.dart';

// Linux runtime packages often install only the versioned shared object.
void _setupSqlite() {
  if (Platform.isLinux) {
    sqlite.open.overrideFor(sqlite.OperatingSystem.linux,
        () => DynamicLibrary.open('libsqlite3.so.0'));
  }
}

class WorkspaceDatabase extends GeneratedDatabase {
  WorkspaceDatabase._(super.executor);
  factory WorkspaceDatabase.file(File file) => WorkspaceDatabase._(
      NativeDatabase.createInBackground(file, isolateSetup: _setupSqlite));
  factory WorkspaceDatabase.memory() {
    _setupSqlite();
    return WorkspaceDatabase._(NativeDatabase.memory());
  }

  @override
  int get schemaVersion => 2;
  @override
  Iterable<TableInfo<Table, dynamic>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (_) async {
          await transaction(() async {
            for (final statement in _schema) {
              await customStatement(statement);
            }
          });
        },
        onUpgrade: (_, from, to) async {
          if (from != 1 || to != 2) {
            throw StateError('Unsupported schema $from to $to');
          }
          await customStatement(_filesTable);
        },
        beforeOpen: (_) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await customStatement('PRAGMA secure_delete = ON');
        },
      );

  static const _filesTable = '''
    CREATE TABLE IF NOT EXISTS project_files(
      id TEXT PRIMARY KEY NOT NULL,
      project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE,
      kind TEXT NOT NULL, title TEXT NOT NULL, body TEXT NOT NULL, updated_ms INTEGER NOT NULL
    )''';

  static const _schema = [
    'CREATE TABLE projects(id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, instructions TEXT NOT NULL)',
    _filesTable,
    '''CREATE TABLE memories(id TEXT PRIMARY KEY NOT NULL, project_id TEXT REFERENCES projects(id) ON DELETE CASCADE,
        content TEXT NOT NULL, file_name TEXT, enabled INTEGER NOT NULL CHECK(enabled IN (0,1)))''',
    '''CREATE TABLE chats(id TEXT PRIMARY KEY NOT NULL, header TEXT NOT NULL,
        project_id TEXT REFERENCES projects(id) ON DELETE SET NULL)''',
    '''CREATE TABLE messages(chat_id TEXT NOT NULL REFERENCES chats(id) ON DELETE CASCADE,
        position INTEGER NOT NULL, content TEXT NOT NULL, PRIMARY KEY(chat_id, position))''',
    '''CREATE TABLE workspace(id INTEGER PRIMARY KEY CHECK(id=1), current_chat TEXT REFERENCES chats(id) ON DELETE SET NULL,
        recovering INTEGER NOT NULL CHECK(recovering IN (0,1)))''',
  ];

  /// Only advance the diff baseline after a successful commit.
  Map<String, ChatRecord>? _committed;

  Map<String, ProjectFile> _files = {};

  void _committedSnapshot(WorkspaceData data) {
    _committed = {for (final chat in data.chats) chat.id: chat};
    _files = {for (final file in data.files) file.id: file};
  }

  Future<WorkspaceData> open(WorkspaceData Function() legacy,
      {bool alreadyMigrated = false}) async {
    final data = await transaction(() async {
      final state =
          await customSelect('SELECT * FROM workspace').getSingleOrNull();
      if (state == null) {
        if (alreadyMigrated)
          throw StateError('Missing workspace after migration');
        for (final table in [
          'chats',
          'projects',
          'memories',
          'messages',
          'project_files'
        ]) {
          if ((await customSelect('SELECT 1 FROM $table LIMIT 1').get())
              .isNotEmpty) {
            throw StateError('Unexpected data without workspace marker');
          }
        }
        final source = legacy();
        await _write(source, {});
        final imported = await _read();
        final rows = {for (final chat in imported.chats) chat.id: chat};
        if (imported.current != source.current ||
            source.chats.length != rows.length ||
            source.chats.any((chat) {
              final copy = rows[chat.id];
              return copy == null ||
                  copy.header != chat.header ||
                  copy.messages.length != chat.messages.length ||
                  chat.messages
                      .asMap()
                      .entries
                      .any((entry) => entry.value != copy.messages[entry.key]);
            })) throw StateError('History verification failed');
        return imported;
      }
      return _read();
    });
    _committedSnapshot(data);
    return data;
  }

  Future<WorkspaceData> _read() async {
    final state = await customSelect('SELECT * FROM workspace').getSingle();
    final projects =
        await customSelect('SELECT * FROM projects ORDER BY rowid').get();
    final memories =
        await customSelect('SELECT * FROM memories ORDER BY rowid').get();
    final files = await customSelect(
            'SELECT * FROM project_files ORDER BY updated_ms DESC')
        .get();
    final chats =
        await customSelect('SELECT * FROM chats ORDER BY rowid').get();
    final messages = <String, List<String>>{};
    for (final row in await customSelect(
            'SELECT * FROM messages ORDER BY chat_id, position')
        .get()) {
      final group = messages.putIfAbsent(row.read('chat_id'), () => []);
      if (row.read<int>('position') != group.length)
        throw StateError('Missing message');
      group.add(row.read('content'));
    }
    if ((await customSelect('PRAGMA foreign_key_check').get()).isNotEmpty) {
      throw StateError('Invalid workspace references');
    }
    return WorkspaceData(
      current: state.readNullable('current_chat'),
      recovering: state.read<int>('recovering') == 1,
      projects: [
        for (final p in projects)
          Project(p.read('id'), p.read('name'),
              instructions: p.read('instructions'))
      ],
      files: [
        for (final f in files)
          ProjectFile(
              f.read('id'),
              f.read('project_id'),
              ProjectFileKind.values.byName(f.read('kind')),
              f.read('title'),
              f.read('body'),
              f.read('updated_ms')),
      ],
      entries: [
        for (final m in memories)
          MemoryEntry(m.read('id'), m.read('content'),
              projectId: m.readNullable('project_id'),
              fileName: m.readNullable('file_name'),
              enabled: m.read<int>('enabled') == 1)
      ],
      chats: [
        for (final c in chats)
          ChatRecord(c.read('id'), c.read('header'),
              messages[c.read<String>('id')] ?? const [],
              projectId: c.readNullable('project_id'))
      ],
    );
  }

  // Serialise snapshots from UI actions, text responses and background jobs.
  Future<void> _tail = Future.value();
  Future<void> save(WorkspaceData data) {
    final task = _tail.then((_) async {
      final old = _committed;
      if (old == null) throw StateError('Workspace not open');
      await transaction(() => _write(data, old));
      _committedSnapshot(data);
    });
    _tail = task.catchError((Object _) {});
    return task;
  }

  Future<void> _write(WorkspaceData data, Map<String, ChatRecord> old) async {
    final ids = {for (final c in data.chats) c.id};
    final projectIds = {for (final project in data.projects) project.id};
    final entryIds = {for (final e in data.entries) e.id};
    final fileIds = {for (final file in data.files) file.id};
    if (fileIds.length != data.files.length ||
        ids.length != data.chats.length ||
        projectIds.length != data.projects.length ||
        entryIds.length != data.entries.length ||
        ids.contains('')) throw StateError('Invalid IDs');
    for (final p in data.projects) {
      await customStatement(
          '''INSERT INTO projects VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET
          name=excluded.name, instructions=excluded.instructions
          WHERE name<>excluded.name OR instructions<>excluded.instructions''',
          [p.id, p.name, p.instructions]);
    }
    for (final id in _files.keys.where((id) => !fileIds.contains(id))) {
      await customStatement('DELETE FROM project_files WHERE id=?', [id]);
    }
    for (final f in data.files) {
      if (identical(f, _files[f.id])) continue;
      if (f.body.length > ProjectFile.maxSize ||
          f.title.trim().isEmpty ||
          !projectIds.contains(f.projectId)) throw StateError('Invalid file');
      if (f.kind == ProjectFileKind.table) f.cells;
      await customStatement(
          '''INSERT INTO project_files VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
          project_id=excluded.project_id, kind=excluded.kind, title=excluded.title,
          body=excluded.body, updated_ms=excluded.updated_ms''',
          [f.id, f.projectId, f.kind.name, f.title, f.body, f.updatedMs]);
    }
    for (final m in data.entries) {
      await customStatement(
          '''INSERT INTO memories VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET
        content=excluded.content, enabled=excluded.enabled, file_name=excluded.file_name, project_id=excluded.project_id
        WHERE content<>excluded.content OR enabled<>excluded.enabled OR file_name IS NOT excluded.file_name OR project_id IS NOT excluded.project_id''',
          [m.id, m.projectId, m.text, m.fileName, m.enabled ? 1 : 0]);
    }
    for (final id in old.keys.where((id) => !ids.contains(id))) {
      await customStatement('DELETE FROM chats WHERE id=?', [id]);
    }
    for (final c in data.chats) {
      final last = old[c.id];
      if (c.header != last?.header || c.projectId != last?.projectId) {
        await customStatement(
            '''INSERT INTO chats VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET
            header=excluded.header, project_id=excluded.project_id''',
            [c.id, c.header, c.projectId]);
      }
      final before = last?.messages ?? const <String>[];
      if (before.length > c.messages.length) {
        await customStatement(
            'DELETE FROM messages WHERE chat_id=? AND position>=?',
            [c.id, c.messages.length]);
      }
      for (int i = 0; i < c.messages.length; i++) {
        if (i < before.length && before[i] == c.messages[i]) continue;
        await customStatement('INSERT OR REPLACE INTO messages VALUES(?,?,?)',
            [c.id, i, c.messages[i]]);
      }
    }
    for (final table in ['memories', 'projects']) {
      final keep = table == 'projects' ? projectIds : entryIds;
      for (final row in await customSelect('SELECT id FROM $table').get()) {
        final id = row.read<String>('id');
        if (!keep.contains(id))
          await customStatement('DELETE FROM $table WHERE id=?', [id]);
      }
    }
    await customStatement('INSERT OR REPLACE INTO workspace VALUES(1,?,?)',
        [data.current, data.recovering ? 1 : 0]);
  }
}
