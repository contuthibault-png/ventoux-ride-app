import 'dart:math';
import 'knowledge.dart';
import 'models.dart';
import 'scores.dart';

class Weather {
  const Weather({required this.temp, required this.wind, required this.rainProb, required this.code});
  final double temp, wind;
  final int rainProb, code;
  bool get wet => code >= 51 && code != 45 && code != 48 || rainProb >= 65;
  bool get icy => temp <= 1;
  bool get rough => wind >= 45 || code >= 95;
  String get label => switch (code) {
        0 => 'ciel dégagé', 1 || 2 => 'éclaircies', 3 => 'couvert', 45 || 48 => 'brouillard',
        >= 71 && <= 77 || 85 || 86 => 'neige', >= 95 => 'orage', >= 51 => 'pluie', _ => 'variable'
      };
}

/// Tout ce que le coach sait au moment de répondre.
class CoachContext {
  CoachContext({
    required this.readiness, required this.recovery, required this.progress, required this.load, required this.athlete, required this.ftp,
    required this.recent, required this.now, this.checkin, this.weather, this.favorites = const [], this.speeds = const {}, this.planned = const [],
  });
  final Score readiness, recovery, progress;
  final DayLoad? load;
  final Athlete athlete;
  final double? ftp;
  final List<Activity> recent;
  final DateTime now;
  final Checkin? checkin;
  final Weather? weather;
  final List<RoutePlan> favorites;
  final Map<Sport, double> speeds;
  final List<Session> planned;
}

/// Ce que l'athlète exprime dans sa phrase.
class Wish {
  int? minutes;
  Sport? sport;
  SessionKind? kind;
  bool tired = false, great = false, stressed = false, badSleep = false, noBike = false, tomorrow = false, today = false;
  int pain = 0;
  String? painWhere;
  bool medical = false;
  bool get empty =>
      minutes == null && sport == null && kind == null && !tired && !great && !stressed && !badSleep && !noBike && pain == 0 && !medical && !tomorrow;

  void merge(Wish o) {
    minutes = o.minutes ?? minutes;
    sport = o.sport ?? sport;
    kind = o.kind ?? kind;
    if (o.tired) great = false;
    if (o.great) tired = false;
    tired |= o.tired;
    great |= o.great;
    stressed |= o.stressed;
    badSleep |= o.badSleep;
    noBike = o.noBike || (noBike && !(o.sport?.bike ?? false));
    if (o.noBike && (sport?.bike ?? false)) sport = o.sport;
    tomorrow = o.tomorrow || (tomorrow && !o.today);
    pain = max(pain, o.pain);
    painWhere = o.painWhere ?? painWhere;
    medical |= o.medical;
  }
}

String fold(String s) {
  const a = 'àâäéèêëîïôöùûüç’', b = "aaaeeeeiioouuuc'";
  final o = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = a.indexOf(c);
    o.write(i < 0 ? c : b[i]);
  }
  return o.toString().replaceAll('œ', 'oe').replaceAll('₂', '2');
}

/// Compréhension hors ligne d'un message en français.
Wish parseWish(String raw) {
  final s = fold(raw), w = Wish();
  bool has(String r) => RegExp(r).hasMatch(s);
  final hm = RegExp(r'(\d{1,2})\s*(?:h|heures?)\s*(\d{1,2})?(?!\w)').firstMatch(s), mn = RegExp(r"(\d{1,3})\s*(?:min|mn|minutes?|')(?!\w)").firstMatch(s);
  // « à 18h » donne une heure de départ, pas une durée.
  final clock = hm != null && RegExp(r"(?:\ba|vers|avant|apres|jusqu'a|des)\s*$").hasMatch(s.substring(0, hm.start));
  if (hm != null && !clock) {
    w.minutes = int.parse(hm[1]!) * 60 + int.parse(hm[2] ?? '0');
  } else if (mn != null) {
    w.minutes = int.parse(mn[1]!);
  } else if (has(r'une demi[- ]heure')) {
    w.minutes = 30;
  } else if (has(r"\bune heure\b")) {
    w.minutes = has(r'une heure et demie') ? 90 : 60;
  } else if (has(r'deux heures')) {
    w.minutes = 120;
  } else if (has(r'toute la (journee|matinee)|toute la journee')) {
    w.minutes = 210;
  } else if (has(r'pas (beaucoup|trop) de temps|peu de temps|vite fait')) {
    w.minutes = 40;
  }
  w.today = has(r"aujourd'hui|maintenant|ce (matin|soir|midi)|cet (aprem|apres)");
  w.noBike = has(r"\ba pied\b|(pas|sans|plus)( le| de| mon)? velo|velo (est )?(casse|en panne|au garage|en reparation)|crev(e|aison)");
  if (has(r'\bvtt\b|single|foret|sentier')) {
    w.sport = Sport.mtb;
  } else if (has(r'\btrail')) {
    w.sport = Sport.trail;
  } else if (has(r'\bcour(ir|se|s)\b|footing|jogging|\brun(ning)?\b')) {
    w.sport = Sport.run;
  } else if (has(r'march(e|er)\b|rando|promenade|balade a pied')) {
    w.sport = Sport.walk;
  } else if (!w.noBike && has(r'\bvelo\b|\broute\b|rouler')) {
    w.sport = Sport.road;
  }
  if (has(r'\bvo2|pma|court et intense|30[/-]30')) {
    w.kind = SessionKind.vo2;
  } else if (has(r'fraction|interval|seuil')) {
    w.kind = SessionKind.threshold;
  } else if (has(r'sweet ?spot')) {
    w.kind = SessionKind.sweetspot;
  } else if (has(r'\btempo\b|rythme')) {
    w.kind = SessionKind.tempo;
  } else if (has(r'explor|decouvr|nouveau (parcours|chemin)|changer d.air')) {
    w.kind = SessionKind.explore;
  } else if (has(r'sortie longue|longue sortie|gros volume')) {
    w.kind = SessionKind.long;
  } else if (has(r'recup|decrass|tranquille|\bchill\b|cool')) {
    w.kind = SessionKind.recovery;
  } else if (has(r'endurance|fond\b|\bz2\b|foncier')) {
    w.kind = SessionKind.endurance;
  } else if (has(r'repos\b|rien faire')) {
    w.kind = SessionKind.rest;
  }
  final neg = has(r"(pas|plus|aucune?) (de |du tout )?(fatigue|mal|douleur|courbature)");
  w.tired = !neg && has(r'fatigu|creve\b|lessive|jambes? (lourdes?|dures?|raides?|en coton)|epuis|\bhs\b|courbatur|cuit|vide\b');
  w.great = has(r"en (pleine |super |grande )?forme|la patate|la peche|motive|super bien|au top|envie d.envoyer|jambes de feu");
  w.stressed = has(r'stress|charrette|enerve|sous pression');
  w.badSleep = has(r"mal dormi|peu dormi|pas dormi|mauvaise nuit|insomnie|nuit courte|dormi [1-5] ?h");
  final hurt = !neg && RegExp(r"mal (?:au|aux|a la|a l'|a|dans le|dans les)\s*(genou|dos|mollet|tendon|cheville|cuisse|hanche|pied|nuque|main|poignet|epaule|jambe)").firstMatch(s) != null;
  if (hurt || (!neg && has(r'douleur|blesse|tendinite|claquage|entorse'))) {
    w.pain = has(r'forte?|tres mal|enorme|tendinite|claquage|entorse|blesse') ? 3 : 2;
    w.painWhere = RegExp(r'(genou|dos|mollet|tendon|cheville|cuisse|hanche|pied|nuque|poignet|epaule)').firstMatch(s)?[1];
  }
  w.medical = has(r"poitrine|thora|malaise|vertige|evanoui|syncope|palpitation|essouffle au repos|du mal a respirer");
  w.tomorrow = has(r'\bdemain\b');
  return w;
}

/// « Plus court », « plus facile »... : retouche la dernière proposition.
void adjustWish(Wish w, String raw, Session last) {
  final s = fold(raw);
  bool has(String r) => RegExp(r).hasMatch(s);
  if (has(r'plus court|moins long|raccourci')) w.minutes = max(20, (last.minutes * .65 / 5).round() * 5);
  if (has(r'plus long|rallonge')) w.minutes = (last.minutes * 1.35 / 5).round() * 5;
  if (has(r'plus (facile|doux|tranquille|cool)|moins dur')) {
    w.kind = last.kind.hardness > 2 ? SessionKind.endurance : SessionKind.recovery;
    w.minutes ??= last.minutes;
  }
  if (has(r'plus (dur|intense|costaud)')) {
    w.kind = last.kind.hardness < 3 ? SessionKind.tempo : SessionKind.threshold;
    w.minutes ??= last.minutes;
  }
}

double sessionTss(Sport s, SessionKind k, int min) {
  final i = switch (k) {
    SessionKind.rest => 0.0, SessionKind.recovery => .52, SessionKind.endurance => .66, SessionKind.long => .67, SessionKind.explore => .68,
    SessionKind.tempo => .78, SessionKind.sweetspot => .84, SessionKind.threshold => .87, SessionKind.vo2 => .88,
  };
  final f = s == Sport.walk ? .48 : i;
  return min / 60 * f * f * 100;
}

const _z = {
  // nom : (FTP bas, FTP haut, FC seuil bas, FC seuil haut)
  'warm': (45, 65, 65, 82), 'rec': (40, 55, 60, 78), 'end': (60, 74, 78, 88), 'tempo': (76, 88, 88, 94),
  'ss': (88, 94, 91, 97), 'thr': (95, 103, 96, 101), 'vo2': (110, 120, 98, 106), 'easy': (40, 55, 60, 82),
};
WorkoutStep _st(String n, int s, String z, [String k = 'active']) {
  final x = _z[z]!;
  return WorkoutStep(n, s, ftpLo: x.$1, ftpHi: x.$2, hrLo: x.$3, hrHi: x.$4, kind: k);
}

/// Construit la séance minute par minute pour tenir exactement dans le temps donné.
List<WorkoutStep> buildSteps(SessionKind k, int minutes) {
  final total = minutes * 60;
  List<WorkoutStep> sets(int n, int on, int off, String z, String name) {
    final warm = minutes < 50 ? 600 : 900;
    var used = n * on + (n - 1) * off;
    while (n > 1 && warm + used + 300 > total) {
      n--;
      used = n * on + (n - 1) * off;
    }
    final rest = total - warm - used, cool = min(rest, 600), extra = rest - cool;
    return [
      _st('Échauffement', warm, 'warm', 'warmup'),
      for (var i = 0; i < n; i++) ...[_st('$name ${i + 1}/$n', on, z), if (i < n - 1) _st('Récup', off, 'easy', 'rest')],
      if (extra > 120) _st('Endurance', extra, 'end'),
      if (cool + (extra > 120 ? 0 : extra) > 0) _st('Retour au calme', cool + (extra > 120 ? 0 : extra), 'warm', 'cooldown'),
    ];
  }

  switch (k) {
    case SessionKind.rest:
      return [];
    case SessionKind.recovery:
      return [_st('Tout doux', total, 'rec')];
    case SessionKind.vo2:
      return minutes < 50 ? sets(8, 60, 60, 'vo2', 'VO₂') : sets(minutes >= 75 ? 6 : 5, 180, 180, 'vo2', 'VO₂');
    case SessionKind.threshold:
      return minutes < 65 ? sets(3, 480, 240, 'thr', 'Seuil') : sets(minutes >= 90 ? 3 : 2, 900, 300, 'thr', 'Seuil');
    case SessionKind.sweetspot:
      return sets(minutes >= 90 ? 3 : 2, minutes >= 70 ? 900 : 600, 300, 'ss', 'Sweet spot');
    case SessionKind.tempo:
      return sets(2, max(480, ((total - 1500) ~/ 2) ~/ 60 * 60).clamp(480, 1500), 300, 'tempo', 'Tempo');
    case SessionKind.endurance || SessionKind.long || SessionKind.explore:
      return [_st('Mise en route', 600, 'warm', 'warmup'), _st('Endurance', total - 900, 'end'), _st('Retour au calme', 300, 'warm', 'cooldown')];
  }
}

Session makeSession({required Sport sport, required SessionKind kind, required int minutes, required DateTime day, required String why, String? title, CoachContext? ctx}) {
  if (sport == Sport.walk && kind != SessionKind.rest) kind = kind == SessionKind.explore || kind == SessionKind.long ? kind : SessionKind.recovery;
  minutes = kind == SessionKind.rest ? 0 : minutes.clamp(20, 360);
  final v = (ctx?.speeds[sport] ?? sport.defaultKmh) * (kind == SessionKind.recovery && sport != Sport.walk ? .86 : 1);
  final t = title ??
      switch ((sport, kind)) {
        (_, SessionKind.rest) => 'Repos complet',
        (Sport.walk, SessionKind.explore) => 'Randonnée découverte',
        (Sport.walk, _) => 'Marche active',
        (Sport.run, SessionKind.recovery || SessionKind.endurance) => 'Footing facile',
        (Sport.trail, SessionKind.recovery || SessionKind.endurance || SessionKind.explore) => 'Trail en aisance',
        (Sport.mtb, SessionKind.endurance || SessionKind.explore) => 'VTT en endurance',
        _ => kind.label,
      };
  // Seuil/VO₂ : rouler sur route garde des intervalles réguliers.
  final steps = sport == Sport.walk && minutes > 0 ? [_st('Marche soutenue', minutes * 60, 'rec')] : buildSteps(kind, minutes);
  return Session(
      id: 's${DateTime.now().microsecondsSinceEpoch}', day: dayOf(day), sport: sport, kind: kind, title: t, minutes: minutes, steps: steps, why: why,
      tss: sessionTss(sport, kind, minutes), distanceKm: kind == SessionKind.rest ? null : (v * minutes / 60).roundToDouble());
}

class CoachReply {
  CoachReply(this.text, {this.session, this.route, this.quick = const [], this.offline = true});
  final String text;
  final Session? session;
  final RoutePlan? route;
  final List<String> quick;
  final bool offline;
}

/// Parcours favori qui colle au sport et à la durée (écart de 20 % maximum).
RoutePlan? matchFavorite(CoachContext c, Session s) {
  if (s.distanceKm == null) return null;
  RoutePlan? best;
  double bd = .2;
  for (final r in c.favorites) {
    if (r.sport != s.sport && !(!r.sport.bike && !s.sport.bike)) continue;
    final d = (r.distance / 1000 / s.distanceKm! - 1).abs();
    if (d < bd) {
      bd = d;
      best = r;
    }
  }
  return best;
}

const _legs = {'genou', 'mollet', 'tendon', 'cheville', 'cuisse', 'pied', 'hanche'};

/// Limites de sécurité de la séance.
({SessionKind max, String? reason}) ceiling(CoachContext c, Wish w) {
  final r = c.readiness.value ?? 60, pain = max(w.pain, c.checkin?.pain ?? 0);
  if (w.medical) return (max: SessionKind.rest, reason: 'symptômes à faire vérifier par un médecin');
  if (pain >= 3) return (max: SessionKind.rest, reason: 'douleur forte');
  if (pain == 2 && _legs.contains(w.painWhere)) return (max: SessionKind.rest, reason: 'douleur à la jambe');
  if (pain == 2) return (max: SessionKind.recovery, reason: 'douleur gênante');
  if (r < 50 || (w.tired && w.badSleep)) return (max: SessionKind.recovery, reason: 'forme du jour trop basse');
  if (r < 62 || w.tired || w.badSleep) return (max: SessionKind.tempo, reason: 'fatigue encore présente');
  return (max: SessionKind.vo2, reason: null);
}

/// Coach algorithmique : fonctionne sans réseau ni clé.
CoachReply localCoach(CoachContext c, Wish w) {
  final r = c.readiness.value, ck = c.checkin, day = w.tomorrow ? addDays(dayOf(c.now), 1) : c.now;
  final tired = w.tired || (ck != null && ck.legs <= 2), cap = ceiling(c, w);
  final fait = <String>[];
  if (w.medical) {
    return CoachReply(
        'On s’arrête là pour aujourd’hui. Ce que tu décris (poitrine, malaise, vertiges ou souffle anormal) ne se règle pas avec une séance : pas de sport tant qu’un médecin ne t’a pas vu. '
        'Si c’est en cours ou intense, appelle le 15 ou le 112 maintenant.',
        session: null);
  }
  final hours = [for (final a in c.recent) if (a.intensity != null && a.intensity! >= .85) c.now.difference(a.start).inHours];
  final sinceHard = hours.isEmpty ? 999 : hours.reduce(min);
  final wk = c.recent.where((a) => c.now.difference(a.start).inDays < 7).toList();
  final footShare = wk.isEmpty ? 0.0 : wk.where((a) => !a.sport.bike).length / wk.length;

  var kind = w.kind;
  if (kind == null) {
    final v = r ?? 60;
    if (v < 50) {
      kind = SessionKind.recovery;
    } else if (v < 75 || sinceHard < 40) {
      kind = v >= 66 && sinceHard >= 40 ? SessionKind.tempo : SessionKind.endurance;
    } else {
      final vo2Recent = c.recent.any((a) => c.now.difference(a.start).inDays < 6 && (a.intensity ?? 0) >= .95);
      kind = vo2Recent ? SessionKind.sweetspot : (w.great ? SessionKind.vo2 : SessionKind.threshold);
    }
  }
  final asked = kind;
  if (kind.hardness > cap.max.hardness) kind = cap.max;

  var min_ = w.minutes ??
      switch (kind) { SessionKind.recovery => 45, SessionKind.long => 180, SessionKind.endurance || SessionKind.explore => 90, SessionKind.rest => 0, _ => 75 };
  if (kind == SessionKind.recovery) min_ = min(min_, 60);
  if (min_ < 45 && min_ > 0 && kind.hardness >= SessionKind.sweetspot.hardness && w.sport?.bike != true) kind = SessionKind.endurance;

  // Choix du sport : le vélo d'abord, le pied quand il sert mieux l'objectif du jour.
  final wx = w.tomorrow ? null : c.weather;
  Sport sport;
  String reason;
  final legsPain = _legs.contains(w.painWhere);
  if (kind == SessionKind.rest) {
    sport = Sport.walk;
    reason = 'Le repos fait partie du plan : c’est là que ton corps transforme l’entraînement en watts.';
  } else if (w.sport != null && !(w.sport!.bike && w.noBike)) {
    sport = w.sport!;
    reason = sport.bike ? 'Le vélo reste le meilleur levier pour progresser.' : 'Bonne idée pour varier : le cardio travaille sans ajouter de volume sur la selle.';
    if (sport.running && (tired || cap.max.hardness <= 1)) {
      sport = Sport.walk;
      reason = 'Courir taperait dans des jambes déjà entamées. La marche fait circuler le sang sans rien leur coûter.';
    }
  } else if (kind == SessionKind.recovery && (tired || (r ?? 60) < 50 || w.pain > 0)) {
    sport = Sport.walk;
    reason = 'Tes jambes ont besoin de circulation, pas de charge. Une marche accélère la récupération, et tu seras plus fort à la prochaine sortie vélo.';
  } else if (wx != null && (wx.icy || wx.rough) || w.noBike || min_ <= 45) {
    sport = tired || legsPain ? Sport.walk : Sport.run;
    reason = w.noBike
        ? 'Sans vélo, on garde le moteur en route autrement.'
        : wx != null && (wx.icy || wx.rough)
            ? 'Météo : ${wx.icy ? 'risque de verglas (${wx.temp.round()} °C)' : 'vent à ${wx.wind.round()} km/h'}. À pied, tu travailles sans te mettre en danger.'
            : 'En $min_ min, le temps de te préparer et de sortir de la ville mange la séance de vélo. ${sport == Sport.run ? 'Un footing donne plus de cardio à la minute.' : 'Une marche rapide est plus rentable.'}';
  } else if (kind == SessionKind.explore || (wx != null && wx.wind >= 32 && kind.hardness <= 3)) {
    sport = Sport.mtb;
    reason = kind == SessionKind.explore ? 'Le VTT est parfait pour découvrir : relances, pilotage, et moins de voitures.' : 'Avec ${wx!.wind.round()} km/h de vent, tu seras mieux abrité en forêt.';
  } else {
    sport = Sport.road;
    reason = switch (kind) {
      SessionKind.vo2 => 'Les efforts courts et durs relèvent ton plafond : c’est ce qui fait monter la FTP ensuite.',
      SessionKind.threshold => 'Travailler juste au seuil est le chemin le plus direct vers plus de watts en montée.',
      SessionKind.sweetspot => 'Le sweet spot donne presque le bénéfice du seuil, avec moins de fatigue à payer demain.',
      SessionKind.tempo => 'Du tempo pour entretenir ta puissance sans entamer la récupération.',
      _ => 'L’endurance construit ta base : tu tiendras les mêmes watts avec un cœur plus lent.',
    };
  }
  if (wx != null && wx.icy && sport.bike) fait.add('Attention, ${wx.temp.round()} °C : risque de verglas à l’ombre.');
  if (wx != null && wx.wet && kind != SessionKind.rest) fait.add('Pluie probable (${wx.rainProb} %) : prévois une veste et des pneus un peu moins gonflés.');
  if (footShare > .5 && !sport.bike && kind != SessionKind.rest && kind != SessionKind.recovery) fait.add('Tu as fait plus de pied que de vélo cette semaine : la prochaine sera sur la selle.');

  if (sport.running && !(kind == SessionKind.recovery || kind == SessionKind.endurance) && w.kind == null) kind = SessionKind.endurance;
  final s = makeSession(sport: sport, kind: kind, minutes: min_, day: day, why: reason, ctx: c), fav = matchFavorite(c, s);
  if (fav != null) {
    s.routeId = fav.id;
    s.distanceKm = fav.distance / 1000;
    s.gainM = fav.gain.round();
  }

  final intro = StringBuffer();
  if (r != null) {
    intro.write('Forme $r/100${c.load != null ? ', TSB ${c.load!.tsb >= 0 ? '+' : '−'}${c.load!.tsb.abs().round()}' : ''}. ');
  } else {
    intro.write('Je n’ai pas encore assez de données, je pars donc sur du prudent. ');
  }
  if (w.kind != null && asked.hardness > kind.hardness && cap.reason != null) {
    intro.write('Tu voulais une séance « ${asked.label.toLowerCase()} », mais je la garde pour un meilleur jour : ${cap.reason}. ');
  }
  if (w.pain == 2 || w.pain == 3) intro.write('Pour ${w.painWhere == null ? 'cette douleur' : 'la douleur (${w.painWhere})'} : si elle persiste plus de quelques jours, fais-la voir. ');
  final body = [reason, ...fait, if (fav != null) 'Ton parcours « ${fav.name} » (${(fav.distance / 1000).round()} km) tombe pile.'].join(' ');
  return CoachReply('$intro$body', session: s, route: fav,
      quick: [if (kind != SessionKind.rest && kind != SessionKind.recovery) 'Plus facile', if (sport.bike) 'À pied plutôt' else 'À vélo plutôt', 'J’ai 1 h', 'Demain']);
}

/// Consignes de l'IA locale. Le moteur spécialisé a DÉJÀ décidé la séance :
/// l'IA l'explique et converse, elle ne peut ni la changer ni inventer de chiffre.
String aiPrompt(CoachContext c, {CoachReply? decision, List<String> facts = const [], bool hidden = false}) {
  final b = StringBuffer();
  String n(double? v, [int d = 0]) => v == null ? 'inconnu' : v.toStringAsFixed(d).replaceAll('.', ',');
  b.writeln('''Tu es le coach vélo de l'application Ventoux Ride, spécialiste route et VTT. Tu parles français, tu tutoies, tu es direct et chaleureux.
Règles :
- 2 à 4 phrases courtes, sans titre, sans liste, sans émoji.
- Aucun chiffre qui n'est pas écrit ci-dessous. Si tu ne sais pas, dis-le.
- Pas de diagnostic médical. Douleur qui dure : conseille un médecin.
- Reste concret et sobre : pas d'image, pas de formule toute faite, ne commence pas par « Écoute ».
- « Facile », « endurance » et « récupération » veulent dire doux, en pouvant parler. Ne les décris jamais comme intenses ou soutenus.
- N'écris que ta réponse. Ne recopie jamais ces consignes.''');
  final s = decision?.session;
  if (s != null) {
    b.writeln('''
La séance est déjà choisie et l'athlète la voit à l'écran : ne la change pas, ne la réécris pas, ne propose rien d'autre. Voici cette séance, pour ton information :
${s.title}, ${s.sport.label}${s.kind == SessionKind.rest ? '' : ', ${s.minutes} min, zone ${s.kind.label.toLowerCase()}'}${sameDay(s.day, c.now) ? ", aujourd'hui" : ', demain'}.
Raisons : ${decision!.text}
Ta tâche : réponds à ce que dit l'athlète, explique ce choix avec tes mots, donne UN conseil pratique pour cette séance.''');
  } else {
    b.writeln("\nTa tâche : réponds à la question de l'athlète, de façon concrète. Ne propose pas de séance.");
  }
  if (facts.isNotEmpty) b.writeln('\nTes fiches, source fiable, appuie-toi dessus :\n${facts.join('\n')}');
  final a = c.athlete, k = c.checkin, w = c.weather;
  b.writeln('''
L'athlète. Scores sur 100 : forme ${c.readiness.value ?? 'inconnue'}, récupération ${c.recovery.value ?? 'inconnue'}, progression ${c.progress.value ?? 'inconnue'}. Fraîcheur (TSB) ${n(c.load?.tsb)}, forme de fond (CTL) ${n(c.load?.ctl)}.
${n(a.weight)} kg, FTP ${c.ftp == null ? 'inconnue' : '${n(c.ftp)} W, soit ${n(c.ftp! / a.weight, 2)} W/kg'}.''');
  if (k != null) b.writeln('Ressenti du jour, de 1 mauvais à 5 excellent : jambes ${k.legs}, sommeil ${k.sleep}, calme ${k.stress}, envie ${k.mood}. Douleur ${['aucune', 'légère', 'gênante', 'forte'][k.pain]}.${k.note.isEmpty ? '' : ' Il a noté : « ${k.note} ».'}');
  if (w != null) b.writeln('Météo : ${w.label}, ${n(w.temp)} °C, vent ${n(w.wind)} km/h.');
  if (c.recent.isNotEmpty) {
    b.writeln('Dernières sorties : ${[for (final x in c.recent.take(5)) '${daysBetween(x.day, c.now) == 0 ? "aujourd'hui" : 'il y a ${daysBetween(x.day, c.now)} j'} ${x.sport.label.toLowerCase()} ${(x.distance / 1000).round()} km en ${x.moving ~/ 60} min'].join(' ; ')}.');
  }
  if (hidden) b.writeln('Une partie des sorties ne t’est pas montrée : ne conclus rien sur le volume.');
  return b.toString();
}

bool sameDay(DateTime a, DateTime b) => dayKey(a) == dayKey(b);

/// Nettoie la réponse du modèle : balises, gras, réflexion résiduelle.
String cleanAi(String s) => s
    .replaceAll(RegExp(r"\n\s*(SÉANCE|FICHES|ATHLÈTE|Règles :|Ta tâche|Raisons :|La séance est déjà choisie|Tes fiches)[\s\S]*$"), '')
    .replaceAll(RegExp(r'<think>[\s\S]*?(</think>|$)'), '')
    .replaceAll(RegExp(r'<[^>\n]{1,24}>'), '')
    .replaceAll(RegExp(r'[*#`]+'), '')
    .replaceAll(RegExp(r'\n{3,}'), '\n\n')
    .trim();

/// Question de fond, à laquelle répondre sans proposer de séance.
bool isNote(String q, Wish w, List<Note> facts) => isQuestion(q) && !w.medical && w.pain == 0 && (w.minutes == null || facts.isNotEmpty);
