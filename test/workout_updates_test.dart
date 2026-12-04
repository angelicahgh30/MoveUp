import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/screens/first_goal_screen.dart';
import 'package:moveup/services/goal_store.dart';
import 'package:moveup/services/json_list_store.dart';
import 'package:moveup/services/recording_draft.dart';
import 'package:moveup/services/reminder_store.dart';
import 'package:moveup/services/workout_cloud.dart';
import 'package:moveup/services/workout_reminders.dart';
import 'package:timezone/data/latest.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

class _Device extends JsonListStore<Activity> {
  _Device(super.fileName);
  @override
  String idOf(Activity item) => item.id;
  @override
  Map<String, dynamic> encode(Activity item) => item.toJson();
  @override
  Activity decode(Map<String, dynamic> json) => Activity.fromJson(json);
  @override
  List<Activity> seed() => [];
}

class _Cloud implements WorkoutCloud {
  final records = <String, WorkoutData>{};
  final changes = StreamController<Map<String, WorkoutData>>.broadcast();
  bool offline = false;

  @override
  Stream<Map<String, WorkoutData>> watch() async* {
    yield Map.of(records);
    yield* changes.stream;
  }

  @override
  Future<WorkoutData> put(String id, String version, WorkoutData? value) async {
    if (offline) throw const SocketException('offline');
    final old = records[id];
    if (old != null && (old['rev'] as String).compareTo(version) >= 0) {
      return old;
    }
    final head = {'rev': version, 'item': value};
    records[id] = head;
    changes.add(Map.of(records));
    return head;
  }

  @override
  Future<WorkoutData?> read(String id, WorkoutData head) async =>
      head['item'] as WorkoutData?;
}

Future<void> _until(bool Function() complete) async {
  for (var i = 0; i < 200; i++) {
    if (complete()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Perubahan tidak selesai');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory dir;
  final run = Activity(
    id: '123',
    type: SportType.run,
    title: 'Lari',
    startTime: DateTime(2026, 12, 1),
    movingSeconds: 60,
    distanceMeters: 100,
    points: const [TrackPoint(-6, 106, 0, 0), TrackPoint(-6.001, 106, 60, 0)],
  );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('moveup-updates');
    messenger.setMockMethodCallHandler(channel, (_) async => dir.path);
  });
  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await dir.delete(recursive: true);
  });

  test('draf bertahan setelah dibuka ulang dan terpisah per akun', () async {
    await RecordingDraft.save('satu', run);
    expect(await RecordingDraft.load('dua'), isNull);
    await RecordingDraft.remove('satu', 'sesi-lain');
    expect((await RecordingDraft.load('satu'))!.toJson(), run.toJson());
    await RecordingDraft.remove('satu', run.id);
    expect(await RecordingDraft.load('satu'), isNull);
  });

  test(
    'migrasi, unduhan di HP lain, dan penghapusan offline setelah restart',
    () async {
      final cloud = _Cloud(),
          first = _Device('first'),
          other = _Device('other');
      addTearDown(() async {
        first.clear();
        other.clear();
        await cloud.changes.close();
      });
      await (await first.fileFor('uid'))
          .writeAsString(jsonEncode([run.toJson()]));
      await first.loadFor('uid', cloud: cloud);
      await _until(
        () => cloud.records.containsKey(run.id) && first.pendingCount == 0,
      );
      await other.loadFor('uid', cloud: cloud);
      await _until(() => other.items.isNotEmpty);
      expect(other.items.single.toJson(), run.toJson());

      cloud.offline = true;
      await first.remove(run.id);
      await _until(() => first.syncFailed);
      first.clear();
      cloud.offline = false;
      await first.loadFor('uid', cloud: cloud);
      await _until(() => other.items.isEmpty && first.pendingCount == 0);
      expect(cloud.records[run.id]!['item'], isNull);
      expect(first.items, isEmpty);
    },
  );

  test(
    'akun baru kosong dan contoh masih tersedia atas pilihan pengguna',
    () async {
      final goals = GoalStore.instance, reminders = ReminderStore.instance;
      addTearDown(() {
        goals.clear();
        reminders.clear();
      });
      await goals.loadFor('baru');
      await reminders.loadFor('baru');
      expect(goals.goals, isEmpty);
      expect(reminders.reminders, isEmpty);
      await goals.resetToSample();
      await reminders.resetToSample();
      expect(goals.goals, isNotEmpty);
      expect(reminders.reminders, isNotEmpty);
    },
  );

  testWidgets('target pertama mengikuti pilihan hari dan olahraga', (
    tester,
  ) async {
    final goals = GoalStore.instance, reminders = ReminderStore.instance;
    addTearDown(() {
      goals.clear();
      reminders.clear();
    });
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: FirstGoalScreen(
          onFinished: () async {
            finished = true;
          },
        ),
      ),
    );
    await tester.tap(find.text('Sepeda'));
    await tester.tap(find.text('Kam'));
    await tester.pump();
    await tester.tap(find.text('Mulai target · Sepeda 4 kali seminggu'));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
    expect(goals.goals.single.target, 4);
    expect(reminders.reminders.single.goalId, goals.goals.single.id);
    expect(reminders.reminders.single.days, [1, 3, 4, 5]);
    expect(reminders.reminders.single.sportType, SportType.ride);
  });

  testWidgets('lewati membuka beranda tanpa membuat jadwal', (tester) async {
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: FirstGoalScreen(
          onFinished: () async {
            finished = true;
          },
        ),
      ),
    );
    await tester.tap(find.text('Lewati'));
    await tester.pumpAndSettle();
    expect(finished, isTrue);
    expect(GoalStore.instance.goals, isEmpty);
    expect(ReminderStore.instance.reminders, isEmpty);
  });

  test('jadwal tetap di jam lokal pada pergantian DST dan melompati jam yang sudah lewat', () {
    zones.initializeTimeZones();
    final zone = tz.getLocation('America/New_York');
    final before = tz.TZDateTime(zone, 2026, 3, 2, 6);
    final next = WorkoutReminders.next(before, DateTime.monday, 6, 0);
    expect(next, tz.TZDateTime(zone, 2026, 3, 9, 6));
    expect(next.timeZoneOffset, isNot(before.timeZoneOffset));
    expect(WorkoutReminders.parse('workout:rusak'), isNull);
    expect(
      WorkoutReminders.parse(
        'workout:["a","r",1,6,0,"walk","Asia/Jakarta",true]',
      )?[1],
      'r',
    );
  });
}
