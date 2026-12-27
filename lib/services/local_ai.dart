import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_edge_ai/flutter_edge_ai.dart';
import 'package:flutter_edge_ai_litertlm/flutter_edge_ai_litertlm.dart';

enum AiState { unsupported, absent, downloading, installed, loading, ready, failed }

/// IA de conversation exécutée dans le téléphone (Gemma 4 E2B, licence Apache 2.0).
/// Rien n'est envoyé : le réseau ne sert qu'au téléchargement du modèle.
class LocalAi extends ChangeNotifier {
  static const _c = MethodChannel('ventoux/moteur');
  static final _model = LiteRtLmModels.gemma4E2bIt.generic;
  static const sizeGb = 2.6;
  static const _file = 'gemma-4-E2B-it.litertlm';

  AiState state = AiState.absent;
  double progress = 0;
  String? message;
  bool _init = false;
  InferenceModel? _m;
  CancelToken? _cancel;
  int ram = 0;

  bool get usable => state == AiState.installed || state == AiState.ready || state == AiState.loading;

  void _set(AiState s, [String? m]) {
    state = s;
    message = m;
    notifyListeners();
  }

  Future<void> _start() async {
    if (_init) return;
    await FlutterEdgeAi.initialize(inferenceEngines: const [LiteRtLmEngine()]);
    _init = true;
  }

  Future<void> init() async {
    try {
      final d = await _c.invokeMapMethod<String, dynamic>('appareil');
      ram = (d?['ram'] as num?)?.toInt() ?? 0;
      if (d?['arm64'] != true || ((d?['sdk'] as int?) ?? 0) < 30) return _set(AiState.unsupported, 'Il faut Android 11 et un processeur 64 bits.');
      if (ram < 5.2e9) return _set(AiState.unsupported, 'Ce téléphone a ${(ram / 1e9).toStringAsFixed(0)} Go de mémoire, l’IA en demande au moins 6.');
      await _start();
      _set(await FlutterEdgeAi.isModelInstalled(_file) ? AiState.installed : AiState.absent);
    } catch (e) {
      _set(AiState.unsupported, 'IA indisponible sur ce téléphone.');
    }
  }

  Future<void> download() async {
    if (state == AiState.downloading) return;
    final d = await _c.invokeMapMethod<String, dynamic>('appareil');
    if (((d?['libre'] as num?) ?? 0) < 3.2e9) return _set(AiState.absent, 'Libère au moins 3,2 Go sur ton téléphone.');
    progress = 0;
    _cancel = CancelToken();
    _set(AiState.downloading);
    try {
      await _start();
      await FlutterEdgeAi.installModelFromCatalog(_model, foreground: true).withCancelToken(_cancel!).withProgress((p) {
        if ((p / 100 - progress).abs() < .005) return;
        progress = p / 100;
        notifyListeners();
      }).install();
      _set(AiState.installed);
    } catch (e) {
      if (kDebugMode) print(e);
      _set(AiState.absent, _cancel?.isCancelled == true ? null : 'Téléchargement interrompu. Vérifie le Wi-Fi et relance.');
    }
  }

  void cancel() => _cancel?.cancel('annulé');

  Future<void> remove() async {
    await unload();
    await FlutterEdgeAi.uninstallModel(_file);
    _set(AiState.absent);
  }

  /// Libère la mémoire quand l'appli passe en arrière-plan.
  Future<void> unload() async {
    final m = _m;
    _m = null;
    if (m != null) await m.close();
    if (state == AiState.ready) _set(AiState.installed);
  }

  Future<InferenceModel> _load() async {
    if (_m != null) return _m!;
    _set(AiState.loading);
    await _start();
    await FlutterEdgeAi.installModelFromCatalog(_model).install();
    Object? err;
    for (final b in [PreferredBackend.gpu, PreferredBackend.cpu]) {
      try {
        _m = await FlutterEdgeAi.getActiveModel(maxTokens: 4096, preferredBackend: b).timeout(const Duration(seconds: 90));
        _set(AiState.ready);
        return _m!;
      } catch (e) {
        err = e;
      }
    }
    _set(AiState.failed, 'L’IA n’a pas pu démarrer sur ce téléphone. Le coach spécialisé répond à sa place.');
    throw err!;
  }

  /// Répond mot à mot. `turns` : (estAthlète, texte), du plus ancien au plus récent.
  Stream<String> answer(String system, List<(bool, String)> turns) async* {
    final m = await _load();
    final chat = await m.openChat(systemInstruction: system, temperature: .4, topK: 30, topP: .9, maxOutputTokens: 320);
    try {
      for (final t in turns) {
        await chat.addQueryChunk(Message.text(text: t.$2, isUser: t.$1));
      }
      final b = StringBuffer();
      await for (final r in chat.generateChatResponseAsync().timeout(const Duration(seconds: 60))) {
        if (r is TextResponse) {
          b.write(r.token);
          yield b.toString();
        }
      }
    } finally {
      await chat.close();
    }
  }
}
