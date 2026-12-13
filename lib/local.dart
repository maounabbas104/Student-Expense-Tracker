// On-device storage with the small set of database calls the app uses.
import 'dart:async';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

typedef Json = Map<String, dynamic>;

class Timestamp {
  final DateTime _d;
  Timestamp.fromDate(this._d);
  static Timestamp now() => Timestamp.fromDate(DateTime.now());
  DateTime toDate() => _d;
}

class SetOptions {
  final bool merge;
  SetOptions({this.merge = false});
}

class FieldValue {
  final List<Object?> values;
  FieldValue._(this.values);
  static FieldValue arrayUnion(List<Object?> v) => FieldValue._(v);
}

class FirebaseFirestore {
  FirebaseFirestore._();
  static final instance = FirebaseFirestore._();
  late SharedPreferences _prefs;
  Map<String, Json> _db = {};
  final _changes = StreamController<void>.broadcast();
  int _n = 0;

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    final s = _prefs.getString('db');
    if (s != null) _db = _decode(s);
  }

  Map<String, Json> _decode(String s) {
    final raw = jsonDecode(s, reviver: (k, v) => v is Map && v['_t'] != null ? Timestamp.fromDate(DateTime.fromMillisecondsSinceEpoch(v['_t'])) : v) as Map;
    return {for (final e in raw.entries) e.key as String: Json.from(e.value)};
  }

  void _save() {
    final s = jsonEncode(_db, toEncodable: (o) => o is Timestamp ? {'_t': o.toDate().millisecondsSinceEpoch} : o);
    _db = _decode(s);
    _prefs.setString('db', s);
    _changes.add(null);
  }

  Stream<T> _watch<T>(T Function() read) => Stream<T>.multi((c) {
        c.add(read());
        final sub = _changes.stream.listen((_) => c.add(read()));
        c.onCancel = sub.cancel;
      });

  DocumentReference<Json> doc(String path) => DocumentReference<Json>(path);
  CollectionReference<Json> collection(String path) => CollectionReference<Json>(path);
}

class DocumentReference<T> {
  final String path;
  DocumentReference(this.path);
  String get id => path.split('/').last;
  FirebaseFirestore get _f => FirebaseFirestore.instance;
  CollectionReference<Json> collection(String name) => CollectionReference<Json>('$path/$name');

  Future<void> set(Json data, [SetOptions? o]) async {
    _f._db[path] = {if (o?.merge ?? false) ...?_f._db[path], ...data};
    _f._save();
  }

  Future<void> update(Json data) async {
    final cur = _f._db[path];
    if (cur == null) return;
    data.forEach((k, v) => cur[k] = v is FieldValue ? <dynamic>{...?cur[k] as List?, ...v.values}.toList() : v);
    _f._save();
  }

  Future<void> delete() async {
    _f._db.remove(path);
    _f._save();
  }

  Stream<DocumentSnapshot<T>> snapshots() => _f._watch(() => DocumentSnapshot<T>(this, _f._db[path]));
}

class DocumentSnapshot<T> {
  final DocumentReference<T> reference;
  final Json? _data;
  DocumentSnapshot(this.reference, this._data);
  String get id => reference.id;
  Json? data() => _data;
  dynamic operator [](String key) => _data?[key];
}

class QueryDocumentSnapshot<T> extends DocumentSnapshot<T> {
  QueryDocumentSnapshot(super.reference, Json super.data);
}

class QuerySnapshot<T> {
  final List<QueryDocumentSnapshot<T>> docs;
  QuerySnapshot(this.docs);
}

class Query<T> {
  final String path;
  final String? order, field;
  final bool desc;
  final Object? contains;
  Query(this.path, {this.order, this.desc = false, this.field, this.contains});
  Query<T> orderBy(String f, {bool descending = false}) => Query<T>(path, order: f, desc: descending, field: field, contains: contains);
  Query<T> where(String f, {Object? arrayContains}) => Query<T>(path, order: order, desc: desc, field: f, contains: arrayContains);

  Stream<QuerySnapshot<T>> snapshots() {
    final f = FirebaseFirestore.instance;
    return f._watch(() {
      final docs = [
        for (final e in f._db.entries)
          if (e.key.startsWith('$path/') && !e.key.substring(path.length + 1).contains('/') && (field == null || (e.value[field] as List).contains(contains)))
            QueryDocumentSnapshot<T>(DocumentReference<T>(e.key), e.value)
      ];
      if (order != null) {
        docs.sort((a, b) {
          final r = (a[order!] as Timestamp).toDate().compareTo((b[order!] as Timestamp).toDate());
          return desc ? -r : r;
        });
      }
      return QuerySnapshot<T>(docs);
    });
  }
}

class CollectionReference<T> extends Query<T> {
  CollectionReference(super.path);
  DocumentReference<T> doc([String? id]) => DocumentReference<T>('$path/${id ?? '${DateTime.now().microsecondsSinceEpoch}-${FirebaseFirestore.instance._n++}'}');
  Future<void> add(Json data) => doc().set(data);
}
