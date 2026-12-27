import 'package:material_ui/material_ui.dart';
import '../core/models.dart';
import '../services/app_state.dart';
import 'sheets.dart';
import 'theme.dart';

class PlanPage extends StatefulWidget {
  const PlanPage({super.key, required this.go});
  final void Function(int) go;
  @override
  State<PlanPage> createState() => _PlanPageState();
}

class _PlanPageState extends State<PlanPage> {
  int week = 0;
  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), t = dayOf(DateTime.now()), mon = addDays(t, 1 - t.weekday + week * 7), days = [for (var i = 0; i < 7; i++) addDays(mon, i)];
    final done = a.acts.where((x) => !x.day.isBefore(mon) && x.day.isBefore(addDays(mon, 7))).toList(), plan = a.sessions.where((s) => days.contains(s.day)).toList();
    final real = done.fold(0.0, (s, x) => s + x.tss), todo = plan.where((s) => !s.done && !s.day.isBefore(t)).fold(0.0, (s, x) => s + x.tss);
    return ListView(padding: const EdgeInsets.fromLTRB(18, 10, 18, 28), children: [
      Row(children: [
        const Expanded(child: Text('Calendrier', style: T.h1)),
        FilledButton.icon(onPressed: () => sheet(context, NewSession(day: week == 0 ? t : mon.isBefore(t) ? t : mon)), icon: const Icon(Icons.add), label: const Text('Séance')),
      ]),
      const SizedBox(height: 14),
      Row(children: [
        IconButton(tooltip: 'Semaine précédente', onPressed: () => setState(() => week--), icon: const Icon(Icons.chevron_left)),
        Expanded(
            child: Column(children: [
          Text(week == 0 ? 'Cette semaine' : week == 1 ? 'Semaine prochaine' : week == -1 ? 'Semaine dernière' : 'Du ${days.first.day}/${days.first.month} au ${days.last.day}/${days.last.month}', style: T.h2),
          const SizedBox(height: 3),
          Text('${fr(real)} TSS faits${todo > 0 ? ' · ${fr(todo)} prévus' : ''}', style: T.small),
        ])),
        IconButton(tooltip: 'Semaine suivante', onPressed: () => setState(() => week++), icon: const Icon(Icons.chevron_right)),
      ]),
      const SizedBox(height: 10),
      for (final d in days)
        Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                  width: 48, height: 60, alignment: Alignment.center, margin: const EdgeInsets.only(right: 12),
                  decoration: BoxDecoration(color: d == t ? C.yellow : Colors.transparent, borderRadius: BorderRadius.circular(14)),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(shortWd(d), style: T.small.copyWith(color: d == t ? C.ink : C.mute)),
                    Text('${d.day}', style: T.num.copyWith(fontSize: 23, color: d == t ? C.ink : C.text)),
                  ])),
              Expanded(
                  child: Column(children: [
                for (final x in done.where((x) => x.day == d))
                  Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11), decoration: BoxDecoration(border: Border.all(color: C.line), borderRadius: BorderRadius.circular(18)),
                          child: Row(children: [
                            Icon(x.sport.icon, color: x.sport.color, size: 23),
                            const SizedBox(width: 12),
                            Expanded(child: Text(x.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.body)),
                            const SizedBox(width: 8),
                            Text('${fr(x.tss)} TSS', style: T.small),
                          ]))),
                for (final s in plan.where((s) => s.day == d && !(s.done && done.any((x) => x.day == d)))) Padding(padding: const EdgeInsets.only(bottom: 8), child: SessionCard(s)),
                if (!done.any((x) => x.day == d) && !plan.any((s) => s.day == d))
                  Container(height: 60, alignment: Alignment.centerLeft, child: Text(d.isBefore(t) ? 'Repos' : 'Libre', style: T.small)),
              ])),
            ])),
      if (week >= 0 && plan.isEmpty) TextButton.icon(onPressed: () => widget.go(1), icon: const Icon(Icons.forum_outlined), label: const Text('Demander une sortie au coach')),
    ]);
  }
}
