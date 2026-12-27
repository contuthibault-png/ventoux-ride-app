import 'dart:convert';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Base SQLite locale : une table de documents JSON, avec trace compressée facultative.
class Store {
  Store._(this._db);
  final Database _db;

  static Future<String> path() async => p.join(await getDatabasesPath(), 'ventoux.db');

  static Future<Store> open() async => Store._(await openDatabase(await path(), version: 1, onCreate: (d, _) async {
        await d.execute('CREATE TABLE docs(kind TEXT NOT NULL, id TEXT NOT NULL, json TEXT NOT NULL, track BLOB, PRIMARY KEY(kind, id))');
      }));

  Future<List<Map<String, dynamic>>> all(String kind) async =>
      [for (final r in await _db.query('docs', columns: ['json'], where: 'kind = ?', whereArgs: [kind])) jsonDecode(r['json'] as String)];

  /// Enregistre le document. Sans `track`, une trace déjà présente est conservée.
  Future<void> put(String kind, String id, Object json, {Uint8List? track}) async {
    final j = jsonEncode(json);
    if (track == null) {
      final n = await _db.update('docs', {'json': j}, where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
      if (n > 0) return;
    }
    await _db.insert('docs', {'kind': kind, 'id': id, 'json': j, 'track': track}, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Uint8List?> track(String kind, String id) async {
    final r = await _db.query('docs', columns: ['track'], where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
    return r.isEmpty ? null : r.first['track'] as Uint8List?;
  }

  Future<void> dropTrack(String kind, String id) => _db.update('docs', {'track': null}, where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
  Future<void> delete(String kind, String id) => _db.delete('docs', where: 'kind = ? AND id = ?', whereArgs: [kind, id]);
  Future<void> clear(String kind) => _db.delete('docs', where: 'kind = ?', whereArgs: [kind]);
  Future<void> close() => _db.close();
}
