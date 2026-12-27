import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive_io.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' hide Router;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/coach.dart';
import '../core/dedupe.dart';
import '../core/files.dart';
import '../core/geo.dart';
import '../core/knowledge.dart';
import '../core/metrics.dart';
import '../core/models.dart';
import '../core/routing.dart';
import '../core/scores.dart';
import 'demo.dart';
import 'intervals.dart';
import 'local_ai.dart';
import 'store.dart';
import 'strava.dart';
import 'weather.dart';
import 'zones.dart';

class ChatMsg {
  ChatMsg(this.me, this.text, {this.session, this.routeId, this.offline = true, this.quick = const [], DateTime? at, this.accepted = false, this.live = false}) : at = at ?? DateTime.now();
  final bool me;

  /// Faux quand le texte a été rédigé par l'IA locale.
  bool offline;
  String text;

  /// Réponse en cours d'écriture par l'IA locale.
  bool live;
  final Session? session;
  final String? routeId;
  final List<String> quick;
  final DateTime at;
  bool accepted;

  Map<String, dynamic> toJson() =>
      {'me': me, 'text': text, 'session': session?.toJson(), 'routeId': routeId, 'offline': offline, 'at': at.toIso8601String(), 'accepted': accepted, 'quick': quick};
  static ChatMsg fromJson(Map<String, dynamic> j) => ChatMsg(j['me'], j['text'],
      session: j['session'] == null ? null : Session.fromJson(j['session']), routeId: j['routeId'], offline: j['offline'], at: DateTime.parse(j['at']),
      accepted: j['accepted'] ?? false, quick: List<String>.from(j['quick'] ?? []));
}

class ImportReport {
  int added = 0, merged = 0, routes = 0, failed = 0;
  String? error;
  @override
  String toString() {
    final l = [
      if (added > 0) '$added sortie${added > 1 ? 's' : ''} ajoutée${added > 1 ? 's' : ''}',
      if (merged > 0) '$merged doublon${merged > 1 ? 's' : ''} fusionné${merged > 1 ? 's' : ''}',
      if (routes > 0) '$routes parcours enregistré${routes > 1 ? 's' : ''}',
      if (failed > 0) '$failed fichier${failed > 1 ? 's' : ''} illisible${failed > 1 ? 's' : ''}',
    ];
    return l.isEmpty ? (error ?? 'Rien de nouveau.') : '${l.join(', ')}.';
  }
}

class AppState extends ChangeNotifier {
  static const _chan = MethodChannel('ventoux/inbox');
  final _sec = const FlutterSecureStorage();
  late Store _db;
  late final strava = Strava(read: (k) => _sec.read(key: k), write: (k, v) => v == null ? _sec.delete(key: k) : _sec.write(key: k, value: v));
  final zones = Zones();
  final ai = LocalAi();
  late final router = Router(engine: zones);

  bool ready = false, syncing = false, thinking = false, stravaOn = false, icuOn = false;
  String? banner;
  double? importProgress;
  List<Activity> acts = [];
  List<Checkin> checkins = [];
  List<Session> sessions = [];
  List<RoutePlan> routes = [];
  List<ChatMsg> chat = [];
  Athlete athlete = Athlete();
  Map<String, dynamic> settings = {};
  Weather? weather;
  ({double lat, double lon})? pos;
  Wish _wish = Wish();

  /// Proposition à ouvrir sur la carte (demandée par le coach ou le calendrier).
  final openMap = ValueNotifier<({Session? session, RoutePlan? route})?>(null);

  // ---------- Démarrage ----------
  Future<void> init() async {
    _db = await Store.open();
    await _load();
    ready = true;
    notifyListeners();
    _chan.setMethodCallHandler((c) async => _takeInbox());
    unawaited(_takeInbox());
    unawaited(zones.init());
    unawaited(ai.init());
    unawaited(_warm());
  }

  Future<void> _load() async {
    final s = await _db.all('settings');
    settings = s.isEmpty ? {} : s.first;
    if (settings['athlete'] != null) athlete = Athlete.fromJson(settings['athlete']);
    if (settings['lat'] != null) pos = (lat: settings['lat'], lon: settings['lon']);
    acts = [for (final j in await _db.all('activity')) Activity.fromJson(j)]..sort((a, b) => b.start.compareTo(a.start));
    checkins = [for (final j in await _db.all('checkin')) Checkin.fromJson(j)];
    sessions = [for (final j in await _db.all('session')) Session.fromJson(j)];
    routes = [];
    for (final j in await _db.all('route')) {
      final t = await _db.track('route', j['id']);
      if (t != null) routes.add(RoutePlan.fromJson(j, decodeTrack(t)));
    }
    routes.sort((a, b) => b.created.compareTo(a.created));
    chat = [for (final j in await _db.all('chat')) ChatMsg.fromJson(j)]..sort((a, b) => a.at.compareTo(b.at));
    _dirty();
  }

  Future<void> _warm() async {
    stravaOn = await strava.connected;
    icuOn = await _sec.read(key: 'icu_key') != null;
    // Nettoyage de la 1.0 : les clés des IA en ligne ne servent plus.
    for (final k in ['claude', 'openai', 'gemini']) {
      await _sec.delete(key: 'key_$k');
    }
    if (settings['moteur'] != 2) {
      if (acts.isNotEmpty) await recompute();
      await saveSettings({'moteur': 2});
    }
    // Les conditions de Strava limitent la conservation des données d'API à 7 jours :
    // on efface les traces détaillées, elles se rechargent à l'ouverture d'une sortie.
    for (final a in acts) {
      if (a.stravaApiOnly && a.hasTrack && a.fetchedAt != null && DateTime.now().difference(a.fetchedAt!).inDays >= 7) {
        a.hasTrack = false;
        await _db.dropTrack('activity', a.id);
        await _putAct(a);
      }
    }
    if (pos != null) weather = await fetchWeather(pos!.lat, pos!.lon);
    notifyListeners();
    await autoSync();
    final last = DateTime.tryParse(settings['stravaSync'] ?? '');
    if (stravaOn && (last == null || DateTime.now().difference(last).inHours >= 6)) await syncStrava(quiet: true);
  }

  Future<void> saveSettings([Map<String, dynamic> m = const {}]) async {
    settings.addAll(m);
    settings['athlete'] = athlete.toJson();
    await _db.put('settings', 'main', settings);
    _dirty();
    notifyListeners();
  }

  // ---------- Valeurs calculées (mises en cache) ----------
  List<DayLoad>? _load0;
  ({double watts, bool sensor})? _ftpEst;
  Score? _rec, _rdy, _prg;
  DateTime _stamp = DateTime(2000);

  void _dirty() {
    _load0 = null;
    _stamp = DateTime(2000);
  }

  void _compute() {
    final now = DateTime.now();
    if (now.difference(_stamp).inMinutes < 10 && dayKey(now) == dayKey(_stamp) && _load0 != null) return;
    _stamp = now;
    _ftpEst = estimateFtp(acts, now);
    _load0 = loadSeries(acts, dayOf(now));
    final c = _load0!.isEmpty ? 0.0 : _load0!.last.ctl;
    _rec = recoveryScore(acts, c, now, checkin: today);
    _rdy = readinessScore(load: _load0!, recovery: _rec!, checkin: today, history: checkins, hasData: acts.isNotEmpty);
    _prg = progressScore(acts, _load0!, now, athlete.weight);
    if (acts.isEmpty) _rec = Score(null, [], missing: 'Importe tes sorties pour suivre ta récupération.');
  }

  List<DayLoad> get load {
    _compute();
    return _load0!;
  }

  Score get recovery {
    _compute();
    return _rec!;
  }

  Score get readiness {
    _compute();
    return _rdy!;
  }

  Score get progress {
    _compute();
    return _prg!;
  }

  ({double watts, bool sensor})? get ftpEstimate {
    _compute();
    return _ftpEst;
  }

  /// FTP utilisée : saisie manuelle, sinon estimation, sinon null.
  double? get ftp => athlete.ftp?.toDouble() ?? ftpEstimate?.watts;
  double get _ftpCalc => ftp ?? athlete.weight * 2.8;
  Checkin? get today => checkins.where((c) => dayKey(c.day) == dayKey(DateTime.now())).firstOrNull;
  bool get isDemo => acts.any((a) => a.sources.contains(Source.demo));
  List<RoutePlan> get favorites => routes.where((r) => r.favorite).toList();

  Map<Sport, double> speeds() {
    final o = <Sport, double>{};
    for (final s in Sport.values) {
      final l = acts.where((a) => a.sport == s && a.moving > 900 && a.distance > 500).take(15).toList();
      if (l.length >= 3) o[s] = l.fold(0.0, (x, a) => x + a.distance) / l.fold(0, (x, a) => x + a.moving) * 3.6;
    }
    return o;
  }

  /// `ai` : sans les données de l'API Strava, dont les conditions interdisent tout usage par une IA.
  CoachContext coachContext({bool ai = false}) {
    final now = DateTime.now();
    var a = acts, l = load, rdy = readiness, rec = recovery, prg = progress, f = ftp;
    if (ai && acts.any((x) => x.stravaApiOnly)) {
      a = acts.where((x) => !x.stravaApiOnly).toList();
      l = loadSeries(a, dayOf(now));
      rec = a.isEmpty ? Score(null, []) : recoveryScore(a, l.last.ctl, now, checkin: today);
      rdy = a.isEmpty && today == null
          ? Score(null, [])
          : readinessScore(load: l, recovery: rec, checkin: today, history: checkins, hasData: a.isNotEmpty);
      prg = progressScore(a, l, now, athlete.weight);
      f = athlete.ftp?.toDouble() ?? estimateFtp(a, now)?.watts;
    }
    return CoachContext(
        readiness: rdy, recovery: rec, progress: prg, load: l.isEmpty ? null : l.last, athlete: athlete, ftp: f,
        recent: a.where((x) => now.difference(x.start).inDays < 21).toList(), now: now, checkin: today, weather: weather, favorites: favorites,
        speeds: ai ? const {} : speeds(), planned: sessions.where((s) => !s.day.isBefore(dayOf(now)) && !s.done).toList()..sort((x, y) => x.day.compareTo(y.day)));
  }

  // ---------- Activités ----------
  Future<void> _putAct(Activity a, {List<Pt>? track}) =>
      _db.put('activity', a.id, a.toJson(), track: track == null || track.isEmpty ? null : encodeTrack(track));

  Future<List<Pt>> trackOf(Activity a) async {
    final t = await _db.track('activity', a.id);
    if (t != null) return decodeTrack(t);
    if (a.stravaId != null && stravaOn) {
      final p = await strava.streams(a.stravaId!);
      if (p.length > 5) {
        await _enrichAndSave(a, p);
        notifyListeners();
      }
      return p;
    }
    return [];
  }

  Future<void> _enrichAndSave(Activity a, List<Pt> p) async {
    final ath = athlete, f = _ftpCalc;
    final (b, t) = await Isolate.run(() {
      final c = Activity.fromJson(a.toJson());
      enrich(c, p, ath, f);
      return (c.toJson(), encodeTrack(p));
    });
    final n = Activity.fromJson(b)
      ..hasTrack = true
      ..fetchedAt = a.stravaApiOnly ? DateTime.now() : a.fetchedAt;
    applyRpe(n);
    final i = acts.indexWhere((x) => x.id == a.id);
    if (i >= 0) acts[i] = n;
    await _db.put('activity', n.id, n.toJson(), track: t);
    _dirty();
  }

  /// Ajoute ou fusionne avec un doublon existant. Vrai si nouvelle.
  Future<bool> _add(Activity a, List<Pt> p) async {
    final dup = acts.where((x) => sameActivity(x, a)).firstOrNull;
    if (dup == null) {
      acts.add(a);
      await _putAct(a, track: p);
      return true;
    }
    final keepNew = richness(a) > richness(dup), m = mergeActivities(dup, a);
    acts.remove(dup);
    acts.add(m);
    if (keepNew) {
      await _db.delete('activity', dup.id);
      await _putAct(m, track: p);
    } else {
      await _putAct(m);
    }
    return false;
  }

  void _sorted() {
    acts.sort((a, b) => b.start.compareTo(a.start));
    _dirty();
    _matchSessions();
    notifyListeners();
  }

  /// Une séance prévue est cochée quand une activité du même sport tombe le même jour.
  void _matchSessions() {
    for (final s in sessions) {
      if (!s.done && acts.any((a) => a.day == s.day && (a.sport == s.sport || a.sport.bike && s.sport.bike) && a.moving > s.minutes * 30)) {
        s.done = true;
        unawaited(_db.put('session', s.id, s.toJson()));
      }
    }
  }

  Future<ImportReport> importFiles(List<({String name, String path})> files) async {
    final rep = ImportReport();
    importProgress = 0;
    notifyListeners();
    try {
      for (var i = 0; i < files.length; i++) {
        final f = files[i];
        try {
          final h = await File(f.path).openRead(0, 4).expand((x) => x).toList();
          if (h.length > 1 && h[0] == 0x50 && h[1] == 0x4B) {
            await _importZip(f.path, rep);
          } else {
            await _importOne(f.name, await File(f.path).readAsBytes(), rep);
          }
        } catch (e) {
          rep.failed++;
          rep.error = e is FormatException ? e.message : 'Fichier illisible.';
        }
        importProgress = (i + 1) / files.length;
        notifyListeners();
      }
    } finally {
      importProgress = null;
      _sorted();
    }
    return rep;
  }

  Future<void> _importOne(String name, Uint8List bytes, ImportReport rep, {({String id, String name, Sport? sport})? meta, bool icu = false}) async {
    final ath = athlete, f = _ftpCalc;
    final base = name.split('/').last.replaceAll(RegExp(r'\.(fit|gpx|tcx)(\.gz)?$', caseSensitive: false), '');
    final (act, pts, plan) = await Isolate.run(() {
      final x = parseAny(bytes);
      if (!x.hasTime || x.start == null || (x.pts.isNotEmpty && x.pts.last.t <= 0)) {
        // Pas d'horodatage : c'est un parcours à suivre, pas une sortie.
        final p = x.pts.where((q) => q.hasPos).toList();
        if (p.length < 2) throw const FormatException('Trace vide.');
        return (null, encodeTrack(p), {'name': x.name ?? base, 'sport': x.sport.name, 'distance': p.last.dist, 'gain': totalGain(smoothEle(p, window: 100), eps: 3)});
      }
      final sp = meta?.sport ?? x.sport;
      final a = Activity(
          id: 'f${x.start!.millisecondsSinceEpoch}_${sp.name}', name: (meta?.name.isNotEmpty ?? false) ? meta!.name : x.name ?? base, sport: sp, start: x.start!, stravaId: icu ? null : meta?.id, intervalsId: icu ? meta?.id : null,
          sources: {icu ? Source.intervals : meta == null ? Source.file : Source.stravaArchive}, gain: x.gain ?? 0, kcal: x.kcal, moving: x.moving ?? 0, elapsed: x.moving ?? 0,
          distance: x.distance ?? 0, avgHr: x.avgHr, avgPower: x.avgPower);
      enrich(a, x.pts, ath, f);
      a.hasTrack = x.pts.length > 5;
      return (a.toJson(), encodeTrack(x.pts), null);
    });
    if (plan != null) {
      await saveRoute(RoutePlan(id: 'r${DateTime.now().microsecondsSinceEpoch}', name: plan['name'] as String, sport: Sport.parse(plan['sport'] as String),
          pts: decodeTrack(pts), distance: plan['distance'] as double, gain: plan['gain'] as double, imported: true, favorite: true));
      rep.routes++;
      return;
    }
    await _add(Activity.fromJson(act!), decodeTrack(pts)) ? rep.added++ : rep.merged++;
  }

  /// Archive complète Strava (ou tout .zip contenant des .fit/.gpx/.tcx).
  Future<void> _importZip(String path, ImportReport rep) async {
    final input = InputFileStream(path);
    try {
      final z = ZipDecoder().decodeStream(input);
      final csv = z.files.where((f) => f.name.endsWith('activities.csv')).firstOrNull;
      final idx = csv == null ? <String, ({String id, String name, Sport? sport})>{} : readArchiveIndex(utf8.decode(csv.readBytes()!, allowMalformed: true));
      final l = z.files.where((f) => f.isFile && RegExp(r'\.(fit|gpx|tcx)(\.gz)?$', caseSensitive: false).hasMatch(f.name)).toList();
      for (var i = 0; i < l.length; i++) {
        final k = l[i].name.contains('activities/') ? l[i].name.substring(l[i].name.indexOf('activities/')) : l[i].name;
        final m = idx[k];
        if (m != null && m.sport == null) continue; // natation, musculation...
        try {
          await _importOne(l[i].name, l[i].readBytes()!, rep, meta: m);
        } catch (_) {
          rep.failed++;
        }
        if (i % 5 == 0) {
          importProgress = i / l.length;
          notifyListeners();
        }
      }
      if (l.isEmpty) rep.error = 'Aucune sortie dans cette archive.';
    } finally {
      input.closeSync();
    }
  }

  Future<void> deleteActivity(Activity a) async {
    acts.removeWhere((x) => x.id == a.id);
    await _db.delete('activity', a.id);
    _sorted();
  }

  Future<void> setRpe(Activity a, int v) async {
    a.rpe = v;
    applyRpe(a);
    await _putAct(a);
    _dirty();
    notifyListeners();
  }

  Future<void> setSport(Activity a, Sport s) async {
    final t = await _db.track('activity', a.id);
    a
      ..sport = s
      ..avgPower = s.bike ? a.avgPower : null
      ..np = s.bike ? a.np : null;
    if (t != null) {
      await _enrichAndSave(a, decodeTrack(t));
    } else {
      estimateSummary(a, athlete, _ftpCalc);
      await _putAct(a);
    }
    _dirty();
    notifyListeners();
  }

  /// Recalcule tout l'historique après un changement de profil (FTP, FC, poids).
  Future<void> recompute() async {
    final l = [...acts];
    for (var i = 0; i < l.length; i++) {
      final t = await _db.track('activity', l[i].id);
      if (t != null) {
        await _enrichAndSave(l[i], decodeTrack(t));
      } else if (!l[i].detailed) {
        estimateSummary(l[i], athlete, _ftpCalc);
        applyRpe(l[i]);
        await _putAct(l[i]);
      }
      if (i % 8 == 0) {
        importProgress = i / l.length;
        notifyListeners();
      }
    }
    importProgress = null;
    _dirty();
    notifyListeners();
  }

  Future<void> loadDemo() async {
    importProgress = 0;
    notifyListeners();
    final ath = athlete, now = DateTime.now();
    final l = await Isolate.run(() => [
          for (final (a, p) in demoActivities(now)) () {
            enrich(a, p, ath, 240);
            a.hasTrack = true;
            return (a.toJson(), encodeTrack(p));
          }()
        ]);
    for (final (j, t) in l) {
      final a = Activity.fromJson(j);
      acts.add(a);
      await _db.put('activity', a.id, j, track: t);
    }
    importProgress = null;
    _sorted();
  }

  Future<void> clearDemo() async {
    for (final a in acts.where((a) => a.sources.contains(Source.demo)).toList()) {
      await _db.delete('activity', a.id);
      acts.remove(a);
    }
    _sorted();
  }

  Future<void> wipe() async {
    await strava.disconnect();
    await _sec.deleteAll();
    icuOn = false;
    for (final k in ['settings', 'activity', 'checkin', 'session', 'route', 'chat']) {
      await _db.clear(k);
    }
    athlete = Athlete();
    stravaOn = false;
    await _load();
    notifyListeners();
  }

  Future<String> backupPath() async => Store.path();
  Future<void> restore(String path) async {
    final h = await File(path).openRead(0, 15).expand((x) => x).toList();
    if (String.fromCharCodes(h) != 'SQLite format 3') throw const FormatException('Ce fichier n’est pas une sauvegarde Ventoux Ride.');
    final cur = await Store.path(), old = '$cur.avant';
    await _db.close();
    await File(cur).copy(old);
    try {
      await File(path).copy(cur);
      _db = await Store.open();
      await _load();
    } catch (_) {
      await File(old).copy(cur);
      _db = await Store.open();
      await _load();
      throw const FormatException('Sauvegarde illisible : tes données actuelles sont intactes.');
    }
    notifyListeners();
  }

  // ---------- Boîte de réception Android (partages, retour OAuth) ----------
  Future<void> _takeInbox() async {
    try {
      final m = await _chan.invokeMapMethod<String, dynamic>('take');
      if (m == null) return;
      final link = m['link'] as String?;
      if (link != null) {
        try {
          await strava.exchange(Uri.parse(link));
          stravaOn = true;
          await syncStrava();
        } on StravaException catch (e) {
          _say(e.message);
        }
      }
      final f = [for (final x in (m['files'] as List? ?? [])) (name: '${x['name']}', path: '${x['path']}')];
      if (f.isNotEmpty) {
        _say('${await importFiles(f)}');
        for (final x in f) {
          unawaited(File(x.path).delete().then((_) {}, onError: (_) {}));
        }
      }
    } on MissingPluginException {
      return;
    }
  }

  void _say(String s) {
    banner = s;
    notifyListeners();
  }

  void clearBanner() => banner = null;

  // ---------- Strava ----------
  Future<void> connectStrava(String id, String secret) async {
    final st = List.generate(24, (_) => 'abcdefghijklmnopqrstuvwxyz0123456789'[Random.secure().nextInt(36)]).join();
    await _sec.write(key: 'strava_id', value: id.trim());
    await _sec.write(key: 'strava_secret', value: secret.trim());
    await _sec.write(key: 'strava_state', value: st);
    await launchUrl(strava.authorizeUrl(id.trim(), st), mode: LaunchMode.externalApplication);
  }

  Future<void> disconnectStrava() async {
    await strava.disconnect();
    stravaOn = false;
    for (final a in acts.where((a) => a.stravaApiOnly).toList()) {
      acts.remove(a);
      await _db.delete('activity', a.id);
    }
    _sorted();
  }

  Future<void> syncStrava({bool quiet = false}) async {
    if (syncing) return;
    syncing = true;
    notifyListeners();
    var added = 0;
    try {
      final l = await strava.activities(DateTime.now().subtract(const Duration(days: 365)));
      for (final a in l) {
        final ex = acts.where((x) => sameActivity(x, a)).firstOrNull;
        if (ex == null) {
          estimateSummary(a, athlete, _ftpCalc);
          acts.add(a);
          added++;
          await _putAct(a);
        } else if (ex.stravaApiOnly) {
          if (!ex.hasTrack) ex.fetchedAt = DateTime.now();
          ex.name = a.name;
          await _putAct(ex);
        } else if (ex.stravaId == null || !ex.sources.contains(Source.stravaApi)) {
          mergeActivities(ex, a);
          await _putAct(ex);
        }
      }
      _sorted();
      // Traces détaillées des sorties récentes, sans dépasser le quota Strava.
      for (final a in acts.where((a) => a.stravaApiOnly && !a.detailed && DateTime.now().difference(a.start).inDays < 90).take(40).toList()) {
        final p = await strava.streams(a.stravaId!);
        if (p.length > 5) await _enrichAndSave(a, p);
      }
      await saveSettings({'stravaSync': DateTime.now().toIso8601String()});
      if (!quiet || added > 0) banner = added > 0 ? '$added nouvelle${added > 1 ? 's' : ''} sortie${added > 1 ? 's' : ''} Strava.' : 'Strava est à jour.';
    } on StravaException catch (e) {
      if (!quiet) banner = e.message;
    } catch (_) {
      if (!quiet) banner = 'Strava injoignable. Vérifie ta connexion.';
    } finally {
      syncing = false;
      _sorted();
    }
  }

  // ---------- Intervals.icu (sorties iGPSPORT automatiques) ----------
  Future<void> connectIcu(String key) async {
    await Intervals(key.trim()).list(DateTime.now().subtract(const Duration(days: 7)));
    await _sec.write(key: 'icu_key', value: key.trim());
    icuOn = true;
    notifyListeners();
    unawaited(syncIcu());
  }

  Future<void> disconnectIcu() async {
    await _sec.delete(key: 'icu_key');
    icuOn = false;
    await saveSettings({'icuSync': null});
  }

  DateTime? _lastAuto;

  /// Appelé à l'ouverture et à chaque retour dans l'appli.
  Future<void> autoSync() async {
    if (!icuOn || (_lastAuto != null && DateTime.now().difference(_lastAuto!).inMinutes < 10)) return;
    _lastAuto = DateTime.now();
    await syncIcu(quiet: true);
  }

  Future<void> syncIcu({bool quiet = false}) async {
    final key = await _sec.read(key: 'icu_key');
    if (key == null || syncing) return;
    syncing = true;
    notifyListeners();
    final rep = ImportReport();
    var strava = 0;
    try {
      final last = DateTime.tryParse(settings['icuSync'] ?? ''), now = DateTime.now();
      final icu = Intervals(key), seen = {...List<String>.from(settings['icuSeen'] ?? [])};
      final l = await icu.list(last == null ? now.subtract(const Duration(days: 730)) : last.subtract(const Duration(days: 10)));
      final todo = l.where((x) => x.sport != null && !seen.contains(x.id)).toList();
      for (final (i, x) in todo.indexed) {
        if (x.strava) {
          strava++;
          seen.add(x.id);
          continue;
        }
        final b = await icu.file(x.id);
        if (b != null) {
          try {
            await _importOne('${x.name}.fit', b, rep, meta: (id: x.id, name: x.name, sport: x.sport), icu: true);
          } catch (_) {
            rep.failed++;
          }
        }
        seen.add(x.id);
        if (todo.length > 5) {
          importProgress = (i + 1) / todo.length;
          notifyListeners();
        }
        if (i % 10 == 9) await saveSettings({'icuSeen': seen.toList()});
      }
      await saveSettings({'icuSync': now.toIso8601String(), 'icuSeen': seen.toList().reversed.take(4000).toList()});
      if (rep.added > 0) {
        banner = '${rep.added} nouvelle${rep.added > 1 ? 's' : ''} sortie${rep.added > 1 ? 's' : ''} iGPSPORT.';
      } else if (!quiet) {
        banner = strava > 0 ? 'Rien de neuf. $strava sortie${strava > 1 ? 's' : ''} venant de Strava ignorée${strava > 1 ? 's' : ''} : Intervals.icu ne peut pas les transmettre.' : 'Tes sorties sont à jour.';
      }
    } on IntervalsException catch (e) {
      if (!quiet) banner = e.message;
    } catch (_) {
      if (!quiet) banner = 'Synchronisation interrompue. Réessaie dans un instant.';
    } finally {
      importProgress = null;
      syncing = false;
      _sorted();
    }
  }

  // ---------- Check-in, séances, parcours ----------
  Future<void> saveCheckin(Checkin c) async {
    checkins.removeWhere((x) => dayKey(x.day) == dayKey(c.day));
    checkins.add(c);
    await _db.put('checkin', dayKey(c.day), c.toJson());
    if (c.restHr != null) athlete.hrRest = min(athlete.hrRest, c.restHr!);
    _dirty();
    notifyListeners();
  }

  Future<void> saveSession(Session s) async {
    sessions.removeWhere((x) => x.id == s.id);
    sessions.add(s);
    await _db.put('session', s.id, s.toJson());
    notifyListeners();
  }

  Future<void> deleteSession(Session s) async {
    sessions.removeWhere((x) => x.id == s.id);
    await _db.delete('session', s.id);
    notifyListeners();
  }

  Future<void> saveRoute(RoutePlan r) async {
    routes.removeWhere((x) => x.id == r.id);
    routes.insert(0, r);
    await _db.put('route', r.id, r.toJson(), track: encodeTrack(r.pts));
    notifyListeners();
  }

  Future<void> deleteRoute(RoutePlan r) async {
    routes.removeWhere((x) => x.id == r.id);
    await _db.delete('route', r.id);
    notifyListeners();
  }

  // ---------- Position ----------
  Future<({double lat, double lon})?> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) throw 'Active la localisation du téléphone.';
      var p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) throw 'Autorise la localisation pour partir de ta position.';
      final x = await Geolocator.getLastKnownPosition();
      final fresh = x != null && DateTime.now().difference(x.timestamp).inMinutes < 5;
      final q = fresh ? x : await Geolocator.getCurrentPosition(locationSettings: const LocationSettings(timeLimit: Duration(seconds: 20)));
      pos = (lat: q.latitude, lon: q.longitude);
      await saveSettings({'lat': q.latitude, 'lon': q.longitude});
      if (weather == null) unawaited(fetchWeather(q.latitude, q.longitude).then((w) {
        weather = w;
        notifyListeners();
      }));
      return pos;
    } on String catch (e) {
      _say(e);
    } catch (_) {
      _say('Position introuvable. Appuie sur la carte pour choisir le départ.');
    }
    return null;
  }

  // ---------- Coach ----------
  Future<void> _push(ChatMsg m) async {
    chat.add(m);
    await _db.put('chat', m.at.microsecondsSinceEpoch.toString(), m.toJson());
    notifyListeners();
  }

  Future<void> resetChat() async {
    chat = [];
    _wish = Wish();
    await _db.clear('chat');
    notifyListeners();
  }

  Future<void> ask(String text) async {
    if (thinking) return;
    final prev = chat.lastOrNull;
    if (prev == null || DateTime.now().difference(prev.at).inHours >= 4) _wish = Wish();
    final w = parseWish(text), last = chat.reversed.where((m) => m.session != null).firstOrNull?.session;
    if (last != null) adjustWish(w, text, last);
    final facts = findNotes(text), note = isNote(text, w, facts);
    // « Que manger pour 4 h ? » ne fixe pas la durée de la prochaine séance.
    if (!note) _wish.merge(w);
    thinking = true;
    await _push(ChatMsg(true, text));
    try {
      final CoachReply r;
      if (note && facts.isNotEmpty) {
        r = CoachReply(facts.first.text, quick: const ['Que faire aujourd’hui ?', 'J’ai 1 h']);
      } else if (note && ai.usable) {
        r = CoachReply('');
      } else {
        final x = localCoach(coachContext(), _wish);
        r = _wish.empty
            ? CoachReply('${x.text} Dis-moi ton temps disponible et l’état de tes jambes, j’ajusterai.', session: x.session, route: x.route, quick: const ['J’ai 35 min', 'J’ai 1h30', 'Jambes lourdes', 'En pleine forme'])
            : x;
      }
      final useAi = ai.usable && !_wish.medical && (note || _wish.pain == 0) && w.pain == 0, hidden = acts.any((a) => a.stravaApiOnly);
      final m = ChatMsg(false, r.text, session: r.session, routeId: r.route?.id, quick: r.quick, live: useAi);
      await _push(m);
      if (useAi) await _aiText(m, r, facts, hidden);
    } finally {
      _wish.medical = false;
      thinking = false;
      notifyListeners();
    }
  }

  /// L'IA locale rédige la réponse ; la séance, elle, est déjà affichée.
  Future<void> _aiText(ChatMsg m, CoachReply r, List<Note> facts, bool hidden) async {
    final expert = m.text;
    m.text = '';
    notifyListeners();
    try {
      final c = coachContext(ai: true);
      // Si une partie des données vient de l'API Strava, la décision est refaite sans elles pour l'IA.
      final d = hidden && r.session != null ? localCoach(c, _wish) : r;
      final past = chat.sublist(0, chat.length - 1).where((x) => x.me || !hidden || !x.offline).toList();
      final turns = [for (final x in past.skip(max(0, past.length - 7))) (x.me, x.text)];
      while (turns.isNotEmpty && !turns.first.$1) {
        turns.removeAt(0);
      }
      // Séance différente sans les données Strava : l'IA n'a pas le droit de la commenter.
      if (hidden && d.session?.title != r.session?.title) throw StateError('strava');
      await for (final t in ai.answer(aiPrompt(c, decision: d, facts: [for (final f in facts) '${f.title} : ${f.text}'], hidden: hidden), turns)) {
        m.text = cleanAi(t);
        notifyListeners();
      }
      if (m.text.length < 12) throw StateError('vide');
      m.offline = false;
    } catch (_) {
      m.text = expert.isEmpty ? 'Je n’ai pas de fiche sur ce sujet. Pose-moi une question sur l’entraînement, la récupération, la nutrition ou ton matériel.' : expert;
      m.offline = true;
    }
    m.live = false;
    await _db.put('chat', m.at.microsecondsSinceEpoch.toString(), m.toJson());
  }

  Future<void> accept(ChatMsg m) async {
    m.accepted = true;
    await _db.put('chat', m.at.microsecondsSinceEpoch.toString(), m.toJson());
    await saveSession(m.session!);
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child}) : super(notifier: state);
  static AppState of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
  static AppState read(BuildContext c) => c.getInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
