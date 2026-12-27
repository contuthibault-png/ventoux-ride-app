import 'coach.dart';

/// Fiches du coach : le savoir vélo embarqué. Servent de réponse directe hors IA,
/// et de source à l'IA locale pour qu'elle réponde juste.
class Note {
  const Note(this.title, this.keys, this.text);
  final String title, keys, text;
}

const notes = [
  Note('FTP', r'\bftp\b|puissance (seuil|critique)', 'La FTP est la puissance que tu peux tenir environ une heure. Elle sert à calibrer tes zones. On l’estime à 95 % de ton meilleur effort de 20 min, ou d’après une longue montée régulière. Refais un test toutes les 6 à 8 semaines, frais, après un bon échauffement.'),
  Note('Augmenter sa FTP', r'(augment|monter|progress|amelior).*(ftp|seuil|watt|puissance)|gagner des watts', 'Pour gagner des watts : beaucoup d’endurance facile, plus deux séances dures par semaine. Alterne sweet spot ou seuil (2 à 3 fois 15 min) et VO₂max (5 fois 3 min). Garde 48 h entre deux séances dures et une semaine allégée toutes les 3 à 4 semaines.'),
  Note('Zones', r'\bzones?\b|\bz[1-7]\b', 'Zones de puissance, en % de FTP : Z1 récup sous 55, Z2 endurance 55 à 75, Z3 tempo 76 à 90, Z4 seuil 91 à 105, Z5 VO₂max 106 à 120. En Z2 tu dois pouvoir parler en phrases complètes.'),
  Note('Sweet spot', r'sweet ?spot', 'Le sweet spot, c’est 88 à 94 % de FTP. Il donne presque les bénéfices du seuil pour moins de fatigue. Classique : 2 à 3 blocs de 12 à 20 min, 5 min de récup.'),
  Note('Endurance', r'endurance|foncier|\bz2\b|rouler (lent|facile)', 'Rouler facile développe le réseau de capillaires, l’utilisation des graisses et la résistance à la fatigue. Environ 80 % du temps devrait être facile. L’erreur courante est de rouler trop vite les jours faciles et pas assez fort les jours durs.'),
  Note('VO₂max', r'vo ?2|\bpma\b|30.?30', 'La VO₂max est ton plafond aérobie. On la travaille par 3 à 5 min à 106 à 120 % de FTP, récup égale à l’effort, ou en 30/30. Une séance par semaine suffit, jamais les jambes lourdes.'),
  Note('TSB et fraîcheur', r'\btsb\b|fraicheur|\bctl\b|\batl\b|charge', 'CTL : charge moyenne sur 42 jours, ta forme de fond. ATL : 7 jours, ta fatigue. TSB = CTL moins ATL. Entre −10 et −30 tu construis. Sous −30, risque de surmenage. Entre +5 et +20, tu es frais pour un objectif.'),
  Note('TSS', r'\btss\b', 'Le TSS mesure la charge d’une sortie : 100 correspond à une heure à fond au seuil. Sous 150 tu récupères en un jour, de 150 à 300 en deux, au-delà il faut plusieurs jours.'),
  Note('Dérive cardiaque', r'derive|decouplage', 'La dérive cardiaque compare tes watts par battement entre la première et la seconde moitié. Sous 5 %, ta base d’endurance est solide pour cette durée. Au-dessus de 8 %, allonge les sorties faciles, bois plus et surveille la chaleur.'),
  Note('Récupération', r'recup|courbatur|repos', 'La progression se fait au repos. Priorités : 7 à 9 h de sommeil, glucides et 20 à 30 g de protéines dans les deux heures après une grosse sortie, puis bouger doucement le lendemain. Marche ou vélo très facile valent mieux que rien.'),
  Note('Surentraînement', r'surentrain|surmen|trop (fatigue|d.entrainement)|epuise', 'Signaux d’alerte : performance en baisse, FC de repos en hausse de plus de 5 à 7 battements, sommeil et humeur dégradés pendant plusieurs jours. Coupe 3 à 5 jours. Si ça ne passe pas en deux semaines, vois un médecin.'),
  Note('Manger sur le vélo', r'manger|glucide|gel\b|barre|ravito|nutrition|fringale|hypoglyc', 'Au-delà de 90 min : 30 à 60 g de glucides par heure, jusqu’à 90 g sur les longues sorties intenses si ton ventre y est habitué. Commence dès les 30 premières minutes. La fringale prévient trop tard. Le repas d’avant se prend 2 à 3 h plus tôt, riche en glucides et pauvre en fibres.'),
  Note('Boire', r'\bboire\b|hydrat|bidon|crampe', 'Vise environ 500 ml par heure, plus s’il fait chaud, avec un peu de sel au-delà de 90 min. Bois par petites gorgées régulières. Les crampes viennent surtout d’un effort au-delà de l’habitude, pas seulement du manque de sel.'),
  Note('Échauffement', r'echauff', 'Avant une séance dure : 15 à 20 min progressifs, dont 3 accélérations d’une minute vers le tempo, puis 3 min faciles. Pour une sortie d’endurance, 10 min tranquilles suffisent.'),
  Note('Montée', r'mont(ee|er)|\bcol\b|grimp|ventoux|bosse', 'En montée, pars sous ta limite : les 5 premières minutes doivent paraître trop faciles. Garde 75 à 90 tr/min si ton braquet le permet, reste assis, relance debout dans les replats raides. Sur un col d’une heure, vise 90 à 95 % de ta FTP.'),
  Note('Descente et virages', r'descen(te|dre)|virage|pilotage', 'Regarde loin, là où tu veux aller. Mains en bas du cintre, freine avant le virage, pied extérieur en bas avec du poids dessus. En VTT : debout, coudes et genoux souples, hanches en arrière sans excès.'),
  Note('Cadence', r'cadence|\brpm\b|tr/min|mouliner|braquet', 'Il n’y a pas de cadence parfaite. 80 à 95 tr/min sur le plat convient à la plupart. Mouliner ménage les muscles, tirer gros ménage le cœur. Varier les deux rend plus complet.'),
  Note('Pression des pneus', r'pneu|pression|gonfl|tubeless', 'Trop gonflé, tu rebondis et tu perds du rendement. En route, pour 70 à 75 kg : environ 5 bars en 28 mm, 6 en 25 mm. En VTT tubeless : 1,4 à 1,8 bar. Retire 0,3 bar sous la pluie. Respecte toujours les limites écrites sur le pneu et la jante.'),
  Note('Entraînement croisé', r'(course|courir|footing|marche|trail).*(velo|cycl)|cross.?training|croise', 'Courir ou marcher à côté du vélo renforce les os et le cardio, et change les idées. Une à deux séances par semaine suffisent. La course abîme plus les fibres musculaires : place-la loin de tes séances dures, et augmente de 10 % par semaine au plus.'),
  Note('Trail', r'\btrail\b|sentier', 'En trail, oublie l’allure et cours à l’effort. Marche les pentes raides, mains sur les cuisses. Fais de petits pas en descente. Chaussures crantées, eau, téléphone et veste dès que tu t’éloignes.'),
  Note('Chaussures de route ou de trail', r'chaussure|macadam|bitume', 'Les chaussures de route conviennent au bitume et aux chemins stabilisés : gravillon fin, compacté, voie verte. Passe au trail dès que c’est boueux, pierreux ou en racines : c’est la semelle crantée qui évite la cheville tordue.'),
  Note('Musculation', r'muscu|renfo|gainage|squat|force', 'Deux séances de 30 à 40 min par semaine en hiver, une en saison : squat, fentes, soulevé de terre, gainage. Place-les le même jour qu’une séance dure, pour garder de vrais jours faciles.'),
  Note('Chaleur et froid', r'chaleur|canicule|\bfroid\b|hiver|gel\b.*route|verglas', 'Chaleur : pars tôt, bois plus, accepte 5 à 10 battements de plus à watts égaux. Il faut 10 à 14 jours pour s’y habituer. Froid : couvre extrémités et genoux, plusieurs couches fines. Sous 2 ou 3 °C, le verglas à l’ombre rend le vélo dangereux.'),
  Note('Pluie et vent', r'\bpluie\b|\bvent\b|mouille', 'Vent : pars face au vent, rentre avec, et pilote à la puissance ou à l’effort, pas à la vitesse. Pluie : freine plus tôt, évite peintures, plaques et feuilles, baisse un peu les pneus.'),
  Note('Mal au genou', r'genou|tendin', 'Douleur devant le genou : selle souvent trop basse ou trop avancée, ou braquet trop gros. Derrière : souvent trop haute. Réduis volume et intensité, mouline, et consulte si ça dure plus d’une semaine ou si ça gonfle.'),
  Note('Mal au dos ou à la nuque', r'\bdos\b|nuque|lombaire', 'Souvent un poste trop long ou trop bas, plus un gainage faible. Relève un peu le cintre, change souvent de position, ajoute 10 min de gainage trois fois par semaine. Consulte si la douleur descend dans la jambe.'),
  Note('Mains et selle', r'fourmi|engourdi|selle|fess', 'Mains engourdies : trop de poids sur l’avant, change de position et vérifie la selle, qui ne doit pas piquer du nez. Selle : cuissard sans rien dessous, crème, et largeur adaptée à tes ischions.'),
  Note('Avant un objectif', r'affut|avant (la|une|ma) course|objectif|cyclo\b|cyclosportive|jour j', 'Deux semaines avant : baisse le volume de 40 à 50 %, garde quelques efforts courts et vifs. Vise un TSB de +5 à +20 le jour J. Rien de nouveau ce jour-là, ni matériel ni nourriture.'),
  Note('Reprise', r'repris|reprendre|debut(er|ant)|arret', 'Pour reprendre : 3 sorties courtes et faciles par semaine pendant 2 à 3 semaines, puis +10 % de volume par semaine. Le cœur revient plus vite que les tendons, ne te fie pas qu’au souffle.'),
  Note('Perdre du poids', r'maigrir|perdre du poids|w/kg|poids de forme', 'Le W/kg monte surtout en gagnant des watts. Ne te prive jamais pendant ou juste après une séance : tu y perdrais en récupération. Si tu veux changer ton poids, fais-toi suivre par un médecin ou un diététicien.'),
  Note('Entretien', r'chaine|lubrif|entretien|nettoy|plaquette', 'Essuie et relubrifie la chaîne tous les 150 à 200 km, plus souvent sous la pluie. Vérifie son usure tous les 1000 km, à changer à 0,5 % en 11 ou 12 vitesses. Contrôle plaquettes, pneus et serrages une fois par mois.'),
];

/// Fiches les plus proches de la question.
List<Note> findNotes(String q, [int max = 3]) {
  final s = fold(q);
  final l = [for (final n in notes) (RegExp(n.keys).allMatches(s).fold(0, (a, m) => a + m[0]!.length) + (RegExp(n.keys).hasMatch(s) ? 2 : 0), n)]
    ..removeWhere((x) => x.$1 == 0)
    ..sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final x in l.take(max)) x.$2];
}

/// Une question de fond (« c'est quoi la FTP ? ») plutôt qu'une demande de sortie.
bool isQuestion(String q) {
  final s = fold(q).trim();
  if (RegExp(r"que faire|quoi faire|quelle (sortie|seance)|tu (me )?(conseilles|proposes)|propose|aujourd'hui|demain|je fais quoi").hasMatch(s)) return false;
  return RegExp(r"^(c'est quoi|qu'est|pourquoi|comment|combien|quand|quel|que (manger|boire|mettre|porter|prendre)|quoi (manger|boire)|est-ce|explique|a quoi|dois-je|faut-il|parle|et )").hasMatch(s) || s.endsWith('?');
}
