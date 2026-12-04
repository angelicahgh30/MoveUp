import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:moveup/services/workout_cloud.dart';

// Daftar data milik satu akun yang disimpan sebagai file JSON di penyimpanan aplikasi.
// Akun baru dimulai dengan isi awal yang ditentukan oleh [seed].
abstract class JsonListStore<T> extends ChangeNotifier {
  JsonListStore(this._fileName);

  final String _fileName;
  final List<T> _items = [];
  String? _uid;
  int _loadVersion = 0;
  Future<void> _pendingSave = Future.value();
  WorkoutCloud? _cloud;
  StreamSubscription<Map<String, WorkoutData>>? _subscription;
  Timer? _retry;
  final _versions = <String, String>{};
  final _dirty = <String>{};
  final _heads = <String, WorkoutData>{};
  bool _syncing = false;
  bool _ready = false;
  bool syncFailed = false;
  int get pendingCount => _dirty.length;
  String? get owner => _uid;

  List<T> get items => List.unmodifiable(_items);

  String idOf(T item);
  Map<String, dynamic> encode(T item);
  T decode(Map<String, dynamic> json);
  List<T> seed();

  // Urutan tampilan; null berarti mengikuti urutan penambahan
  Comparator<T>? get order => null;

  // Melengkapi data versi lama setelah dibaca; kembalikan null kalau tidak ada yang berubah
  List<T>? upgrade(List<T> loaded) => null;

  T? byId(String id) {
    for (final item in _items) {
      if (idOf(item) == id) return item;
    }
    return null;
  }

  Future<File> fileFor(String uid) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/${_fileName}_$uid.json');
  }

  Future<void> loadFor(String uid, {WorkoutCloud? cloud}) async {
    if (_uid == uid && _ready) return;
    _disconnect();
    final version = ++_loadVersion;
    _uid = uid;
    _items.clear();
    notifyListeners();
    try {
      await _pendingSave;
      final file = await fileFor(uid);
      final exists = await file.exists();
      final saved = exists ? jsonDecode(await file.readAsString()) : null;
      final envelope = saved is Map<String, dynamic> ? saved : null;
      final read = exists
          ? ((envelope?['items'] ?? saved) as List<dynamic>)
              .map((e) => decode(e as Map<String, dynamic>))
              .toList()
          : seed();
      final upgraded = exists ? upgrade(read) : null;
      final loaded = upgraded ?? read;
      // Pengguna bisa saja keluar selagi file dibaca
      if (version != _loadVersion) return;
      _cloud = cloud;
      if (envelope != null) {
        _versions.addAll((envelope['versions'] as Map).cast<String, String>());
        _dirty.addAll((envelope['pending'] as List).cast<String>());
      } else if (cloud != null) {
        for (final item in loaded) {
          _versions[idOf(item)] = '0';
          _dirty.add(idOf(item));
        }
      }
      _items
        ..clear()
        ..addAll(loaded);
      _sort();
      if (!exists || upgraded != null || (cloud != null && envelope == null)) await _save();
      if (version != _loadVersion) return;
      _ready = true;
      notifyListeners();
      _listen();
    } catch (e) {
      debugPrint('Gagal memuat $_fileName: $e');
      rethrow;
    }
  }

  void clear() {
    _loadVersion++;
    _disconnect();
    _uid = null;
    _items.clear();
    notifyListeners();
  }

  Future<void> add(T item) async {
    _items.removeWhere((e) => idOf(e) == idOf(item));
    _items.add(item);
    await _changed([idOf(item)]);
  }

  Future<void> update(T item) async {
    final i = _items.indexWhere((e) => idOf(e) == idOf(item));
    if (i < 0) return;
    _items[i] = item;
    await _changed([idOf(item)]);
  }

  Future<void> remove(String id) async {
    _items.removeWhere((e) => idOf(e) == id);
    await _changed([id]);
  }

  Future<void> replaceAll(List<T> items) async {
    final before = {for (final item in _items) idOf(item): jsonEncode(encode(item))};
    final changed = <String>{};
    for (final item in items) {
      if (before.remove(idOf(item)) != jsonEncode(encode(item))) changed.add(idOf(item));
    }
    _items
      ..clear()
      ..addAll(items);
    await _changed({...changed, ...before.keys});
  }

  Future<void> resetToSample() => replaceAll(seed());

  Future<void> _changed(Iterable<String> ids) async {
    if (_cloud != null || _versions.isNotEmpty) {
      for (final id in ids) {
        final last = int.tryParse((_versions[id] ?? '0').split('-').first) ?? 0;
        final tick = max(last + 1, DateTime.now().microsecondsSinceEpoch);
        _versions[id] = '${tick.toString().padLeft(18, '0')}-${Random.secure().nextInt(1 << 30)}';
        _dirty.add(id);
      }
    }
    _sort();
    final save = _save();
    notifyListeners();
    await save;
    unawaited(_sync());
  }

  void _disconnect() {
    _ready = false;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _retry?.cancel();
    _cloud = null;
    _heads.clear();
    _versions.clear();
    _dirty.clear();
    _syncing = false;
    syncFailed = false;
  }

  void _listen() {
    final cloud = _cloud;
    if (cloud == null) return;
    final version = _loadVersion;
    _subscription = cloud.watch().listen((heads) {
      if (version != _loadVersion) return;
      _heads.addAll(heads);
      unawaited(_sync());
    }, onError: (Object error) {
      if (version != _loadVersion) return;
      unawaited(_subscription?.cancel());
      _subscription = null;
      _retrySync(error);
    });
    unawaited(_sync());
  }

  void _retrySync(Object error) {
    debugPrint('Sinkronisasi $_fileName tertunda: $error');
    syncFailed = true;
    notifyListeners();
    _retry?.cancel();
    _retry = Timer(const Duration(seconds: 20), () {
      if (_subscription == null) {
        _listen();
      } else {
        unawaited(_sync());
      }
    });
  }

  Future<void> _sync() async {
    final cloud = _cloud;
    if (cloud == null || !_ready || _syncing) return;
    final version = _loadVersion;
    _syncing = true;
    try {
      while (version == _loadVersion && (_heads.isNotEmpty || _dirty.isNotEmpty)) {
        final id = _heads.isNotEmpty ? _heads.keys.first : _dirty.first;
        final candidate = _heads.remove(id);
        final local = _versions[id];
        final pending = _dirty.contains(id);
        final WorkoutData head;
        if (candidate != null) {
          final compare = (candidate['rev'] as String).compareTo(local ?? '');
          if (compare < 0 || (compare == 0 && !pending)) continue;
          head = candidate;
        } else {
          final item = byId(id);
          await _pendingSave;
          if (version != _loadVersion || local != _versions[id]) continue;
          head = await cloud.put(id, local!, item == null ? null : encode(item));
        }
        if (version != _loadVersion || local != _versions[id]) continue;
        final revision = head['rev'] as String;
        if (revision != local || revision == '0') {
          WorkoutData? data;
          try {
            data = await cloud.read(id, head);
          } catch (_) {
            if (version == _loadVersion) _heads.putIfAbsent(id, () => head);
            rethrow;
          }
          if (version != _loadVersion || local != _versions[id]) continue;
          final item = data == null ? null : decode(data);
          _items.removeWhere((e) => idOf(e) == id);
          if (item != null) _items.add(item);
          _sort();
        }
        _versions[id] = revision;
        _dirty.remove(id);
        await _save();
        if (version == _loadVersion) notifyListeners();
      }
      if (version == _loadVersion && syncFailed && _subscription != null) {
        syncFailed = false;
        notifyListeners();
      }
    } catch (error) {
      if (version == _loadVersion) _retrySync(error);
    } finally {
      if (version == _loadVersion) _syncing = false;
    }
  }

  void _sort() {
    final compare = order;
    if (compare != null) _items.sort(compare);
  }

  Future<void> _save() {
    final uid = _uid;
    if (uid == null) return Future.value();
    final records = _items.map(encode).toList();
    final contents = jsonEncode(_cloud == null && _versions.isEmpty ? records : {
      'items': records, 'versions': _versions, 'pending': _dirty.toList(),
    });
    final save = _pendingSave.then((_) async {
      final file = await fileFor(uid);
      // Tulis ke file sementara sebelum mengganti data akun.
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(contents, flush: true);
      await tmp.rename(file.path);
    });
    _pendingSave = save.catchError((Object _) {});
    return save;
  }
}
