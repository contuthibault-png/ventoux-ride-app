import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Pratiques gérées. `bike` distingue le cœur de l'appli (vélo) du cross-training.
enum Sport {
  road('Vélo de route', 'cycling-road', true, 26),
  mtb('VTT', 'cycling-mountain', true, 14.5),
  run('Course sur route', 'foot-running', false, 9.5),
  trail('Trail', 'foot-trail', false, 8),
  walk('Marche', 'foot-hiking', false, 5);

  const Sport(this.label, this.code, this.bike, this.defaultKmh);
  final String label;
  final String code;
  final bool bike;
  final double defaultKmh;

  /// Course à pied, sur route ou en trail.
  bool get running => this == Sport.run || this == Sport.trail;

  static Sport parse(String? s) => Sport.values.firstWhere((e) => e.name == s, orElse: () => Sport.road);
}

/// Un point de trace. `t` = secondes depuis le départ (-1 si inconnu).
class Pt {
  Pt({this.t = -1, this.lat, this.lon, this.ele, this.hr, this.power, this.cad, this.speed, this.dist = 0});
  int t;
  double? lat, lon, ele, speed;
  int? hr, power, cad;
  double dist;
  bool get hasPos => lat != null && lon != null;
}

Uint8List encodeTrack(List<Pt> p) {
  List<num?> col(num? Function(Pt) f) => [for (final x in p) f(x)];
  int? r(double? v, double k) => v == null ? null : (v * k).round();
  final m = {
    't': col((x) => x.t),
    'la': col((x) => r(x.lat, 1e6)),
    'lo': col((x) => r(x.lon, 1e6)),
    'e': col((x) => r(x.ele, 10)),
    'h': col((x) => x.hr),
    'p': col((x) => x.power),
    'c': col((x) => x.cad),
    's': col((x) => r(x.speed, 100)),
    'd': col((x) => r(x.dist, 10)),
  };
  return Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(m))));
}

List<Pt> decodeTrack(List<int> b) {
  final m = jsonDecode(utf8.decode(gzip.decode(b))) as Map<String, dynamic>;
  final n = (m['t'] as List).length;
  double? d(String k, int i, double q) {
    final v = m[k][i] as num?;
    return v == null ? null : v / q;
  }

  int? n0(String k, int i) => (m[k][i] as num?)?.toInt();
  return [
    for (var i = 0; i < n; i++)
      Pt(
        t: n0('t', i)!,
        lat: d('la', i, 1e6),
        lon: d('lo', i, 1e6),
        ele: d('e', i, 10),
        hr: n0('h', i),
        power: n0('p', i),
        cad: n0('c', i),
        speed: d('s', i, 100),
        dist: d('d', i, 10) ?? 0,
      )
  ];
}

/// Provenance d'une activité. `stravaApi` est à part : les conditions de Strava
/// interdisent d'envoyer ces données-là à une IA en ligne.
enum Source {
  file('Fichier iGPSPORT / GPS'),
  stravaArchive('Archive Strava'),
  stravaApi('Strava'),
  intervals('Intervals.icu / iGPSPORT'),
  demo('Exemple');

  const Source(this.label);
  final String label;
}

class Activity {
  Activity({
    required this.id,
    required this.name,
    required this.sport,
    required this.start,
    this.sources = const {Source.file},
    this.stravaId,
    this.elapsed = 0,
    this.moving = 0,
    this.distance = 0,
    this.gain = 0,
    this.avgHr,
    this.maxHr,
    this.avgPower,
    this.np,
    this.avgCad,
    this.kcal,
    this.tss = 0,
    this.tssMethod = '',
    this.intensity,
    this.decoupling,
    this.decouplingEstimated = false,
    this.vam,
    this.ef,
    this.intervalsId,
    Map<int, double>? bests,
    this.ftpEstimate,
    this.ftpFromClimb = false,
    this.hrZones = const [],
    this.powerZones = const [],
    this.hasTrack = false,
    this.rpe,
    this.detailed = false,
    this.fetchedAt,
  }) : bests = bests ?? {};

  String id, name;
  Sport sport;
  DateTime start;
  Set<Source> sources;
  String? stravaId;
  int elapsed, moving;
  double distance, gain;
  int? avgHr, maxHr, avgPower, np, avgCad, kcal;
  double tss;
  String tssMethod;
  double? intensity, decoupling, vam;

  /// Efficacité aérobie : watts par battement (mesurés ou estimés).
  double? ef;
  String? intervalsId;
  bool decouplingEstimated;
  Map<int, double> bests;
  double? ftpEstimate;
  bool ftpFromClimb;
  List<int> hrZones, powerZones;
  bool hasTrack;

  /// Métriques calculées sur la trace complète (et pas seulement sur le résumé).
  bool detailed;
  int? rpe;
  DateTime? fetchedAt;

  double get kmh => moving == 0 ? 0 : distance / moving * 3.6;
  DateTime get day => dayOf(start.toLocal());

  /// Vrai quand l'activité n'existe QUE via l'API Strava.
  bool get stravaApiOnly => sources.length == 1 && sources.first == Source.stravaApi;

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'sport': sport.name, 'start': start.toUtc().toIso8601String(),
        'sources': [for (final s in sources) s.name], 'stravaId': stravaId,
        'elapsed': elapsed, 'moving': moving, 'distance': distance, 'gain': gain,
        'avgHr': avgHr, 'maxHr': maxHr, 'avgPower': avgPower, 'np': np, 'avgCad': avgCad, 'kcal': kcal,
        'tss': tss, 'tssMethod': tssMethod, 'intensity': intensity, 'decoupling': decoupling,
        'decouplingEstimated': decouplingEstimated, 'vam': vam, 'ef': ef, 'intervalsId': intervalsId,
        'bests': {for (final e in bests.entries) '${e.key}': e.value},
        'ftpEstimate': ftpEstimate, 'ftpFromClimb': ftpFromClimb,
        'hrZones': hrZones, 'powerZones': powerZones, 'hasTrack': hasTrack, 'rpe': rpe, 'detailed': detailed,
        'fetchedAt': fetchedAt?.toUtc().toIso8601String(),
      };

  static Activity fromJson(Map<String, dynamic> j) => Activity(
        id: j['id'], name: j['name'], sport: Sport.parse(j['sport']), start: DateTime.parse(j['start']),
        sources: {for (final s in j['sources']) Source.values.byName(s)}, stravaId: j['stravaId'],
        elapsed: j['elapsed'], moving: j['moving'],
        distance: (j['distance'] as num).toDouble(), gain: (j['gain'] as num).toDouble(),
        avgHr: j['avgHr'], maxHr: j['maxHr'], avgPower: j['avgPower'], np: j['np'], avgCad: j['avgCad'], kcal: j['kcal'],
        tss: (j['tss'] as num).toDouble(), tssMethod: j['tssMethod'],
        intensity: (j['intensity'] as num?)?.toDouble(), decoupling: (j['decoupling'] as num?)?.toDouble(),
        decouplingEstimated: j['decouplingEstimated'] ?? false, vam: (j['vam'] as num?)?.toDouble(), ef: (j['ef'] as num?)?.toDouble(), intervalsId: j['intervalsId'],
        bests: {for (final e in (j['bests'] as Map).entries) int.parse(e.key): (e.value as num).toDouble()},
        ftpEstimate: (j['ftpEstimate'] as num?)?.toDouble(), ftpFromClimb: j['ftpFromClimb'] ?? false,
        hrZones: List<int>.from(j['hrZones']), powerZones: List<int>.from(j['powerZones']),
        hasTrack: j['hasTrack'] ?? false, rpe: j['rpe'], detailed: j['detailed'] ?? false,
        fetchedAt: j['fetchedAt'] == null ? null : DateTime.parse(j['fetchedAt']),
      );
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
DateTime addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
int daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;
String dayKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Ressenti du jour, chaque curseur de 1 (mauvais) à 5 (excellent).
class Checkin {
  Checkin({required this.day, this.legs = 3, this.sleep = 3, this.stress = 3, this.mood = 3, this.pain = 0, this.restHr, this.note = ''});
  final DateTime day;
  int legs, sleep, stress, mood;

  /// 0 aucune, 1 légère, 2 gênante, 3 forte.
  int pain;
  int? restHr;
  String note;

  Map<String, dynamic> toJson() => {
        'day': dayKey(day), 'legs': legs, 'sleep': sleep, 'stress': stress, 'mood': mood, 'pain': pain, 'restHr': restHr, 'note': note
      };
  static Checkin fromJson(Map<String, dynamic> j) => Checkin(
      day: DateTime.parse(j['day']), legs: j['legs'], sleep: j['sleep'], stress: j['stress'], mood: j['mood'],
      pain: j['pain'], restHr: j['restHr'], note: j['note'] ?? '');
}

/// Étape d'une séance. Cibles en % de FTP (vélo) et % de FC seuil (tous sports).
class WorkoutStep {
  const WorkoutStep(this.name, this.seconds, {this.ftpLo, this.ftpHi, required this.hrLo, required this.hrHi, this.kind = 'active', this.repeat = 1});
  final String name, kind;
  final int seconds, repeat;
  final int? ftpLo, ftpHi;
  final int hrLo, hrHi;

  Map<String, dynamic> toJson() =>
      {'name': name, 'seconds': seconds, 'ftpLo': ftpLo, 'ftpHi': ftpHi, 'hrLo': hrLo, 'hrHi': hrHi, 'kind': kind};
  static WorkoutStep fromJson(Map<String, dynamic> j) => WorkoutStep(j['name'], j['seconds'],
      ftpLo: j['ftpLo'], ftpHi: j['ftpHi'], hrLo: j['hrLo'], hrHi: j['hrHi'], kind: j['kind'] ?? 'active');
}

enum SessionKind {
  recovery('Récupération active', 1),
  endurance('Endurance', 2),
  long('Sortie longue', 2),
  tempo('Tempo', 3),
  sweetspot('Sweet spot', 4),
  threshold('Seuil', 5),
  vo2('VO₂max', 6),
  explore('Exploration', 2),
  rest('Repos', 0);

  const SessionKind(this.label, this.hardness);
  final String label;
  final int hardness;
}

class Session {
  Session({
    required this.id, required this.day, required this.sport, required this.kind, required this.title,
    required this.minutes, required this.steps, required this.why, this.tss = 0, this.distanceKm, this.gainM, this.routeId, this.done = false,
  });
  String id;
  DateTime day;
  Sport sport;
  SessionKind kind;
  String title, why;
  int minutes;
  double tss;
  double? distanceKm;
  int? gainM;
  String? routeId;
  List<WorkoutStep> steps;
  bool done;

  Map<String, dynamic> toJson() => {
        'id': id, 'day': dayKey(day), 'sport': sport.name, 'kind': kind.name, 'title': title, 'why': why, 'minutes': minutes, 'tss': tss,
        'distanceKm': distanceKm, 'gainM': gainM, 'routeId': routeId, 'done': done, 'steps': [for (final s in steps) s.toJson()]
      };
  static Session fromJson(Map<String, dynamic> j) => Session(
      id: j['id'], day: DateTime.parse(j['day']), sport: Sport.parse(j['sport']), kind: SessionKind.values.byName(j['kind']),
      title: j['title'], why: j['why'], minutes: j['minutes'], tss: (j['tss'] as num).toDouble(),
      distanceKm: (j['distanceKm'] as num?)?.toDouble(), gainM: j['gainM'], routeId: j['routeId'], done: j['done'] ?? false,
      steps: [for (final s in j['steps']) WorkoutStep.fromJson(s)]);
}

/// Consigne de navigation : index dans la trace + commande BRouter normalisée.
class Turn {
  const Turn(this.index, this.type, this.label);
  final int index;
  final String type, label;
  Map<String, dynamic> toJson() => {'i': index, 't': type, 'l': label};
  static Turn fromJson(Map<String, dynamic> j) => Turn(j['i'], j['t'], j['l']);
}

/// Portion d'itinéraire dont le revêtement ou l'accès sort des règles du sport.
class Issue {
  const Issue(this.from, this.to, this.meters, this.reason, this.blocking);
  final int from, to;
  final double meters;
  final String reason;
  final bool blocking;
  Map<String, dynamic> toJson() => {'f': from, 't': to, 'm': meters, 'r': reason, 'b': blocking};
  static Issue fromJson(Map<String, dynamic> j) => Issue(j['f'], j['t'], (j['m'] as num).toDouble(), j['r'], j['b']);
}

class RoutePlan {
  RoutePlan({
    required this.id, required this.name, required this.sport, required this.pts, this.turns = const [], this.issues = const [],
    this.via = const [], this.distance = 0, this.gain = 0, this.surfaces = const {}, this.favorite = false, this.imported = false, DateTime? created,
  }) : created = created ?? DateTime.now();
  String id, name;
  Sport sport;
  List<Pt> pts;
  List<Turn> turns;

  /// Points de passage modifiables sur la carte (départ et arrivée compris).
  List<({double lat, double lon})> via;
  List<Issue> issues;
  double distance, gain;
  Map<String, double> surfaces;
  bool favorite, imported;
  DateTime created;

  bool get compliant => !imported && issues.every((i) => !i.blocking);
  double get blockedMeters => issues.where((i) => i.blocking).fold(0, (a, b) => a + b.meters);

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'sport': sport.name, 'distance': distance, 'gain': gain, 'favorite': favorite, 'imported': imported,
        'surfaces': surfaces, 'via': [for (final v in via) [v.lat, v.lon]], 'turns': [for (final t in turns) t.toJson()], 'issues': [for (final i in issues) i.toJson()],
        'created': created.toIso8601String()
      };
  static RoutePlan fromJson(Map<String, dynamic> j, List<Pt> pts) => RoutePlan(
      id: j['id'], name: j['name'], sport: Sport.parse(j['sport']), pts: pts, distance: (j['distance'] as num).toDouble(),
      gain: (j['gain'] as num).toDouble(), favorite: j['favorite'] ?? false, imported: j['imported'] ?? false,
      surfaces: {for (final e in (j['surfaces'] as Map).entries) e.key as String: (e.value as num).toDouble()},
      turns: [for (final t in j['turns']) Turn.fromJson(t)], issues: [for (final t in j['issues']) Issue.fromJson(t)],
      via: [for (final v in (j['via'] as List? ?? [])) (lat: (v[0] as num).toDouble(), lon: (v[1] as num).toDouble())],
      created: DateTime.parse(j['created']));
}

class Athlete {
  Athlete({this.weight = 72, this.ftp, this.hrMax = 188, this.hrRest = 55, this.lthr, this.runPace, this.roadBike = 9, this.mtbBike = 13});
  double weight, roadBike, mtbBike;

  /// FTP saisie à la main ; sinon l'appli utilise son estimation.
  int? ftp;
  int hrMax, hrRest;
  int? lthr;

  /// Allure seuil en secondes par km.
  int? runPace;

  int get lt => lthr ?? (hrMax * 0.89).round();

  Map<String, dynamic> toJson() => {
        'weight': weight, 'ftp': ftp, 'hrMax': hrMax, 'hrRest': hrRest, 'lthr': lthr, 'runPace': runPace, 'roadBike': roadBike, 'mtbBike': mtbBike
      };
  static Athlete fromJson(Map<String, dynamic> j) => Athlete(
      weight: (j['weight'] as num).toDouble(), ftp: j['ftp'], hrMax: j['hrMax'], hrRest: j['hrRest'], lthr: j['lthr'], runPace: j['runPace'],
      roadBike: (j['roadBike'] as num).toDouble(), mtbBike: (j['mtbBike'] as num).toDouble());
}
