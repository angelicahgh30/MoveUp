import 'package:flutter/material.dart';
import 'package:moveup/models/activity.dart';
import 'package:moveup/models/goal.dart';
import 'package:moveup/models/reminder.dart';
import 'package:moveup/services/goal_store.dart';
import 'package:moveup/services/reminder_store.dart';
import 'package:moveup/widgets.dart';

class FirstGoalScreen extends StatefulWidget {
  const FirstGoalScreen({super.key, required this.onFinished});
  final Future<void> Function() onFinished;

  @override
  State<FirstGoalScreen> createState() => _FirstGoalScreenState();
}

class _FirstGoalScreenState extends State<FirstGoalScreen> {
  static const goalId = 'target-pertama';
  static const reminderId = 'pengingat-pertama';
  SportType _sport = SportType.walk;
  final _days = <int>{1, 3, 5};
  TimeOfDay _time = const TimeOfDay(hour: 6, minute: 0);
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final saved = ReminderStore.instance.byId(reminderId);
    if (saved != null) {
      _sport = saved.sportType;
      _time = saved.time;
      _days
        ..clear()
        ..addAll(saved.days);
    }
  }

  Future<void> _finish({bool skip = false}) async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (!skip) {
        final title = '${_sport.label} ${_days.length} kali seminggu';
        await GoalStore.instance.add(
          Goal(
            id: goalId,
            title: title,
            sportTypeId: _sport.id,
            metric: GoalMetric.sessions,
            period: GoalPeriod.weekly,
            target: _days.length.toDouble(),
            createdAt:
                GoalStore.instance.byId(goalId)?.createdAt ?? DateTime.now(),
          ),
        );
        if (!mounted) return;
        await ReminderStore.instance.add(
          Reminder(
            id: reminderId,
            title: _sport.label,
            sportTypeId: _sport.id,
            days: _days.toList()..sort(),
            hour: _time.hour,
            minute: _time.minute,
            goalId: goalId,
          ),
        );
      } else if (GoalStore.instance.byId(goalId) != null) {
        await ReminderStore.instance.remove(reminderId);
        await GoalStore.instance.remove(goalId);
      }
      if (mounted) await widget.onFinished();
    } catch (_) {
      if (mounted) {
        showErrorMessage(context, 'Pilihan belum selesai disimpan. Coba lagi.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Target pertama'),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => _finish(skip: true),
          child: const Text('Lewati'),
        ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Pilih latihan mingguanmu',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          children: [
            for (final sport in SportType.available)
              ChoiceChip(
                label: Text(sport.label),
                avatar: Icon(sport.icon, size: 18),
                selected: sport == _sport,
                onSelected: _saving
                    ? null
                    : (_) => setState(() => _sport = sport),
              ),
          ],
        ),
        const SizedBox(height: 20),
        const Text('Hari latihan'),
        Wrap(
          spacing: 6,
          children: [
            for (var d = 1; d <= 7; d++)
              FilterChip(
                label: Text(dayShortNames[d - 1]),
                selected: _days.contains(d),
                onSelected: _saving
                    ? null
                    : (on) =>
                          setState(() => on ? _days.add(d) : _days.remove(d)),
              ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.alarm),
          title: const Text('Jam pengingat'),
          trailing: Text(_time.format(context)),
          onTap: _saving
              ? null
              : () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: _time,
                  );
                  if (mounted && picked != null) setState(() => _time = picked);
                },
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _saving || _days.isEmpty ? null : _finish,
          child: Text(
            _saving
                ? 'Menyimpan…'
                : _days.isEmpty
                ? 'Pilih hari latihan'
                : 'Mulai target · ${_sport.label} ${_days.length} kali seminggu',
          ),
        ),
      ],
    ),
  );
}
