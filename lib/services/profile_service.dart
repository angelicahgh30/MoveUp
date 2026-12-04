import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:moveup/models/user_profile.dart';
import 'package:moveup/services/chat_service.dart';

class ProfileService extends ChangeNotifier {
  ProfileService._();

  static final instance = ProfileService._();

  // Dipakai untuk kalori kalau profil belum dimuat
  static const defaultWeightKg = 65.0;

  UserProfile? _profile;
  String? _activeUid;
  UserProfile? get profile => _profile;
  bool firstGoalPending = false;

  double get weightKg => _profile?.weightKg ?? defaultWeightKg;

  DocumentReference<Map<String, dynamic>> _doc(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  // Mengembalikan null kalau pengguna belum melengkapi profil
  Future<UserProfile?> load(String uid) async {
    _activeUid = uid;
    final snap = await _doc(uid).get();
    if (_activeUid != uid) return null;
    final data = snap.data();
    if (data == null && snap.metadata.isFromCache) {
      throw StateError('Profil belum tersedia di perangkat ini.');
    }
    firstGoalPending = data?['firstGoalPending'] == true;
    _profile = data == null ? null : UserProfile.fromMap(uid, data);
    if (_profile != null) _publish(_profile!);
    notifyListeners();
    return _profile;
  }

  Future<void> save(UserProfile profile, {bool isNew = false}) async {
    await _doc(profile.uid).set({
      ...profile.toMap(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
      if (isNew) 'firstGoalPending': true,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    if (isNew) firstGoalPending = true;
    _profile = profile;
    _publish(profile);
    notifyListeners();
  }

  Future<void> finishFirstGoal(String uid) async {
    final doc = _doc(uid);
    // Firestore menyimpan perubahan offline dalam antrean perangkat.
    final localAck = Completer<void>();
    final subscription = doc.snapshots().listen((snap) {
      if (snap.data()?['firstGoalPending'] == false && !localAck.isCompleted) localAck.complete();
    }, onError: (Object error) {
      if (!localAck.isCompleted) localAck.completeError(error);
    });
    try {
      final write = doc.update({'firstGoalPending': false}).catchError((Object error) {
        if (_activeUid == uid) {
          firstGoalPending = true;
          notifyListeners();
        }
        throw error;
      });
      await Future.any([write, localAck.future]);
    } finally {
      await subscription.cancel();
    }
    if (_activeUid != uid) return;
    firstGoalPending = false;
    notifyListeners();
  }

  // Direktori chat bersifat pelengkap, jadi kegagalannya tidak menggagalkan simpan profil
  void _publish(UserProfile profile) {
    ChatService.publishProfile(profile).catchError((Object e) => debugPrint('Gagal memperbarui direktori chat: $e'));
  }

  void clear() {
    _activeUid = null;
    _profile = null;
    notifyListeners();
  }
}
