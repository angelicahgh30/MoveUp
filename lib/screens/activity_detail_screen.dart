import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:moveup/theme.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/screens/add_activity_screen.dart';
import 'package:moveup/screens/goal_detail_screen.dart';
import 'package:moveup/services/activity_export.dart';
import 'package:moveup/services/activity_store.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:moveup/services/activity_post_service.dart';
import 'package:moveup/services/goal_store.dart';
import 'package:moveup/services/profile_service.dart';
import 'package:moveup/utils/format.dart';
import 'package:moveup/widgets/route_map.dart';
import 'package:moveup/widgets.dart';
import 'package:moveup/services/photo_store.dart';
import 'package:moveup/widgets/activity_media.dart';
import 'package:moveup/widgets/like_button.dart';

class ActivityDetailScreen extends StatelessWidget {
  const ActivityDetailScreen({super.key, required this.activity});

  final Activity activity;

  Future<void> _export(
    BuildContext context,
    Activity activity,
    ActivityExportFormat format,
  ) async {
    try {
      final data = utf8.encode(format.encode(activity));
      final name = 'moveup-${activity.startTime.millisecondsSinceEpoch}.${format.name}';
      if (Platform.isLinux) {
        final downloads = await getDownloadsDirectory();
        if (downloads == null) throw StateError('Folder unduhan tidak tersedia.');
        final directory = await downloads.create(recursive: true);
        final file = File('${directory.path}/${DateTime.now().microsecondsSinceEpoch}-$name');
        await file.writeAsBytes(data);
        if (context.mounted) showSuccessMessage(context, 'File disimpan di folder unduhan.');
        return;
      }

      final box = context.findRenderObject() as RenderBox?;
      final origin = box != null && box.hasSize
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(data, mimeType: format.mimeType)],
          fileNameOverrides: [name],
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (context.mounted) showErrorMessage(context, 'Gagal mengekspor aktivitas.');
    }
  }

  Future<void> _publish(BuildContext context, Activity activity) async {
    final profile = ProfileService.instance.profile;
    if (profile == null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: 'Posting ke Komunitas?',
      message:
          'Pengguna MoveUp yang terdaftar dapat melihat ringkasan dan '
          'deskripsi aktivitas ini, mengomentari, dan membagikan postingannya. '
          'Rute GPS dan foto tetap di perangkatmu.',
      confirmLabel: 'Posting',
      destructive: false,
      icon: Icons.publish_outlined,
    );
    if (!confirmed || !context.mounted) return;
    try {
      await ActivityPostService.publish(activity, profile);
      if (context.mounted) showSuccessMessage(context, 'Aktivitas diposting.');
    } catch (_) {
      if (context.mounted) {
        showErrorMessage(context, 'Gagal memposting aktivitas.');
      }
    }
  }

  Future<void> _confirmDelete(BuildContext context, Activity activity) async {
    final delete = await showConfirmDialog(
      context,
      title: "Hapus aktivitas?",
      message:
          "\"${activity.title}\" beserta rutenya akan dihapus permanen dan tidak bisa dikembalikan.",
      confirmLabel: "Hapus",
    );
    if (!delete || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await ActivityStore.instance.remove(activity.id);
    await PhotoStore.deleteAll(activity.photos);
    messenger.success("Aktivitas dihapus");
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    // Dibaca ulang dari store supaya hasil edit langsung tampil
    return ListenableBuilder(
      listenable: Listenable.merge([
        ActivityStore.instance,
        GoalStore.instance,
      ]),
      builder: (context, _) =>
          _build(context, ActivityStore.instance.byId(activity.id) ?? activity),
    );
  }

  Widget _build(BuildContext context, Activity activity) {
    final (paceLabel, paceValue) = paceOrSpeed(activity);
    final splits = activity.splits;
    final all = ActivityStore.instance.activities;
    // Target yang periode berjalannya ikut dihitung dari aktivitas ini
    final goals = [
      for (final g in GoalStore.instance.goals)
        if (g.progress(all).activities.any((a) => a.id == activity.id)) g,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(activity.type.label),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          PopupMenuButton<ActivityExportFormat>(
            tooltip: "Ekspor aktivitas",
            icon: const Icon(Icons.file_download_outlined),
            onSelected: (format) => _export(context, activity, format),
            itemBuilder: (_) => [
              const PopupMenuItem(
                value: ActivityExportFormat.csv,
                child: Text("Ekspor ringkasan CSV"),
              ),
              if (activity.hasRoute)
                const PopupMenuItem(
                  value: ActivityExportFormat.gpx,
                  child: Text("Ekspor rute GPX"),
                ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.publish_outlined),
            tooltip: 'Posting ke Komunitas',
            onPressed: () => _publish(context, activity),
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: "Edit",
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => AddActivityScreen(activity: activity),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: "Hapus",
            onPressed: () => _confirmDelete(context, activity),
          ),
        ],
      ),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${formatDate(activity.startTime)} · ${formatTime(activity.startTime)}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Text(activity.title, style: AppTheme.display(38)),
                Text(
                  ProfileService.instance.profile?.name ?? 'Pengguna',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns =
                        constraints.maxWidth < 280 ||
                            MediaQuery.textScalerOf(context).scale(16) > 24
                        ? 1
                        : 2;
                    final width =
                        (constraints.maxWidth - (columns - 1) * 10) / columns;
                    return Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        for (final stat in [
                          (
                            Icons.route_outlined,
                            'Jarak',
                            '${formatKm(activity.distanceMeters)} km',
                          ),
                          (
                            Icons.timer_outlined,
                            'Waktu bergerak',
                            formatDuration(activity.movingSeconds),
                          ),
                          (
                            Icons.speed_rounded,
                            '$paceLabel rata-rata',
                            paceValue,
                          ),
                          (
                            Icons.local_fire_department_outlined,
                            'Kalori',
                            '${activity.calories} kcal',
                          ),
                        ])
                          SizedBox(
                            width: width,
                            child: _DetailStat(
                              icon: stat.$1,
                              label: stat.$2,
                              value: stat.$3,
                            ),
                          ),
                      ],
                    );
                  },
                ),
                if (activity.points.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    child: SizedBox(
                      height: 300,
                      child: RouteMap(
                        points: activity.points,
                        interactive: true,
                      ),
                    ),
                  ),
                ],
                if (activity.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(activity.description),
                ],
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: LikeButton(type: 'activity', id: activity.id),
                ),
                if (activity.photos.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.card),
                    child: ActivityMedia(
                      activity: activity,
                      height: 240,
                      showMap: false,
                    ),
                  ),
                ],
                if (splits.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Divider(),
                  ),
                  Text("Split", style: AppTheme.display(22)),
                  const SizedBox(height: 12),
                  _SplitsTable(
                    splits: splits,
                    showsSpeed: activity.type.showsSpeed,
                  ),
                ],
                if (goals.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Divider(),
                  ),
                  Text("Target Terkait", style: AppTheme.display(22)),
                  const SizedBox(height: 8),
                  for (final goal in goals)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(goal.icon),
                      title: Text(goal.title),
                      subtitle: Text(
                        "${goal.period.label} · ${goal.targetLabel}",
                      ),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GoalDetailScreen(goalId: goal.id),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailStat extends StatelessWidget {
  const _DetailStat({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: scheme.primary, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(value, style: AppTheme.display(27)),
        ],
      ),
    );
  }
}

// Tabel pace per kilometer; batang lebih panjang berarti lebih cepat
class _SplitsTable extends StatelessWidget {
  const _SplitsTable({required this.splits, required this.showsSpeed});

  final List<KmSplit> splits;
  final bool showsSpeed;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final maxSpeed = splits
        .map((s) => s.speedKmh)
        .reduce((a, b) => a > b ? a : b);
    final headerStyle = TextStyle(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      fontSize: 12,
    );

    return Column(
      children: [
        Row(
          children: [
            SizedBox(width: 48, child: Text("Km", style: headerStyle)),
            SizedBox(
              width: 64,
              child: Text(showsSpeed ? "km/j" : "Pace", style: headerStyle),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final split in splits)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 48,
                  child: Text(
                    split.distanceMeters >= 1000
                        ? "${split.index}"
                        : formatKm(split.distanceMeters),
                  ),
                ),
                SizedBox(
                  width: 64,
                  child: Text(
                    showsSpeed
                        ? formatSpeed(split.speedKmh)
                        : formatPace(split.paceSecPerKm),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: maxSpeed == 0
                          ? 0
                          : (split.speedKmh / maxSpeed).clamp(0.05, 1.0),
                      child: Container(
                        height: 14,
                        decoration: BoxDecoration(
                          color: primary,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
