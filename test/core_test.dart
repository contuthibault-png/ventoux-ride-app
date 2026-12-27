import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventoux_ride/core/analytics.dart';
import 'package:ventoux_ride/core/coach.dart';
import 'package:ventoux_ride/core/dedupe.dart';
import 'package:ventoux_ride/core/files.dart';
import 'package:ventoux_ride/core/fit.dart';
import 'package:ventoux_ride/core/geo.dart';
import 'package:ventoux_ride/core/knowledge.dart';
import 'package:ventoux_ride/core/metrics.dart';
import 'package:ventoux_ride/core/models.dart';
import 'package:ventoux_ride/core/routing.dart';
import 'package:ventoux_ride/core/scores.dart';
import 'package:ventoux_ride/services/strava.dart';

final ath = Athlete(weight: 70, hrMax: 190, hrRest: 50, lthr: 170);

List<Pt> ride({int secs = 3600, int? power, int? hr, double v = 8, double grade = 0}) => [
      for (var i = 0; i <= secs; i++)
        Pt(t: i, lat: 44.0 + i * v / 111320, lon: 5.0, ele: 100 + i * v * grade / 100, power: power, hr: hr, speed: v, dist: i * v)
    ];

Activity act(DateTime d, {double tss = 60, Sport s = Sport.road, double km = 40, int min = 90, String? id}) =>
    Activity(id: id ?? '$d$s', name: 'Sortie', sport: s, start: d, moving: min * 60, elapsed: min * 60, distance: km * 1000, tss: tss, gain: 300);

CoachContext ctx({int readiness = 80, Checkin? ck, List<Activity> recent = const [], List<RoutePlan> fav = const [], Weather? w}) => CoachContext(
    readiness: Score(readiness, []), recovery: Score(70, []), progress: Score(60, []), load: DayLoad(DateTime(2026, 6, 1), 0, 0, 50, 45, 5, 45),
    athlete: ath, ftp: 250, recent: recent, now: DateTime(2026, 6, 1, 9), checkin: ck, favorites: fav, weather: w);

RoutePlan sampleRoute() {
  final p = [for (var i = 0; i < 400; i++) Pt(lat: 44.17 + .02 * sin(i / 400 * 2 * pi), lon: 5.05 + .02 * cos(i / 400 * 2 * pi), ele: 300 + 80 * sin(i / 40))];
  fillDistances(p);
  return RoutePlan(id: 'r1', name: 'Boucle été « Malaucène »', sport: Sport.road, pts: p, distance: p.last.dist, gain: totalGain(smoothEle(p)),
      turns: const [Turn(50, 'left', 'À gauche'), Turn(200, 'slight_right', 'Légèrement à droite'), Turn(300, 'straight', 'Rond-point, sortie 2')]);
}

void main() {
  group('Métriques', () {
    test('1 h à FTP = 100 TSS, IF 1', () {
      final a = act(DateTime(2026), tss: 0);
      enrich(a, ride(power: 250), ath, 250);
      expect(a.np, 250);
      expect(a.intensity, closeTo(1, .001));
      expect(a.tss, closeTo(100, .5));
      expect(a.ftpEstimate, closeTo(250, 1));
      expect(a.powerZones[3], greaterThan(3500));
    });
    test('NP d’un effort variable dépasse la moyenne', () {
      final x = <double?>[for (var i = 0; i < 3600; i++) (i ~/ 120).isEven ? 300 : 100];
      expect(mean(x), 200);
      expect(normalized(x)!, inInclusiveRange(235, 255));
    });
    test('1 h à la FC seuil = 100', () {
      final a = act(DateTime(2026), tss: 0);
      enrich(a, ride(hr: 170), ath, 250);
      expect(a.tss, closeTo(100, .5));
      expect(a.tssMethod, contains('cardiaque'));
    });
    test('rTSS : 1 h à l’allure seuil = 100', () {
      final r = Athlete(weight: 70, runPace: 300);
      final a = act(DateTime(2026), s: Sport.run, tss: 0);
      enrich(a, ride(v: 1000 / 300), r, 250);
      expect(a.tss, closeTo(100, 1.5));
      expect(a.ftpEstimate, isNull);
    });
    test('Montée sans capteur : FTP estimée crédible et VAM', () {
      final a = act(DateTime(2026), tss: 0)..gain = 0;
      enrich(a, ride(v: 3.5, grade: 8), ath, 250);
      // 3,5 m/s à 8 % pour 79 kg : ~ 235 W
      expect(a.ftpEstimate, inInclusiveRange(220, 250));
      expect(a.ftpFromClimb, isTrue);
      expect(a.vam, closeTo(3.5 * .08 * 3600, 15));
    });
    test('Dérive cardiaque', () {
      final p = ride(secs: 7200, power: 200);
      for (final x in p) {
        x.hr = x.t < 3900 ? 140 : 147;
      }
      final a = act(DateTime(2026));
      enrich(a, p, ath, 250);
      expect(a.decoupling, closeTo(4.8, .3));
    });
    test('Pauses exclues du temps de déplacement', () {
      final p = ride(secs: 1200, power: 200);
      final q = [...p.take(601), for (final x in p.skip(601)) Pt(t: x.t + 900, lat: x.lat, lon: x.lon, power: 200, speed: 8, dist: x.dist)];
      final a = act(DateTime(2026));
      enrich(a, q, ath, 250);
      expect(a.moving, closeTo(1200, 3));
      expect(a.elapsed, 2100);
    });
  });

  group('Charge et scores', () {
    final now = DateTime(2026, 6, 1, 9);
    final many = [for (var i = 1; i < 200; i++) act(addDays(DateTime(2026, 6, 1, 8), -i), tss: 60)];
    test('CTL et ATL convergent vers la charge constante', () {
      final l = loadSeries(many, dayOf(now));
      expect(l[l.length - 2].ctl, closeTo(60, 1.5));
      expect(l[l.length - 2].atl, closeTo(60, .1));
      expect(l.last.day, dayOf(now));
    });
    test('La course compte dans la charge globale, pas dans la CTL vélo', () {
      final l = loadSeries([...many, for (var i = 1; i < 60; i++) act(addDays(DateTime(2026, 6, 1, 18), -i), s: Sport.run, tss: 30)], dayOf(now));
      expect(l.last.ctl - l.last.bikeCtl, greaterThan(15));
    });
    test('Récupération : le repos fait monter, la course coûte plus que le vélo', () {
      Score rec(List<Activity> a) => recoveryScore(a, 50, now);
      final hier = DateTime(2026, 5, 31, 9);
      expect(rec([]).value, 100);
      final v = rec([act(hier, tss: 120)]).value!, r = rec([act(hier, tss: 120, s: Sport.run)]).value!;
      expect(r, lessThan(v));
      expect(rec([act(addDays(hier, -3), tss: 120)]).value, greaterThan(v));
    });
    test('Forme : bornes, douleur plafonnée, sans données', () {
      final l = loadSeries(many, dayOf(now)), rec = recoveryScore(many, l.last.ctl, now);
      final ok = readinessScore(load: l, recovery: rec, hasData: true, checkin: Checkin(day: dayOf(now), legs: 5, sleep: 5, stress: 5, mood: 5));
      final ko = readinessScore(load: l, recovery: rec, hasData: true, checkin: Checkin(day: dayOf(now), legs: 5, sleep: 5, stress: 5, mood: 5, pain: 3));
      expect(ok.value, greaterThanOrEqualTo(75));
      expect(ok.advice, contains('Feu vert'));
      expect(ko.value, lessThanOrEqualTo(30));
      expect(readinessScore(load: [], recovery: rec, hasData: false).value, isNull);
    });
    test('Progression monte quand la FTP monte', () {
      List<Activity> mk(double before, double after) => [for (final a in many) a..ftpEstimate = now.difference(a.start).inDays < 42 ? after : before];
      final l = loadSeries(many, dayOf(now));
      final up = progressScore(mk(240, 252), l, now, 70).value!, down = progressScore(mk(252, 240), l, now, 70).value!;
      expect(up, greaterThan(down + 15));
      expect(progressScore([], [], now, 70).value, isNull);
    });
  });

  group('Fichiers', () {
    test('Parcours FIT : relu à l’identique', () {
      final r = sampleRoute(), b = encodeCourse(r, at: DateTime.utc(2026, 6, 1));
      Directory('build/samples').createSync(recursive: true);
      File('build/samples/parcours.fit').writeAsBytesSync(b);
      final d = decodeFit(b);
      expect(d.pts.length, r.pts.length);
      expect(d.pts[123].lat!, closeTo(r.pts[123].lat!, 1e-6));
      expect(d.pts[123].ele!, closeTo(r.pts[123].ele!, .11));
      expect(d.pts.last.dist, closeTo(r.distance, .1));
      expect(d.name, startsWith('Boucle été'));
      expect(fitCrc(b), 0);
      expect(d.hasTime, isFalse, reason: 'un parcours ne doit pas devenir une sortie');
    });
    test('Séance FIT', () {
      final s = makeSession(sport: Sport.road, kind: SessionKind.threshold, minutes: 90, day: DateTime(2026, 6, 1), why: '');
      expect(s.steps.fold(0, (a, x) => a + x.seconds), 90 * 60);
      final b = encodeWorkout(s, ftp: 250, lthr: 170);
      expect(fitCrc(b), 0);
      File('build/samples/seance.fit').writeAsBytesSync(b);
    });
    test('GPX : altitude et consignes', () {
      final r = sampleRoute(), x = encodeGpx(r);
      File('build/samples/parcours.gpx').writeAsStringSync(x);
      expect('<wpt '.allMatches(x).length, 3);
      final d = parseAny(Uint8List.fromList(gzip.encode(File('build/samples/parcours.gpx').readAsBytesSync())));
      expect(d.pts.length, 400);
      expect(d.hasTime, isFalse);
      expect(d.pts[10].ele, closeTo(r.pts[10].ele!, .06));
    });
    test('TCX et GPX avec capteurs', () {
      const t = '<?xml version="1.0"?><TrainingCenterDatabase><Activities><Activity Sport="Running"><Lap><Track>'
          '<Trackpoint><Time>2026-05-01T08:00:00Z</Time><DistanceMeters>0</DistanceMeters><HeartRateBpm><Value>120</Value></HeartRateBpm></Trackpoint>'
          '<Trackpoint><Time>2026-05-01T08:00:10Z</Time><DistanceMeters>30</DistanceMeters><HeartRateBpm><Value>125</Value></HeartRateBpm></Trackpoint>'
          '</Track></Lap></Activity></Activities></TrainingCenterDatabase>';
      final d = parseAny(Uint8List.fromList(t.codeUnits));
      expect(d.sport, Sport.run);
      expect(d.pts.last.t, 10);
      expect(d.pts.last.hr, 125);
      const g = '<gpx xmlns:g="x"><trk><type>cycling</type><trkseg><trkpt lat="44" lon="5"><ele>10</ele><time>2026-05-01T08:00:00Z</time><extensions><power>210</power><g:TrackPointExtension><g:hr>140</g:hr></g:TrackPointExtension></extensions></trkpt>'
          '<trkpt lat="44.001" lon="5"><time>2026-05-01T08:00:20Z</time></trkpt></trkseg></trk></gpx>';
      final e = parseAny(Uint8List.fromList(g.codeUnits));
      expect([e.pts.first.power, e.pts.first.hr, e.sport], [210, 140, Sport.road]);
      expect(e.pts.last.dist, closeTo(111, 1));
    });
    test('Trace compressée réversible', () {
      final p = ride(secs: 200, power: 200, hr: 140, grade: 3), q = decodeTrack(encodeTrack(p));
      expect(q.length, p.length);
      expect(q[150].ele!, closeTo(p[150].ele!, .06));
      expect(q[150].power, 200);
    });
    test('Archive Strava en français', () {
      final m = readArchiveIndex('ID,Date,Nom,Type,Fichier\n12,"1 mai 2026, 08:00","Col, puis café",Sortie à vélo,activities/12.fit.gz\n13,x,Nat,Natation,activities/13.fit.gz\n');
      expect(m['activities/12.fit.gz']!.name, 'Col, puis café');
      expect(m['activities/13.fit.gz']!.sport, isNull);
    });
  });

  group('Doublons', () {
    final d = DateTime.utc(2026, 5, 1, 8);
    test('même sortie, compteur et Strava', () => expect(sameActivity(act(d, km: 52.3), act(d.add(const Duration(seconds: 40)), km: 52.1)), isTrue));
    test('erreur de fuseau', () => expect(sameActivity(act(d, km: 52.3), act(d.add(const Duration(hours: 2, seconds: 5)), km: 52.3)), isTrue));
    test('aller-retour travail : deux sorties distinctes', () => expect(sameActivity(act(d, km: 8, min: 25), act(d.add(const Duration(hours: 9, minutes: 20)), km: 8, min: 25)), isFalse));
    test('sports différents', () => expect(sameActivity(act(d), act(d, s: Sport.run)), isFalse));
    test('fusion : la trace riche gagne, le titre Strava reste', () {
      final a = act(d)..hasTrack = true..name = '2026-05-01 08-00-00';
      final b = act(d)..sources = {Source.stravaApi}..stravaId = '9'..name = 'Tour du Ventoux';
      final m = mergeActivities(b, a);
      expect([m.hasTrack, m.name, m.stravaId, m.stravaApiOnly], [true, 'Tour du Ventoux', '9', false]);
    });
  });

  group('Coach', () {
    test('compréhension du français', () {
      expect(parseWish("j'ai seulement 35 min").minutes, 35);
      expect(parseWish('je peux rouler 1h30').minutes, 90);
      expect(parseWish('dispo 2 heures cet aprem').minutes, 120);
      expect(parseWish('je rentre à 18h').minutes, isNull);
      expect(parseWish('jambes lourdes, mal dormi')..tired, isA<Wish>());
      expect(parseWish('jambes lourdes, mal dormi').badSleep, isTrue);
      expect(parseWish('pas fatigué du tout').tired, isFalse);
      expect(parseWish("j'ai mal au genou").pain, 2);
      expect(parseWish("j'ai mal au genou").painWhere, 'genou');
      expect(parseWish('envie de fractionné en VTT').kind, SessionKind.threshold);
      expect(parseWish('envie de fractionné en VTT').sport, Sport.mtb);
      expect(parseWish('mon vélo est cassé').noBike, isTrue);
      expect(parseWish('petit footing').sport, Sport.run);
    });
    test('35 min : à pied, pas à vélo', () {
      final r = localCoach(ctx(), parseWish("j'ai seulement 35 min"));
      expect(r.session!.sport, Sport.run);
      expect(r.session!.minutes, 35);
    });
    test('en forme, du temps : vélo qui pique', () {
      final r = localCoach(ctx(readiness: 85), parseWish("j'ai 1h30"));
      expect(r.session!.sport, Sport.road);
      expect(r.session!.kind.hardness, greaterThanOrEqualTo(4));
      expect(r.session!.steps.fold(0, (a, x) => a + x.seconds), 5400);
    });
    test('jambes lourdes et forme basse : marche', () => expect(localCoach(ctx(readiness: 35), parseWish('jambes lourdes, 1h')).session!.sport, Sport.walk));
    test('VO₂ demandé mais fatigué : refusé', () {
      final r = localCoach(ctx(readiness: 40), parseWish('je veux du vo2 max'));
      expect(r.session!.kind.hardness, lessThanOrEqualTo(1));
    });
    test('douleur poitrine : aucune séance', () {
      final r = localCoach(ctx(), parseWish('une douleur dans la poitrine en montée'));
      expect(r.session, isNull);
      expect(r.text, contains('15'));
    });
    test('verglas : pas de vélo', () => expect(localCoach(ctx(w: const Weather(temp: -2, wind: 5, rainProb: 0, code: 0)), Wish()).session!.sport.bike, isFalse));
    test('parcours favori proposé', () {
      final f = sampleRoute()..distance = 26000..favorite = true;
      expect(localCoach(ctx(fav: [f]), parseWish("1h en endurance")).session!.routeId, 'r1');
    });
    test('IA locale : consignes et nettoyage', () {
      final d = localCoach(ctx(), parseWish("j'ai 1h"));
      final p = aiPrompt(ctx(), decision: d, facts: ['FTP : x']);
      expect(p, contains(d.session!.title));
      expect(p, contains('ne la change pas'));
      expect(p.length, lessThan(4200));
      expect(cleanAi('<think>hum</think>**Salut** <end_of_turn>'), 'Salut');
      expect(cleanAi('Roule doux.\n\nSÉANCE DÉJÀ DÉCIDÉE (x) :\nFooting'), 'Roule doux.');
      expect(localCoach(ctx(), parseWish("j'ai mal au genou depuis hier")).session!.kind, SessionKind.rest);
      const q = 'Que manger pour une sortie de 4 heures ?';
      expect(isNote(q, parseWish(q), findNotes(q)), isTrue);
    });
    test('questions de fond et demandes de sortie', () {
      expect(isQuestion("C'est quoi la FTP ?"), isTrue);
      expect(isQuestion('Que faire aujourd’hui ?'), isFalse);
      expect(isQuestion("J'ai 35 min"), isFalse);
      expect(findNotes("C'est quoi la FTP ?").first.title, 'FTP');
      expect(findNotes('Que manger en sortie longue ?').first.title, 'Manger sur le vélo');
      expect(findNotes('quelle pression dans mes pneus').first.title, 'Pression des pneus');
      expect(findNotes('bonjour'), isEmpty);
    });
    test('trail reconnu', () => expect(parseWish('envie de trail 1h').sport, Sport.trail));
    test('toutes les séances tiennent dans la durée', () {
      for (final k in SessionKind.values.where((k) => k != SessionKind.rest)) {
        for (final m in [30, 45, 60, 75, 90, 150]) {
          final s = buildSteps(k, m);
          expect(s.fold(0, (a, x) => a + x.seconds), m * 60, reason: '$k $m min');
          expect(s.every((x) => x.seconds > 0), isTrue, reason: '$k $m min');
        }
      }
    });
  });

  group('Analyse', () {
    test('courbe de puissance décroissante', () {
      final a = act(DateTime(2026, 5, 1))..bests = {5: 600, 60: 300, 300: 320, 1200: 250};
      expect([for (final b in powerCurve([a])) b.watts], [600, 320, 320, 250]);
    });
    test('volume par semaine et répartition', () {
      final now = DateTime(2026, 6, 3), w = weekly([act(DateTime(2026, 6, 1, 9)), act(DateTime(2026, 5, 31, 9))], now, 4);
      expect([for (final x in w) x.km[Sport.road] ?? 0], [0, 0, 40, 40]);
      final s = intensitySplit([act(now)..powerZones = [100, 700, 100, 50, 50, 0, 0]]);
      expect([s.easy, s.mid, s.hard], [800, 100, 100]);
    });
    test('tranches', () {
      final p = ride(secs: 2500), e = smoothEle(p), s = splits(p, e, 5000);
      expect(s.length, 4);
      expect(s.first.kmh, closeTo(28.8, .1));
    });
  });

  group('Parcours modifiable', () {
    RoutePlan leg(double la, double lo, double la2, double lo2) {
      final p = [for (var i = 0; i <= 20; i++) Pt(lat: la + (la2 - la) * i / 20, lon: lo + (lo2 - lo) * i / 20, ele: 100)];
      fillDistances(p);
      return RoutePlan(id: 'x', name: 'x', sport: Sport.road, pts: p, distance: p.last.dist, surfaces: {'Revêtu': p.last.dist}, issues: const [Issue(2, 4, 100, 'x', true)], turns: const [Turn(10, 'left', 'À gauche')]);
    }

    test('assemblage de deux tronçons à angle droit', () {
      final a = leg(44, 5, 44.01, 5), b = leg(44.01, 5, 44.01, 5.01), m = mergeLegs([a, b], Sport.road, 'm');
      expect(m.pts.length, 41);
      expect(m.distance, closeTo(a.distance + b.distance, .5));
      expect([for (final t in m.turns) (t.index, t.type)], [(10, 'left'), (20, 'right'), (30, 'left')]);
      expect(m.issues.last.from, 22);
      expect(m.blockedMeters, 200);
    });
    test('points de passage conservés', () {
      final r = sampleRoute()..via = [(lat: 44.1, lon: 5.1), (lat: 44.2, lon: 5.2)];
      expect(RoutePlan.fromJson(r.toJson(), r.pts).via, r.via);
    });
  });

  group('Règles de circulation', () {
    bool blocked(Sport s, String t) => judgeWay(s, {for (final x in t.split(' ')) x.split('=')[0]: x.split('=')[1]}).blocking;
    test('route', () {
      expect(blocked(Sport.road, 'highway=tertiary surface=asphalt'), isFalse);
      expect(blocked(Sport.road, 'highway=unclassified'), isFalse);
      expect(blocked(Sport.road, 'highway=cycleway'), isFalse);
      expect(blocked(Sport.road, 'highway=cycleway surface=fine_gravel'), isTrue);
      expect(blocked(Sport.road, 'highway=track tracktype=grade2'), isTrue);
      expect(blocked(Sport.road, 'highway=unclassified surface=gravel'), isTrue);
      expect(blocked(Sport.road, 'highway=motorway'), isTrue);
      expect(blocked(Sport.road, 'highway=trunk'), isTrue);
      expect(blocked(Sport.road, 'highway=secondary bicycle=no'), isTrue);
      expect(blocked(Sport.road, 'highway=steps'), isTrue);
    });
    test('course sur route ou trail', () {
      // Sol meuble : signalé et évité, sans rendre le parcours impossible à la campagne.
      final soft = judgeWay(Sport.run, {'highway': 'path', 'surface': 'ground'});
      expect((soft.issue, soft.blocking), ('Sol meuble', false));
      expect(blocked(Sport.run, 'highway=secondary'), isTrue);
      expect(blocked(Sport.run, 'highway=path surface=compacted'), isFalse);
      expect(blocked(Sport.run, 'highway=track tracktype=grade1'), isFalse);
      expect(blocked(Sport.run, 'highway=footway'), isFalse);
      expect(judgeWay(Sport.run, {'highway': 'path'}).issue, 'Chemin de qualité inconnue');
      expect(blocked(Sport.trail, 'highway=path surface=ground'), isFalse);
      expect(blocked(Sport.trail, 'highway=secondary'), isTrue);
    });
    test('VTT et pied', () {
      expect(blocked(Sport.mtb, 'highway=path surface=ground'), isFalse);
      expect(blocked(Sport.mtb, 'highway=path bicycle=no'), isTrue);
      expect(blocked(Sport.mtb, 'highway=track access=private'), isTrue);
      expect(blocked(Sport.walk, 'highway=footway'), isFalse);
      expect(blocked(Sport.run, 'highway=secondary'), isTrue);
      expect(blocked(Sport.run, 'highway=secondary sidewalk=both'), isFalse);
    });
  });
}
