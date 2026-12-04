import 'dart:convert';
import 'dart:io';

import 'package:moveup/models/activity.dart';
import 'package:path_provider/path_provider.dart';

class RecordingDraft {
  static Future<void> _writes = Future.value();

  static Future<File> _file(String uid) async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/recording_${Uri.encodeComponent(uid)}.json');
  }

  static Future<Activity?> load(String uid) async {
    await _writes;
    final file = await _file(uid);
    return await file.exists()
        ? Activity.fromJson(
            jsonDecode(await file.readAsString()) as Map<String, dynamic>,
          )
        : null;
  }

  static Future<void> _enqueue(Future<void> Function() action) {
    final next = _writes.then((_) => action());
    _writes = next.catchError((Object _) {});
    return next;
  }

  static Future<void> save(String uid, Activity draft) => _enqueue(() async {
    final file = await _file(uid);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(draft.toJson()), flush: true);
    await tmp.rename(file.path);
  });

  static Future<void> remove(String uid, String id) => _enqueue(() async {
    final file = await _file(uid);
    if (await file.exists() &&
        jsonDecode(await file.readAsString())['id'] == id) {
      await file.delete();
    }
  });
}
