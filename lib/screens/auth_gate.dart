import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:moveup/models/user_profile.dart';
import 'package:moveup/screens/complete_profile_screen.dart';
import 'package:moveup/screens/main_screen.dart';
import 'package:moveup/screens/first_goal_screen.dart';
import 'package:moveup/services/workout_cloud.dart';
import 'package:moveup/services/workout_reminders.dart';
import 'package:moveup/screens/splash_screen.dart';
import 'package:moveup/screens/verify_email_screen.dart';
import 'package:moveup/services/activity_store.dart';
import 'package:moveup/services/auth_service.dart';
import 'package:moveup/services/goal_store.dart';
import 'package:moveup/services/profile_service.dart';
import 'package:moveup/services/reminder_store.dart';
import 'package:moveup/widgets/social_notification_listener.dart';

// Halaman dasar aplikasi: memilih layar sesuai status login
// belum masuk → Splash, belum verifikasi → Verifikasi Email, belum ada profil → Lengkapi Profil, selain itu → Beranda
class AuthGate extends StatefulWidget {
  const AuthGate({super.key});

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  late final _users = AuthService.userChanges;
  Future<UserProfile?>? _profileFuture;
  String? _loadedUid;
  bool _clearedSignedOutSchedules = false;

  Future<UserProfile?> _loadFor(User user) {
    if (_loadedUid != user.uid || _profileFuture == null) {
      _loadedUid = user.uid;
      _profileFuture = ProfileService.instance.load(user.uid);
    }
    return _profileFuture!;
  }

  void _retry() => setState(() => _profileFuture = null);

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: _users,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) return const _Loading();
        final user = snapshot.data;
        if (user == null) {
          if (!_clearedSignedOutSchedules) {
            _clearedSignedOutSchedules = true;
            WorkoutReminders.refresh(null, []);
          }
          _loadedUid = null;
          _profileFuture = null;
          return const SplashScreen();
        }
        _clearedSignedOutSchedules = false;
        // currentUser dibaca ulang karena reload() memperbarui status verifikasi
        if (!(AuthService.currentUser?.emailVerified ?? user.emailVerified)) {
          return VerifyEmailScreen(onVerified: () => setState(() {}));
        }
        return ListenableBuilder(
          listenable: ProfileService.instance,
          builder: (context, _) => FutureBuilder<UserProfile?>(
            future: _loadFor(user),
            builder: (context, profileSnap) {
              if (profileSnap.connectionState != ConnectionState.done) return const _Loading();
              if (profileSnap.hasError) return _LoadError(onRetry: _retry);
              // Profil dari service lebih baru kalau baru saja disimpan lewat Lengkapi Profil
              final profile = ProfileService.instance.profile;
              if (profile?.uid != user.uid) return CompleteProfileScreen(key: ValueKey(user.uid));
              return _RegisteredHome(key: ValueKey(user.uid), uid: user.uid);
            },
          ),
        );
      },
    );
  }
}

class _RegisteredHome extends StatefulWidget {
  const _RegisteredHome({super.key, required this.uid});
  final String uid;

  @override
  State<_RegisteredHome> createState() => _RegisteredHomeState();
}

class _RegisteredHomeState extends State<_RegisteredHome> with WidgetsBindingObserver {
  late Future<void> _loaded;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loaded = _load();
  }

  Future<void> _load() async {
    final uid = widget.uid;
    await Future.wait([
      ActivityStore.instance.loadFor(uid, cloud: FirestoreWorkouts(uid, 'activities')),
      GoalStore.instance.loadFor(uid, cloud: FirestoreWorkouts(uid, 'goals')),
      ReminderStore.instance.loadFor(uid, cloud: FirestoreWorkouts(uid, 'reminders')),
    ]);
    if (!mounted) return;
    ReminderStore.instance.addListener(_refresh);
    _refresh();
  }

  void _refresh() {
    if (ReminderStore.instance.owner == widget.uid) {
      WorkoutReminders.refresh(widget.uid, ReminderStore.instance.reminders);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    ReminderStore.instance.removeListener(_refresh);
    // Token dicabut atau akun diganti di luar tombol Keluar.
    if (AuthService.currentUser?.uid != widget.uid) {
      final uid = widget.uid;
      Future.microtask(() {
        if (ActivityStore.instance.owner == uid) ActivityStore.instance.clear();
        if (GoalStore.instance.owner == uid) GoalStore.instance.clear();
        if (ReminderStore.instance.owner == uid) ReminderStore.instance.clear();
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _loaded,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) return const _Loading();
      if (snapshot.hasError) {
        return _LoadError(onRetry: () => setState(() => _loaded = _load()), message: 'Data latihan gagal dibuka.');
      }
      if (ProfileService.instance.firstGoalPending) {
        return FirstGoalScreen(onFinished: () => ProfileService.instance.finishFirstGoal(widget.uid));
      }
      return SocialNotificationListener(uid: widget.uid, child: MainScreen(uid: widget.uid));
    },
  );
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(body: Center(child: CircularProgressIndicator()));
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry, this.message = 'Gagal memuat profil. Periksa koneksi internet Anda.'});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 48),
              const SizedBox(height: 16),
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: onRetry, child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 24),
                child: Text("Coba Lagi"),
              )),
              TextButton(onPressed: AuthService.signOut, child: const Text("Keluar")),
            ],
          ),
        ),
      ),
    );
  }
}
