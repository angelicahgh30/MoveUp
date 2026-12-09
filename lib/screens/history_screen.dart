import 'package:flutter/material.dart';
import 'package:moveup/theme.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/screens/activity_detail_screen.dart';
import 'package:moveup/screens/add_activity_screen.dart';
import 'package:moveup/services/activity_store.dart';
import 'package:moveup/utils/format.dart';
import 'package:moveup/widgets.dart';
import 'package:moveup/widgets/activity_media.dart';
import 'package:moveup/widgets/like_button.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

enum _HistoryPeriod { all, lastWeek, thisMonth, custom }

class _HistoryScreenState extends State<HistoryScreen> {
  _HistoryPeriod _period = _HistoryPeriod.all;
  DateTimeRange? _customRange;

  DateTimeRange? get _dateRange {
    final now = DateTime.now();
    final today = DateUtils.dateOnly(now);
    return switch (_period) {
      _HistoryPeriod.all => null,
      _HistoryPeriod.lastWeek => DateTimeRange(
        start: DateUtils.addDaysToDate(today, -6),
        end: today,
      ),
      _HistoryPeriod.thisMonth => DateTimeRange(
        start: DateTime(today.year, today.month),
        end: DateUtils.addDaysToDate(DateTime(today.year, today.month + 1), -1),
      ),
      _HistoryPeriod.custom => _customRange,
    };
  }

  Future<void> _selectPeriod(_HistoryPeriod period) async {
    if (period == _HistoryPeriod.custom) {
      final now = DateTime.now();
      final selected = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: now,
        initialDateRange: _customRange,
        helpText: "Rentang tanggal aktivitas",
      );
      if (!mounted || selected == null) return;
      setState(() {
        _customRange = selected;
        _period = period;
      });
      return;
    }
    setState(() => _period = period);
  }
  // null berarti semua jenis olahraga
  SportType? _filter;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(_refreshSearch);
  }

  void _refreshSearch() => setState(() {});

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = ActivityStore.instance;
    final range = _dateRange;
    final end = range == null ? null : DateUtils.addDaysToDate(range.end, 1);
    final dateLabel = switch (_period) {
      _HistoryPeriod.all => "Semua tanggal",
      _HistoryPeriod.lastWeek => "7 hari terakhir",
      _HistoryPeriod.thisMonth => "Bulan ini",
      _HistoryPeriod.custom => "${formatDate(range!.start)} – ${formatDate(range.end)}",
    };

    return SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(20.0),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  "RIWAYAT",
                  style: AppTheme.display(30, letterSpacing: 1.5),
                ),
                PopupMenuButton<String>(
                  icon: Icon(
                    _filter == null
                        ? Icons.filter_alt_outlined
                        : Icons.filter_alt,
                  ),
                  tooltip: "Filter olahraga",
                  onSelected: (value) => setState(
                    () => _filter = value == 'all'
                        ? null
                        : SportType.fromName(value),
                  ),
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'all', child: Text("Semua")),
                    for (final type in SportType.available)
                      PopupMenuItem(value: type.name, child: Text(type.label)),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: "Cari aktivitas",
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: "Hapus pencarian",
                        onPressed: _search.clear,
                        icon: const Icon(Icons.clear),
                      ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: PopupMenuButton<_HistoryPeriod>(
              tooltip: "Filter tanggal",
              onSelected: _selectPeriod,
              itemBuilder: (_) => const [
                PopupMenuItem(value: _HistoryPeriod.all, child: Text("Semua tanggal")),
                PopupMenuItem(value: _HistoryPeriod.lastWeek, child: Text("7 hari terakhir")),
                PopupMenuItem(value: _HistoryPeriod.thisMonth, child: Text("Bulan ini")),
                PopupMenuItem(value: _HistoryPeriod.custom, child: Text("Pilih rentang tanggal")),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    const Icon(Icons.date_range_outlined, size: 20),
                    const SizedBox(width: 8),
                    Flexible(child: Text(dateLabel)),
                    const Icon(Icons.arrow_drop_down),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: store,
              builder: (context, _) {
                final matches = store.search(_search.text, sport: _filter);
                final activities = range == null
                    ? matches
                    : matches.where((activity) {
                        final start = activity.startTime;
                        return !start.isBefore(range.start) && start.isBefore(end!);
                      });
                if (activities.isEmpty) {
                  if (_search.text.trim().isNotEmpty || range != null) {
                    return EmptyStateWidget(
                      title: "Aktivitas tidak ditemukan",
                      message: "Coba kata kunci lain atau sesuaikan filter.",
                      icon: Icons.search_off,
                    );
                  }
                  // Kosong karena filter berbeda dengan kosong karena belum pernah mencatat
                  if (_filter != null) {
                    return EmptyStateWidget(
                      title: "Tidak ada ${_filter!.label.toLowerCase()}",
                      message: "Belum ada aktivitas dengan jenis ini.",
                      icon: Icons.filter_alt_off_outlined,
                    );
                  }
                  return EmptyStateWidget(
                    title: "Belum ada aktivitas",
                    message: "Aktivitas yang direkam atau dicatat manual akan muncul di sini.",
                    icon: Icons.history,
                    actionLabel: "Catat Manual",
                    onAction: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const AddActivityScreen(),
                      ),
                    ),
                  );
                }

                // Judul bulan disisipkan di antara aktivitas; ListView.builder supaya peta hanya dibuat saat terlihat
                final rows = <Object>[];
                String? lastMonth;
                for (final a in activities) {
                  final month =
                      "${monthNames[a.startTime.month - 1]} ${a.startTime.year}";
                  if (month != lastMonth) rows.add(month);
                  lastMonth = month;
                  rows.add(a);
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(AppSpacing.xl, 0, AppSpacing.xl, 100),
                  itemCount: rows.length,
                  itemBuilder: (context, i) => switch (rows[i]) {
                    final String month => Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                      child: Text(
                        month,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    final Activity a => _HistoryTile(
                      activity: a,
                      onEdit: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AddActivityScreen(activity: a),
                        ),
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ActivityDetailScreen(activity: a),
                        ),
                      ),
                    ),
                    _ => const SizedBox.shrink(),
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// Satu baris riwayat: thumbnail foto atau peta rute, judul, waktu, dan statistik utama
class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.activity,
    required this.onTap,
    required this.onEdit,
  });

  final Activity activity;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final a = activity;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final (paceLabel, paceValue) = paceOrSpeed(a);

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      padding: const EdgeInsets.all(AppSpacing.md),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ActivityThumbnail(activity: a),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(a.type.icon, size: 16, color: muted),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        formatRelativeDateTime(a.startTime),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                    if (a.photos.isNotEmpty) ...[
                      Icon(Icons.photo_outlined, size: 14, color: muted),
                      Text(
                        " ${a.photos.length}",
                        style: TextStyle(fontSize: 12, color: muted),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  a.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                Row(
                  children: [
                    _MiniStat("Jarak", "${formatKm(a.distanceMeters)} km"),
                    _MiniStat(paceLabel, paceValue),
                    _MiniStat("Waktu", formatDurationShort(a.movingSeconds)),
                    LikeButton(type: 'activity', id: a.id, compact: true),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: "Edit aktivitas",
            icon: const Icon(Icons.edit_outlined),
            onPressed: onEdit,
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTheme.display(18),
          ),
        ],
      ),
    );
  }
}
