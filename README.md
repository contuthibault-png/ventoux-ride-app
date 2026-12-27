# Ventoux Ride

Appli Android de coaching vélo (route et VTT), avec course à pied et marche en entraînement croisé. Flutter, données 100 % locales.

## Compiler l'APK

Il faut Flutter 3.50 ou plus récent, un JDK 21 et le SDK Android (`flutter doctor` vérifie tout).

```bash
flutter pub get
flutter analyze
flutter test test/core_test.dart
flutter build apk --release --target-platform android-arm64
```

L'APK sort dans `build/app/outputs/flutter-apk/app-release.apk`. Pour l'installer sur un téléphone branché en USB (débogage USB activé) :

```bash
flutter install --release        # ou : adb install -r build/app/outputs/flutter-apk/app-release.apk
```

Sans PC : pousse sur `main` avec `[apk]` dans le message de commit, ou lance « Ventoux Ride APK » depuis l'onglet Actions. `.github/workflows/ventoux.yml` compile et dépose l'APK à signer sur la branche `apk`.

La clé de signature n'est pas dans ce dépôt. Pour signer, mets la clé et un fichier `cle.properties` (`fichier`, `alias`, `motDePasse`) dans `signing/`, dossier ignoré par git. Sans clé, l'APK est signé avec une clé de test et ne peut pas remplacer une version officielle.

## Architecture

```
lib/
  core/                 Dart pur, testé, sans dépendance à l'interface
    models.dart         activités, traces, check-in, séances, parcours, profil
    geo.dart            distances, altitude lissée, pentes, montées
    metrics.dart        NP, IF, TSS, hrTSS, rTSS, FTP, VAM, zones, dérive cardiaque
    scores.dart         CTL / ATL / TSB et les 3 scores sur 100
    coach.dart          coach hors ligne, consignes de l'IA locale, limites de sécurité
    knowledge.dart      fiches d'entraînement données au coach et à l'IA locale
    analytics.dart      courbe de puissance, volumes, tendances, tranches
    routing.dart        boucles, modification par tronçons, contrôle de chaque voie
    fit.dart            encodeur et décodeur FIT (parcours, séances, sorties)
    files.dart          GPX, TCX, CSV de l'archive Strava
    dedupe.dart         détection et fusion des doublons
  services/             état de l'appli, SQLite, zones hors ligne, IA locale, Intervals.icu, Strava, météo
  ui/                   écrans
assets/profiles/        profils BRouter stricts : road, mtb, run, trail, foot
assets/map/             fonds de carte jour et nuit, générés par tool/styles.py
android/.../java/btools moteur BRouter embarqué (licence MIT)
android/.../Moteur.kt   appel du moteur depuis l'appli
android/.../MainActivity.kt   fichiers partagés et retour OAuth Strava
test/core_test.dart     tests unitaires
test/live_test.dart     itinéraires réels sur brouter.de
```

## Formules

- **TSS** = heures × IF² × 100, avec IF = NP / FTP. Sans capteur : TRIMP de Banister ramené à 100 pour 1 h à la FC seuil. Sans FC : vitesse et D+, remplacés par l'effort ressenti s'il est saisi.
- **rTSS** : allure ajustée à la pente (Minetti 2002) rapportée à l'allure seuil.
- **CTL / ATL** : moyennes exponentielles 42 et 7 jours, tous sports. Une CTL « vélo seul » est tenue à part.
- **FTP estimée** : meilleurs efforts de 8 à 60 min sur 90 jours. Sans capteur : puissance mécanique dans les montées de plus de 5 min à plus de 4 %.
- **Forme** : fraîcheur 35, ressenti 33, récupération 22, FC de repos 10. Les poids se répartissent si une donnée manque. Une douleur plafonne le score.
- **Récupération** : fatigue restante sur 7 jours (cardio 36 h, muscles 48 h). À charge égale, la course pèse 1,4 à 1,7 fois le vélo sur les jambes.
- **Progression** : 6 semaines contre les 6 précédentes. Puissance 32, régularité 25, dérive cardiaque 18, volume vélo 17, entraînement croisé 8.

Ces pondérations sont des choix de conception, pas une norme scientifique. Elles sont regroupées dans `scores.dart`.

## Itinéraires

Le moteur [BRouter](https://github.com/abrensch/brouter) tourne dans le téléphone. Chaque zone (carré de 5°, 65 à 255 Mo) se télécharge une fois depuis brouter.de. Sans la zone, l'appli passe par le serveur public de brouter.de, plus lent. Déplacer un point ne recalcule que les deux tronçons voisins.

- **Course** : macadam et chemins stabilisés, praticables en chaussures de route.
- **Trail** : sentiers et chemins d'abord, bitume seulement pour relier.

Fond de carte : MapLibre et tuiles OpenFreeMap, sans clé. Données © OpenStreetMap.

## Coach et IA locale

Les séances (durée, intensité, repos, douleur) sont décidées par des règles dans `coach.dart`. L'IA, facultative, est Gemma 4 E2B (environ 2,6 Go, licence Apache 2.0), exécutée dans le téléphone : elle formule la réponse et répond aux questions à partir des fiches de `knowledge.dart`. Elle demande Android 11 et un processeur arm64. Sans elle, le coach répond avec ses propres textes.

## Sorties automatiques

- **iGPSPORT** : relie ton compte iGPSPORT à Intervals.icu, puis colle ta clé d'API Intervals.icu dans les réglages. La clé est chiffrée dans le téléphone. L'appli récupère les nouvelles sorties à l'ouverture.
- **Archive Strava (.zip)** : import direct, doublons fusionnés.
- **API Strava** : demande un abonnement depuis juin 2026, limite la conservation à 7 jours et interdit l'usage des données par une IA. L'appli efface donc ces traces après 7 jours et ne les montre jamais à l'IA, même locale. L'archive et les fichiers .fit ne sont pas concernés.
