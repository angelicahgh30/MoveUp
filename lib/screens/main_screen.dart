import 'package:flutter/material.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/screens/save_activity_screen.dart';
import 'package:moveup/services/activity_store.dart';
import 'package:moveup/services/recording_draft.dart';
import 'package:moveup/services/reminder_store.dart';
import 'package:moveup/services/social_notifications.dart';
import 'package:moveup/services/workout_reminders.dart';
import 'package:moveup/utils/format.dart';
import 'package:moveup/widgets.dart';
import 'package:moveup/theme.dart';
import 'package:moveup/screens/dashboard_screen.dart';
import 'package:moveup/screens/gps_tracking_screen.dart';
import 'package:moveup/screens/history_screen.dart';
import 'package:moveup/screens/statistics_screen.dart';
import 'package:moveup/screens/profile_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key, required this.uid});
  final String uid;

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _currentIndex = 0;
  bool _opening = false;

  @override
  void initState() {
    super.initState();
    SocialNotifications.workoutTap.addListener(_onReminder);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_onReminder()) _openRecorder(recoverOnly: true);
    });
  }

  @override
  void dispose() {
    SocialNotifications.workoutTap.removeListener(_onReminder);
    super.dispose();
  }

  bool _onReminder() {
    final payload = SocialNotifications.workoutTap.value;
    if (payload == null || _opening) return false;
    SocialNotifications.workoutTap.value = null;
    final fields = WorkoutReminders.parse(payload);
    if (fields == null || fields[0] != widget.uid) return false;
    final reminder = ReminderStore.instance.byId(fields[1] as String);
    if (reminder == null || !reminder.enabled) return false;
    _openRecorder(sport: reminder.sportType);
    return true;
  }

  final List<Widget> _screens = const [
    DashboardScreen(),
    HistoryScreen(),
    SizedBox(), // Slot tombol Rekam di tengah, dibuka sebagai halaman terpisah
    StatisticsScreen(),
    ProfileScreen(),
  ];

  Future<void> _openRecorder({bool recoverOnly = false, SportType sport = SportType.run}) async {
    if (_opening) return;
    _opening = true;
    var opened = false;
    try {
      final uid = widget.uid;
      var draft = await RecordingDraft.load(uid);
      if (!mounted) return;
      if (draft != null && ActivityStore.instance.byId(draft.id) != null) {
        await RecordingDraft.remove(uid, draft.id);
        draft = null;
      }
      if (!mounted || (draft == null && recoverOnly)) return;
      Widget screen;
      if (draft != null) {
        final choice = await showDialog<String>(
          context: context, builder: (context) => AlertDialog(
            title: const Text('Latihan belum disimpan'),
            content: Text('${draft!.type.label} · ${formatKm(draft.distanceMeters)} km · ${formatDuration(draft.movingSeconds)}'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Nanti')),
              TextButton(onPressed: () => Navigator.pop(context, 'save'), child: const Text('Simpan sampai titik terakhir')),
              FilledButton(onPressed: () => Navigator.pop(context, 'resume'), child: const Text('Lanjutkan latihan')),
            ],
          ),
        );
        if (!mounted || choice == null) return;
        screen = choice == 'save' ? SaveActivityScreen(uid: uid, draft: draft)
            : GpsTrackingScreen(uid: uid, recovered: draft);
      } else {
        screen = GpsTrackingScreen(uid: uid, initialType: sport);
      }
      opened = true;
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
    } catch (_) {
      if (mounted) showErrorMessage(context, 'Rekaman terakhir gagal dibuka. Coba lagi.');
    } finally {
      _opening = false;
      if (opened) SocialNotifications.workoutTap.value = null;
      if (mounted && !opened) _onReminder();
    }
  }

  void _select(int index) {
    if (index == 2) {
      _openRecorder();
    } else {
      setState(() => _currentIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (_currentIndex != 0)
            ColoredBox(
              color: theme.canvasColor,
              child: Image.asset(
                'assets/sports/training.jpg',
                fit: BoxFit.cover,
                opacity: const AlwaysStoppedAnimation(0.16),
                excludeFromSemantics: true,
              ),
            ),
          IndexedStack(index: _currentIndex, children: _screens),
        ],
      ),
      floatingActionButton: Container(
        width: 66,
        height: 66,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: AppTheme.accentGradient,
          boxShadow: AppTheme.softShadow(AppTheme.accent, alpha: 0.45),
        ),
        child: RawMaterialButton(
          shape: const CircleBorder(),
          onPressed: _openRecorder,
          child: const Tooltip(
            message: "Rekam aktivitas",
            child: Icon(Icons.play_arrow_rounded, size: 36, color: Colors.white),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      bottomNavigationBar: BottomAppBar(
        // Sedikit tembus pandang supaya gradasi latar tetap terasa di balik navigasi
        color: theme.colorScheme.surface.withValues(alpha: 0.94),
        surfaceTintColor: Colors.transparent,
        elevation: 12,
        shadowColor: Colors.black.withValues(alpha: 0.2),
        shape: const CircularNotchedRectangle(),
        notchMargin: 8,
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Row(
          children: [
            _NavItem(
              icon: Icons.home_outlined,
              activeIcon: Icons.home_rounded,
              label: "Beranda",
              selected: _currentIndex == 0,
              onTap: () => _select(0),
            ),
            _NavItem(
              icon: Icons.access_time,
              activeIcon: Icons.access_time_filled,
              label: "Riwayat",
              selected: _currentIndex == 1,
              onTap: () => _select(1),
            ),
            // Ruang kosong untuk tombol Rekam yang menempel di tengah
            const Expanded(child: SizedBox()),
            _NavItem(
              icon: Icons.bar_chart_outlined,
              activeIcon: Icons.bar_chart_rounded,
              label: "Statistik",
              selected: _currentIndex == 3,
              onTap: () => _select(3),
            ),
            _NavItem(
              icon: Icons.person_outline,
              activeIcon: Icons.person,
              label: "Profil",
              selected: _currentIndex == 4,
              onTap: () => _select(4),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;

    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkResponse(
          onTap: onTap,
          radius: 32,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                decoration: BoxDecoration(
                  color: selected ? scheme.primary.withValues(alpha: 0.12) : Colors.transparent,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Icon(selected ? activeIcon : icon, color: color, size: 24),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: TextStyle(fontSize: 11, color: color, fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
