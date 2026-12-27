import 'package:material_ui/material_ui.dart';
import '../core/coach.dart';
import '../core/models.dart';
import '../core/scores.dart';
import '../services/app_state.dart';
import 'charts.dart';
import 'export.dart';
import 'theme.dart';

/// Check-in du jour : cinq curseurs, 15 secondes.
class CheckinForm extends StatefulWidget {
  const CheckinForm({super.key});
  @override
  State<CheckinForm> createState() => _CheckinFormState();
}

class _CheckinFormState extends State<CheckinForm> {
  late final Checkin k;
  final hr = TextEditingController(), note = TextEditingController();
  @override
  void initState() {
    super.initState();
    final t = AppScope.read(context).today;
    k = t == null ? Checkin(day: dayOf(DateTime.now())) : Checkin.fromJson(t.toJson());
    hr.text = k.restHr?.toString() ?? '';
    note.text = k.note;
  }

  @override
  void dispose() {
    hr.dispose();
    note.dispose();
    super.dispose();
  }

  Widget row(String t, List<String> words, int v, void Function(int) set) => Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Expanded(child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))), Text(words[v - 1], style: T.small.copyWith(color: C.text))]),
        const SizedBox(height: 8),
        Row(children: [
          for (var i = 1; i <= 5; i++)
            Expanded(
                child: Padding(
                    padding: EdgeInsets.only(right: i < 5 ? 6 : 0),
                    child: Semantics(
                        button: true, selected: v == i, label: '$t : ${words[i - 1]}', excludeSemantics: true,
                        child: InkWell(
                            borderRadius: BorderRadius.circular(12), onTap: () => setState(() => set(i)),
                            child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160), height: 46, alignment: Alignment.center,
                                decoration: BoxDecoration(color: v == i ? (i <= 2 ? C.red : i == 3 ? C.yellow : C.green) : C.high, borderRadius: BorderRadius.circular(12)),
                                child: Text('$i', style: T.num.copyWith(fontSize: 20, color: v == i ? C.ink : C.mute))))))),
        ]),
      ]));

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Comment tu te sens ?', style: T.h1),
        const SizedBox(height: 18),
        row('Jambes', const ['en coton', 'lourdes', 'normales', 'bonnes', 'de feu'], k.legs, (v) => k.legs = v),
        row('Sommeil', const ['très mauvais', 'court', 'correct', 'bon', 'excellent'], k.sleep, (v) => k.sleep = v),
        row('Calme', const ['très stressé', 'tendu', 'ça va', 'détendu', 'zen'], k.stress, (v) => k.stress = v),
        row('Envie', const ['aucune', 'faible', 'moyenne', 'forte', 'à fond'], k.mood, (v) => k.mood = v),
        const Text('Douleur', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Choice(values: const [0, 1, 2, 3], value: k.pain, label: (v) => const ['Aucune', 'Légère', 'Gênante', 'Forte'][v], color: (v) => v == 0 ? C.green : v == 1 ? C.yellow : C.red, onChanged: (v) => setState(() => k.pain = v)),
        const SizedBox(height: 16),
        TextField(controller: hr, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'FC de repos au réveil (facultatif)', suffixText: 'bpm')),
        const SizedBox(height: 12),
        TextField(controller: note, maxLines: 2, minLines: 1, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Un mot pour le coach (facultatif)')),
        const SizedBox(height: 18),
        FilledButton(
            onPressed: () {
              final v = int.tryParse(hr.text.trim());
              if (hr.text.trim().isNotEmpty && (v == null || v < 28 || v > 120)) return toast(context, 'La FC de repos doit être entre 28 et 120.');
              k
                ..restHr = v
                ..note = note.text.trim();
              AppScope.read(context).saveCheckin(k);
              Navigator.pop(context, true);
            },
            child: const Text('Enregistrer mon ressenti')),
      ]);
}

/// Détail d'un score : ce qui le compose et avec quel poids.
class ScoreDetail extends StatelessWidget {
  const ScoreDetail(this.title, this.s, this.help, {super.key});
  final String title, help;
  final Score s;
  @override
  Widget build(BuildContext context) {
    final tot = s.parts.fold(0.0, (a, p) => a + p.weight);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Borne(value: s.value, label: title, width: 84),
        const SizedBox(width: 18),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: T.h1), const SizedBox(height: 6), Text(s.missing ?? s.verdict, style: T.body)])),
      ]),
      const SizedBox(height: 20),
      for (final p in s.parts)
        Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(p.label, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
                Text('${p.value.round()}', style: T.num.copyWith(fontSize: 21)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(value: p.value / 100, minHeight: 8, color: scoreColor(p.value.round()), backgroundColor: C.high)),
              const SizedBox(height: 5),
              Text('${p.detail}  ·  compte pour ${(p.weight / tot * 100).round()} %', style: T.small),
            ])),
      Text(help, style: T.small),
    ]);
  }
}

/// Ajout manuel d'une séance.
class NewSession extends StatefulWidget {
  const NewSession({super.key, this.day});
  final DateTime? day;
  @override
  State<NewSession> createState() => _NewSessionState();
}

class _NewSessionState extends State<NewSession> {
  Sport sport = Sport.road;
  SessionKind kind = SessionKind.endurance;
  double min_ = 90;
  late DateTime day = widget.day ?? dayOf(DateTime.now());
  @override
  Widget build(BuildContext context) {
    final kinds = sport == Sport.walk ? [SessionKind.recovery, SessionKind.explore] : SessionKind.values.where((k) => k != SessionKind.rest).toList();
    if (!kinds.contains(kind)) kind = kinds.first;
    final t = dayOf(DateTime.now());
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Nouvelle séance', style: T.h1),
      const SizedBox(height: 16),
      Choice(values: Sport.values, value: sport, label: (s) => s.short, icon: (s) => s.icon, color: (s) => s.color, onChanged: (s) => setState(() => sport = s)),
      const SizedBox(height: 12),
      Choice(values: kinds, value: kind, label: (k) => k.label, onChanged: (k) => setState(() => kind = k)),
      const SizedBox(height: 12),
      Choice(values: [for (var i = 0; i < 14; i++) addDays(t, i)], value: day, label: (d) => d == t ? 'Aujourd’hui' : '${shortWd(d)} ${d.day}', onChanged: (d) => setState(() => day = d)),
      const SizedBox(height: 18),
      Row(children: [const Expanded(child: Text('Durée', style: T.body)), Text(dur(min_.round() * 60), style: T.h2)]),
      Slider(value: min_, min: 20, max: 300, divisions: 56, label: dur(min_.round() * 60), onChanged: (v) => setState(() => min_ = v)),
      const SizedBox(height: 10),
      FilledButton(
          onPressed: () {
            final app = AppScope.read(context);
            app.saveSession(makeSession(sport: sport, kind: kind, minutes: min_.round(), day: day, why: 'Séance ajoutée à la main.', ctx: app.coachContext()));
            Navigator.pop(context);
          },
          child: const Text('Ajouter au calendrier')),
    ]);
  }
}

Future<void> openSession(BuildContext context, Session s) => sheet(context, SessionDetail(s));

class SessionDetail extends StatelessWidget {
  const SessionDetail(this.s, {super.key});
  final Session s;
  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context), ftp = app.ftp, lt = app.athlete.lt;
    final route = app.routes.where((r) => r.id == s.routeId).firstOrNull;
    final bySec = <String, (WorkoutStep, int)>{};
    for (final x in s.steps) {
      final k = '${x.name.replaceAll(RegExp(r' \d+/\d+'), '')}/${x.seconds}';
      bySec.update(k, (v) => (v.$1, v.$2 + 1), ifAbsent: () => (x, 1));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        SportDot(s.sport, size: 50),
        const SizedBox(width: 14),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(s.title, style: T.h1), Text('${relDay(s.day)} · ${s.sport.label}', style: T.small)])),
      ]),
      const SizedBox(height: 16),
      if (s.kind != SessionKind.rest) ...[
        StatGrid([
          Stat('Durée', dur(s.minutes * 60)), Stat('Charge prévue', fr(s.tss), unit: 'TSS'),
          if (s.distanceKm != null) Stat(route == null ? 'Environ' : 'Parcours', fr(s.distanceKm!), unit: 'km'),
        ]),
        const SizedBox(height: 16),
        StepsGraph(s.steps),
        const SizedBox(height: 14),
        for (final (x, n) in bySec.values)
          Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(child: Text('${n > 1 ? '$n × ' : ''}${x.name.replaceAll(RegExp(r' \d+/\d+'), '')}, ${x.seconds % 60 == 0 ? '${x.seconds ~/ 60} min' : '${x.seconds} s'}', style: T.body)),
                Text(
                    s.sport.bike && ftp != null && x.ftpLo != null
                        ? '${(x.ftpLo! * ftp / 100).round()} à ${(x.ftpHi! * ftp / 100).round()} W'
                        : '${(x.hrLo * lt / 100).round()} à ${(x.hrHi * lt / 100).round()} bpm',
                    style: T.body.copyWith(color: C.mute)),
              ])),
      ],
      if (s.why.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4, bottom: 16), child: Text(s.why, style: T.body.copyWith(color: C.mute))),
      if (s.kind != SessionKind.rest) ...[
        FilledButton.icon(
            onPressed: () {
              Navigator.pop(context);
              app.openMap.value = (session: s, route: route);
            },
            icon: const Icon(Icons.map_outlined), label: Text(route == null ? 'Trouver un parcours' : 'Voir « ${route.name} »', overflow: TextOverflow.ellipsis)),
        const SizedBox(height: 10),
        OutlinedButton.icon(onPressed: () => exportSheet(context, route: route, session: s), icon: const Icon(Icons.ios_share), label: const Text('Exporter vers le compteur')),
        const SizedBox(height: 10),
      ],
      Row(children: [
        Expanded(
            child: TextButton(
                onPressed: () {
                  s.done = !s.done;
                  app.saveSession(s);
                  Navigator.pop(context);
                },
                child: Text(s.done ? 'Remettre à faire' : 'Marquer comme faite'))),
        Expanded(
            child: TextButton(
                onPressed: () {
                  s.day = addDays(s.day, 1);
                  app.saveSession(s);
                  Navigator.pop(context);
                  toast(context, 'Séance déplacée : ${relDay(s.day).toLowerCase()}.');
                },
                child: const Text('Décaler d’un jour'))),
        IconButton(
            tooltip: 'Supprimer la séance', color: C.red,
            onPressed: () {
              app.deleteSession(s);
              Navigator.pop(context);
            },
            icon: const Icon(Icons.delete_outline)),
      ]),
    ]);
  }
}

class SessionCard extends StatelessWidget {
  const SessionCard(this.s, {super.key, this.color = C.card});
  final Session s;
  final Color color;
  @override
  Widget build(BuildContext context) => Panel(
      color: color, pad: const EdgeInsets.all(15), onTap: () => openSession(context, s),
      child: Column(children: [
        Row(children: [
          SportDot(s.sport),
          const SizedBox(width: 13),
          Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.title, style: T.h2, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 3),
            Text(s.kind == SessionKind.rest ? 'Laisse le corps assimiler' : '${dur(s.minutes * 60)}${s.distanceKm == null ? '' : ' · ${fr(s.distanceKm!)} km'} · ${fr(s.tss)} TSS', style: T.small),
          ])),
          if (s.done) const Icon(Icons.check_circle, color: C.green, semanticLabel: 'Faite') else const Icon(Icons.chevron_right, color: C.mute),
        ]),
        if (s.steps.length > 3) ...[const SizedBox(height: 12), StepsGraph(s.steps, height: 40)],
      ]));
}
