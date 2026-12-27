import 'package:material_ui/material_ui.dart';
import '../core/models.dart';
import '../services/app_state.dart';
import '../services/local_ai.dart';
import 'charts.dart';
import 'sheets.dart';
import 'theme.dart';

class CoachPage extends StatefulWidget {
  const CoachPage({super.key, required this.go});
  final void Function(int) go;
  @override
  State<CoachPage> createState() => _CoachPageState();
}

class _CoachPageState extends State<CoachPage> {
  final input = TextEditingController(), scroll = ScrollController();
  int seen = 0;

  @override
  void dispose() {
    input.dispose();
    scroll.dispose();
    super.dispose();
  }

  void send(String s) {
    final t = s.trim();
    if (t.isEmpty || AppScope.read(context).thinking) return;
    input.clear();
    AppScope.read(context).ask(t);
  }

  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), last = a.chat.lastOrNull, wait = a.thinking && (last == null || last.me), n = a.chat.length + (wait ? 1 : 0);
    if (n != seen) {
      seen = n;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (scroll.hasClients) scroll.animateTo(0, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });
    }
    final quick = a.chat.isEmpty
        ? const ['Que faire aujourd’hui ?', 'J’ai seulement 35 min', 'J’ai 2 h devant moi', 'Jambes lourdes, mal dormi', 'Envie de fractionné', 'Envie d’explorer en VTT', 'C’est quoi la FTP ?', 'Que manger en sortie longue ?']
        : (last != null && !last.me ? last.quick : const <String>[]);
    return SafeArea(
      child: Column(children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 8, 8),
            child: Row(children: [
              Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Coach', style: T.h1),
                ListenableBuilder(listenable: a.ai, builder: (_, _) => Text(a.ai.state == AiState.loading ? 'L’IA se réveille, quelques secondes…' : a.ai.usable ? 'IA locale, rien ne quitte ton téléphone' : 'Coach spécialisé, hors ligne', style: T.small, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ])),
              if (a.chat.isNotEmpty)
                IconButton(
                    tooltip: 'Effacer la conversation',
                    onPressed: () async {
                      if (await confirm(context, 'Effacer la conversation ?', 'Tes séances validées restent dans le calendrier.', 'Effacer')) a.resetChat();
                    },
                    icon: const Icon(Icons.restart_alt)),
            ])),
        Expanded(
          child: a.chat.isEmpty
              ? _Intro(a)
              : ListView.builder(
                  controller: scroll, reverse: true, padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), itemCount: n,
                  itemBuilder: (_, i) {
                    if (wait && i == 0) {
                      return const Align(alignment: Alignment.centerLeft, child: Padding(padding: EdgeInsets.all(14), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.6))));
                    }
                    return _Bubble(a.chat[a.chat.length - 1 - (i - (wait ? 1 : 0))], widget.go);
                  }),
        ),
        if (quick.isNotEmpty && !a.thinking)
          SizedBox(
              height: 52,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
                for (final q in quick) Padding(padding: const EdgeInsets.only(right: 8, bottom: 8), child: Pill(q, onTap: () => send(q)))
              ])),
        Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 10, 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                  child: TextField(
                      controller: input, minLines: 1, maxLines: 5, textCapitalization: TextCapitalization.sentences, onSubmitted: send, textInputAction: TextInputAction.send,
                      decoration: const InputDecoration(hintText: 'Jambes, sommeil, temps dispo, envie…'))),
              const SizedBox(width: 6),
              IconButton.filled(tooltip: 'Envoyer', onPressed: a.thinking ? null : () => send(input.text), iconSize: 24, padding: const EdgeInsets.all(14), icon: const Icon(Icons.arrow_upward)),
            ])),
      ]),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro(this.a);
  final AppState a;
  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), children: [
        Text('Dis-moi comment tu te sens et le temps que tu as. Je te propose la sortie la plus utile pour ton vélo, et je te dis pourquoi.', style: T.body.copyWith(fontSize: 17)),
        const SizedBox(height: 18),
        if (a.today == null)
          FilledButton.icon(
              onPressed: () async {
                final ok = await sheet<bool>(context, const CheckinForm());
                if (ok == true) a.ask('Je viens de faire mon check-in. Que me conseilles-tu aujourd’hui ?');
              },
              icon: const Icon(Icons.edit_note), label: const Text('Commencer par le check-in')),
        const SizedBox(height: 18),
        AiCard(a.ai),
        const SizedBox(height: 18),
        const Text('Le coach donne des conseils d’entraînement, pas un avis médical. En cas de douleur qui dure ou de malaise, consulte.', style: T.small),
      ]);
}

class _Bubble extends StatelessWidget {
  const _Bubble(this.m, this.go);
  final ChatMsg m;
  final void Function(int) go;
  @override
  Widget build(BuildContext context) {
    final a = AppScope.of(context), s = m.session;
    final route = a.routes.where((r) => r.id == (s?.routeId ?? m.routeId)).firstOrNull;
    return Align(
        alignment: m.me ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * (s == null ? .84 : .94)),
            child: Container(
                margin: const EdgeInsets.symmetric(vertical: 5), padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                    color: m.me ? C.high : C.card,
                    borderRadius: BorderRadius.only(topLeft: const Radius.circular(20), topRight: const Radius.circular(20), bottomLeft: Radius.circular(m.me ? 20 : 5), bottomRight: Radius.circular(m.me ? 5 : 20))),
                child: Column(crossAxisAlignment: s == null ? CrossAxisAlignment.start : CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                  if (m.text.isEmpty) const Align(alignment: Alignment.centerLeft, child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4))) else Text(m.text, style: T.body),
                  if (s != null) ...[
                    const SizedBox(height: 14),
                    Row(children: [
                      SportDot(s.sport),
                      const SizedBox(width: 12),
                      Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(s.title, style: T.h2),
                        Text('${relDay(s.day)}${s.kind == SessionKind.rest ? '' : ' · ${dur(s.minutes * 60)}${s.distanceKm == null ? '' : ' · ${fr(s.distanceKm!)} km'} · ${fr(s.tss)} TSS'}', style: T.small),
                      ])),
                    ]),
                    if (s.steps.isNotEmpty) ...[const SizedBox(height: 12), StepsGraph(s.steps, height: 52)],
                    const SizedBox(height: 14),
                    if (m.accepted)
                      Row(children: [
                        const Icon(Icons.check_circle, color: C.green),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('Dans ton calendrier', style: T.body)),
                        TextButton(onPressed: () => go(3), child: const Text('Voir')),
                      ])
                    else
                      FilledButton(
                          onPressed: () {
                            a.accept(m);
                            toast(context, 'Séance ajoutée : ${relDay(s.day).toLowerCase()}.');
                          },
                          child: const Text('Valider dans le calendrier')),
                    if (s.kind != SessionKind.rest)
                      TextButton.icon(onPressed: () => a.openMap.value = (session: s, route: route), icon: const Icon(Icons.map_outlined), label: Text(route == null ? 'Trouver un parcours' : 'Voir le parcours')),
                  ],
                ]))));
  }
}

/// Installation et état de l'IA locale.
class AiCard extends StatelessWidget {
  const AiCard(this.ai, {super.key, this.full = false});
  final LocalAi ai;

  /// Dans les réglages : montre aussi la suppression et l'état installé.
  final bool full;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: ai,
      builder: (_, _) {
        final s = ai.state;
        if (!full && (ai.usable || s == AiState.unsupported)) return const SizedBox();
        final (title, body) = switch (s) {
          AiState.unsupported => ('IA de conversation indisponible', '${ai.message ?? ''} Le coach spécialisé, lui, fonctionne normalement.'),
          AiState.absent => ('IA locale', ai.message ?? 'Une vraie conversation, entièrement dans ton téléphone : gratuite, sans compte, sans clé. Téléchargement unique de 2,6 Go, à faire en Wi-Fi.'),
          AiState.downloading => ('Téléchargement de l’IA, ${(ai.progress * 100).round()} %', 'Garde l’appli ouverte. Tu peux continuer à t’en servir.'),
          AiState.failed => ('L’IA n’a pas démarré', ai.message ?? ''),
          _ => ('IA locale installée', 'Elle répond sur ton téléphone, même en mode avion. Rien n’est envoyé.'),
        };
        return Panel(
            color: full ? C.high : C.card,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: T.h2),
              const SizedBox(height: 6),
              Text(body, style: T.body),
              if (s == AiState.absent) ...[const SizedBox(height: 14), FilledButton(onPressed: ai.download, child: const Text('Télécharger l’IA (2,6 Go)'))],
              if (s == AiState.downloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(value: ai.progress, minHeight: 7, borderRadius: BorderRadius.circular(4), backgroundColor: C.line),
                TextButton(onPressed: ai.cancel, child: const Text('Annuler')),
              ],
              if (full && (ai.usable || s == AiState.failed))
                TextButton(
                    onPressed: () async {
                      if (await confirm(context, 'Supprimer l’IA ?', 'Tu récupères 2,6 Go. Le coach spécialisé continue de fonctionner.', 'Supprimer')) await ai.remove();
                    },
                    child: const Text('Supprimer de ce téléphone')),
            ]));
      });
}
