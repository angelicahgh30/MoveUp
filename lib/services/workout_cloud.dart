import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:moveup/services/photo_store.dart';

typedef WorkoutData = Map<String, dynamic>;

abstract interface class WorkoutCloud {
  Stream<Map<String, WorkoutData>> watch();
  Future<WorkoutData> put(String id, String revision, WorkoutData? value);
  Future<WorkoutData?> read(String id, WorkoutData head);
}

class FirestoreWorkouts implements WorkoutCloud {
  FirestoreWorkouts(String uid, String kind)
    : _docs = FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection(kind),
      _withPhotos = kind == 'activities';

  final CollectionReference<WorkoutData> _docs;
  final bool _withPhotos;
  static const _chunkSize = 480 * 1024;

  @override
  Stream<Map<String, WorkoutData>> watch() => _docs.snapshots().map(
    (snapshot) => {
      for (final change in snapshot.docChanges)
        if (change.type != DocumentChangeType.removed)
          change.doc.id: change.doc.data()!,
    },
  );

  @override
  Future<WorkoutData> put(
    String id,
    String revision,
    WorkoutData? value,
  ) async {
    final doc = _docs.doc(id);
    final previous = (await doc.get(const GetOptions(source: Source.server)))
        .data();
    if (previous != null &&
        (previous['rev'] as String).compareTo(revision) >= 0) {
      return previous;
    }
    final head = <String, dynamic>{'rev': revision, 'deleted': value == null};
    if (value != null) {
      final photos = <String, String>{};
      if (_withPhotos) {
        for (final name in (value['photos'] as List).cast<String>()) {
          final file = PhotoStore.fileOf(name);
          if (file != null) {
            photos[name] = base64Encode(await file.readAsBytes());
          }
        }
      }
      final bytes = gzip.encode(
        utf8.encode(jsonEncode({'item': value, 'photos': photos})),
      );
      if (bytes.length <= 32 * 1024) {
        head['body'] = Blob(Uint8List.fromList(bytes));
      } else {
        final group = doc.collection('parts');
        final prefix = group.doc().id;
        final count = (bytes.length / _chunkSize).ceil();
        head.addAll({'prefix': prefix, 'count': count});
        for (var i = 0; i < count; i++) {
          final end = min((i + 1) * _chunkSize, bytes.length);
          await group.doc('${prefix}_$i').set({
            'body': Blob(
              Uint8List.fromList(bytes.sublist(i * _chunkSize, end)),
            ),
          });
        }
      }
    }
    // Tandai revisi aktif hanya setelah semua potongan tersedia.
    final (winner, obsolete) = await FirebaseFirestore.instance.runTransaction((
      tx,
    ) async {
      final latest = (await tx.get(doc)).data();
      if (latest != null && (latest['rev'] as String).compareTo(revision) >= 0) {
        return (latest, head);
      }
      tx.set(doc, head);
      return (head, latest);
    });
    if (obsolete?['prefix'] case final String prefix) {
      for (var i = 0; i < (obsolete!['count'] as int); i++) {
        await doc.collection('parts').doc('${prefix}_$i').delete();
      }
    }
    return winner;
  }

  @override
  Future<WorkoutData?> read(String id, WorkoutData head) async {
    if (head['deleted'] == true) return null;
    final bytes = BytesBuilder(copy: false);
    if (head['body'] case final Blob body) {
      bytes.add(body.bytes);
    } else {
      final parts = _docs.doc(id).collection('parts');
      for (var i = 0; i < (head['count'] as int); i++) {
        final chunk = await parts.doc('${head['prefix']}_$i').get();
        bytes.add((chunk.get('body') as Blob).bytes);
      }
    }
    final data =
        jsonDecode(utf8.decode(gzip.decode(bytes.takeBytes()))) as WorkoutData;
    if (_withPhotos) {
      for (final entry in (data['photos'] as WorkoutData).entries) {
        await PhotoStore.restore(
          entry.key,
          base64Decode(entry.value as String),
        );
      }
    }
    return data['item'] as WorkoutData;
  }
}
