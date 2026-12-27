import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:ventoux_ride/core/coach.dart';
import 'package:ventoux_ride/core/knowledge.dart';
import 'package:ventoux_ride/core/models.dart';
import 'package:ventoux_ride/core/scores.dart';
import 'package:ventoux_ride/services/local_ai.dart';

/// Fait réellement répondre le modèle local, avec les consignes de l'appli.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('réponses', (t) async {
    final ai = LocalAi(), now = DateTime.now();
    CoachContext ctx(int r, Checkin? k) => CoachContext(
        readiness: Score(r, []), recovery: Score(r - 8, []), progress: Score(71, []), load: DayLoad(now, 0, 0, 52, 65, -13, 47), athlete: Athlete(weight: 72), ftp: 238, now: now, checkin: k,
        weather: const Weather(temp: 6, wind: 14, rainProb: 20, code: 3),
        recent: [Activity(id: 'a', name: 'x', sport: Sport.road, start: now.subtract(const Duration(days: 1)), distance: 61500, moving: 9180, tss: 130)]);
    await t.runAsync(() async {
      for (final (q, r) in [
        ("J'ai seulement 35 min aujourd'hui", 62), ('Je veux faire du VO2 max mais jambes lourdes et mal dormi', 41), ("J'ai 1h30 et je suis en pleine forme", 84),
        ("C'est quoi la FTP ?", 70), ('Que manger pour une sortie de 4 heures ?', 70), ('Pourquoi je dois rouler lentement ?', 70), ("J'ai mal au genou depuis hier", 60), ('Quel est le record du monde de l’heure ?', 70),
      ]) {
        final c = ctx(r, Checkin(day: now, legs: r < 50 ? 2 : 4)), w = parseWish(q), f = findNotes(q), d = isNote(q, w, f) ? null : localCoach(c, w);
        if (w.pain > 0) {
          // ignore: avoid_print
          print('### $q\n[sans IA] ${d!.text}\n');
          continue;
        }
        final sw = Stopwatch()..start();
        var out = '';
        await for (final s in ai.answer(aiPrompt(c, decision: d, facts: [for (final n in f) '${n.title} : ${n.text}']), [(true, q)])) {
          out = cleanAi(s);
        }
        // ignore: avoid_print
        print('### $q\n[${d?.session?.title} ${d?.session?.minutes}] (${sw.elapsed.inSeconds} s)\n$out\n');
        expect(out.length, greaterThan(12));
      }
    });
  }, timeout: const Timeout(Duration(minutes: 24)));
}
