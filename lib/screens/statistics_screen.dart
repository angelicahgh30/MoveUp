import 'package:flutter/material.dart';
import 'package:moveup/theme.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/screens/activity_detail_screen.dart';
import 'package:moveup/services/activity_store.dart';
import 'package:moveup/utils/format.dart';
import 'package:moveup/widgets.dart';

class StatisticsScreen extends StatefulWidget {
  const StatisticsScreen({super.key});

  @override
  State<StatisticsScreen> createState() => _StatisticsScreenState();
}

class _StatisticsScreenState extends State<StatisticsScreen> {
  bool _monthly = false;
  int _periodOffset = 0;
  // null berarti semua jenis olahraga
  SportType? _sport;

  bool _matches(Activity a) => _sport == null || a.type == _sport;

  @override
  Widget build(BuildContext context) {
    final store = ActivityStore.instance;

    return SafeArea(
      child: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final now = DateTime.now();
          final DateTime from;
          final DateTime to;
          final List<String> labels;
          final int todayIndex;
          if (_monthly) {
            from = DateTime(now.year, now.month + _periodOffset);
            to = DateTime(from.year, from.month + 1);
            final days = DateUtils.getDaysInMonth(from.year, from.month);
            labels = [
              for (var d = 1; d <= days; d++) d == 1 || d % 5 == 0 ? "$d" : "",
            ];
            todayIndex = _periodOffset == 0 ? now.day - 1 : -1;
          } else {
            from = DateTime(
              now.year,
              now.month,
              now.day - now.weekday + 1 + _periodOffset * 7,
            );
            to = DateTime(from.year, from.month, from.day + 7);
            labels = dayInitials;
            todayIndex = _periodOffset == 0 ? now.weekday - 1 : -1;
          }
          final lastDay = DateTime(to.year, to.month, to.day - 1);
          final periodLabel = _monthly
              ? "${monthNames[from.month - 1]} ${from.year}"
              : "${formatDate(from)} – ${formatDate(lastDay)}";

          final period = store.between(from, to).where(_matches).toList();
          final previousStart = _monthly
              ? DateTime(from.year, from.month - 1)
              : DateUtils.addDaysToDate(from, -7);
          final previousEnd = _periodOffset == 0
              ? _previousCutoff(from, previousStart, now)
              : from;
          final previous = store.between(previousStart, previousEnd).where(_matches);
          var previousCount = 0;
          var previousMeters = 0.0;
          var previousSeconds = 0;
          for (final activity in previous) {
            previousCount++;
            previousMeters += activity.distanceMeters;
            previousSeconds += activity.movingSeconds;
          }
          final distance = List<double>.filled(labels.length, 0);
          final calories = List<double>.filled(labels.length, 0);
          var meters = 0.0;
          var seconds = 0;
          for (final a in period) {
            final localStart = a.startTime.toLocal();
            final i = _monthly ? localStart.day - 1 : localStart.weekday - 1;
            distance[i] += a.km;
            calories[i] += a.calories;
            meters += a.distanceMeters;
            seconds += a.movingSeconds;
          }

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(AppSpacing.xl, AppSpacing.lg, AppSpacing.xl, 100),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ScreenHeader(title: "STATISTIK"),
                const SizedBox(height: 20),
                _buildToggle(context),
                Row(
                  children: [
                    IconButton(
                      tooltip: _monthly ? "Bulan sebelumnya" : "Minggu sebelumnya",
                      onPressed: () => setState(() => _periodOffset--),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(periodLabel, textAlign: TextAlign.center),
                    ),
                    IconButton(
                      tooltip: _monthly ? "Bulan berikutnya" : "Minggu berikutnya",
                      onPressed: _periodOffset < 0
                          ? () => setState(() => _periodOffset++)
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildSportFilter(),
                const SizedBox(height: 20),
                Row(
                  children: [
                    _buildStatItem(Icons.local_fire_department_outlined, "Sesi", "${period.length}"),
                    const SizedBox(width: AppSpacing.md),
                    _buildStatItem(Icons.timer_outlined, "Durasi", formatDurationShort(seconds)),
                    const SizedBox(width: AppSpacing.md),
                    _buildStatItem(Icons.straighten, "Km", formatKm(meters, decimals: 1)),
                  ],
                ),
                const SizedBox(height: 20),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _monthly ? "Dibanding bulan sebelumnya" : "Dibanding minggu sebelumnya",
                        style: AppTheme.display(20),
                      ),
                      Text(
                        _periodOffset == 0
                            ? "Dibandingkan hingga hari yang setara."
                            : "Dibandingkan dengan periode penuh.",
                      ),
                      const SizedBox(height: 8),
                      Text("Sesi  ${_change(period.length - previousCount, (n) => n.toString())}"),
                      Text("Durasi  ${_change(seconds - previousSeconds, (n) => n < 0 ? "-${formatDurationShort(-n)}" : formatDurationShort(n))}"),
                      Text("Jarak  ${_change(meters - previousMeters, (n) => '${formatKm(n)} km')}"),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                _buildChartCard("Jarak", "km", distance, labels, todayIndex),
                const SizedBox(height: AppSpacing.lg),
                _buildChartCard("Kalori Terbakar", "kkal", calories, labels, todayIndex),
                const SizedBox(height: 28),
                Text("Rekor Pribadi", style: AppTheme.display(24)),
                const SizedBox(height: 12),
                ..._buildRecords(store.activities.where(_matches).toList()),
              ],
            ),
          );
        },
      ),
    );
  }

  DateTime _previousCutoff(DateTime from, DateTime previousStart, DateTime now) {
    final elapsedDays = _monthly ? now.day : now.weekday;
    final cutoff = DateUtils.addDaysToDate(previousStart, elapsedDays);
    return cutoff.isBefore(from) ? cutoff : from;
  }

  String _change<T extends num>(T delta, String Function(T) format) {
    if (delta == 0) return "Sama";
    final amount = format(delta);
    return delta > 0 ? "+$amount" : amount;
  }

  Widget _buildToggle(BuildContext context) {
    Widget option(String label, bool monthly) {
      final selected = _monthly == monthly;
      return Expanded(
        child: GestureDetector(
          onTap: selected
              ? null
              : () => setState(() {
                    _monthly = monthly;
                    _periodOffset = 0;
                  }),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(vertical: 12),
            decoration: BoxDecoration(
              color: selected ? Theme.of(context).colorScheme.onSurface : Colors.transparent,
              borderRadius: BorderRadius.circular(30),
            ),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? Theme.of(context).colorScheme.surface : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: Theme.of(context).colorScheme.outline),
      ),
      child: Row(children: [option("Mingguan", false), option("Bulanan", true)]),
    );
  }

  Widget _buildSportFilter() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          ChoiceChip(
            label: const Text("Semua"),
            selected: _sport == null,
            onSelected: (_) => setState(() => _sport = null),
          ),
          for (final type in SportType.available) ...[
            const SizedBox(width: 8),
            ChoiceChip(
              avatar: Icon(type.icon, size: 18),
              label: Text(type.label),
              selected: _sport == type,
              onSelected: (_) => setState(() => _sport = type),
            ),
          ],
        ],
      ),
    );
  }

  // Rekor dihitung terpisah per olahraga supaya bersepeda tidak mengalahkan lari
  List<Widget> _buildRecords(List<Activity> activities) {
    final cards = [
      for (final type in SportType.values)
        if (activities.any((a) => a.type == type))
          _buildSportRecords(type, activities.where((a) => a.type == type).toList()),
    ];
    if (cards.isEmpty) {
      return [Text("Rekor muncul setelah Anda menyimpan aktivitas.", style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant))];
    }
    return cards;
  }

  Widget _buildSportRecords(SportType type, List<Activity> list) {
    final longest = list.reduce((a, b) => a.distanceMeters >= b.distanceMeters ? a : b);
    final longestTime = list.reduce((a, b) => a.movingSeconds >= b.movingSeconds ? a : b);
    // Rekor pace dan kecepatan memerlukan minimal 1 km dan durasi positif.
    final eligible = list
        .where((a) => a.km >= 1 && a.speedKmh.isFinite && a.speedKmh > 0)
        .toList();
    final fastest = eligible.isEmpty ? null : eligible.reduce((a, b) => a.speedKmh >= b.speedKmh ? a : b);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                IconBadge(icon: type.icon, size: 18),
                const SizedBox(width: 12),
                Text(type.label, style: AppTheme.display(20)),
              ],
            ),
          ),
          _recordTile(Icons.straighten, "Jarak terjauh", "${formatKm(longest.distanceMeters)} km", longest),
          _recordTile(Icons.timer_outlined, "Durasi terlama", formatDuration(longestTime.movingSeconds), longestTime),
          if (fastest != null)
            type.showsSpeed
                ? _recordTile(Icons.bolt, "Kecepatan rata-rata tertinggi", "${formatSpeed(fastest.speedKmh)} km/j", fastest)
                : _recordTile(Icons.bolt, "Pace tercepat", "${formatPace(fastest.paceSecPerKm)} /km", fastest),
        ],
      ),
    );
  }

  Widget _recordTile(IconData icon, String label, String value, Activity from) {
    return ListTile(
      leading: Icon(icon, color: Theme.of(context).colorScheme.onSurfaceVariant),
      title: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text("${from.title} · ${formatDate(from.startTime)}", style: const TextStyle(fontSize: 12)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(value, style: AppTheme.display(20, color: AppTheme.accent)),
          const SizedBox(width: 4),
          const Icon(Icons.chevron_right),
        ],
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ActivityDetailScreen(activity: from),
        ),
      ),
    );
  }

  Widget _buildStatItem(IconData icon, String label, String val) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: AppTheme.accent),
              const SizedBox(height: AppSpacing.sm),
              FittedBox(child: Text(val, style: AppTheme.display(28))),
              Text(label, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChartCard(String title, String unit, List<double> values, List<String> labels, int todayIndex) {
    final total = values.fold<double>(0, (sum, v) => sum + v);
    final totalLabel = unit == "km" ? total.toStringAsFixed(1).replaceAll('.', ',') : total.round().toString();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.lg, AppSpacing.lg, AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text(title, style: AppTheme.display(20))),
              Text(totalLabel, style: AppTheme.display(20, color: AppTheme.accent)),
              const SizedBox(width: 4),
              Text(unit, style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          SimpleBarChart(values: values, labels: labels, highlightIndex: todayIndex),
        ],
      ),
    );
  }
}
