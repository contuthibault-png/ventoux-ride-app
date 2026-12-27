import datetime, io, math, zipfile, csv
sh('shell', 'svc', 'wifi', 'enable')
subprocess.run('pip install -q pillow', shell=True)
from PIL import Image
def img(): return Image.open(io.BytesIO(sh('exec-out', 'screencap', '-p').stdout)).convert('RGB')
def find(col, tol=26, box=(0, 400, 900, 1300)):
    im = img().crop(box); w, h = im.size; px = im.load(); pts = [(x, y) for y in range(0, h, 3) for x in range(0, w, 3) if all(abs(px[x, y][i] - col[i]) < tol for i in range(3))]
    # plus gros amas compact
    best = None
    for x, y in pts:
        n = sum(1 for a, b in pts if abs(a - x) < 24 and abs(b - y) < 24)
        if best is None or n > best[0]: best = (n, x, y)
    return None if not best else (best[1] + box[0], best[2] + box[1], best[0])
time.sleep(20); tap('Explorer avec'); time.sleep(40); shot('accueil'); swipe(); swipe(); shot('accueil_bas')
tab(4); time.sleep(2); shot('stats1'); swipe(1250); shot('stats2'); swipe(1250); shot('stats3'); swipe(1250); shot('stats4'); swipe(1250); shot('stats5'); swipe(1250); shot('stats6')
for _ in range(7): swipe(-1000)
tap('Sorties', wait=2); shot('sorties'); tap('Tour des Dentelles', wait=14); shot('sortie'); swipe(1000); shot('sortie_pistes'); swipe(1100); shot('sortie_tranches'); swipe(-1100); swipe(-1000); tap('Plein', wait=9); shot('plein_ecran'); back(); back()
tab(1); shot('coach'); tap('35 min', wait=4); tap('FTP') ; shot('coach_35'); 
tab(2); time.sleep(10); shot('carte_vide'); tap('Partir de') or tap('Trouver une boucle'); time.sleep(20); shot('boucle_20s'); time.sleep(20); shot('boucle')
g = find((85, 190, 141)); print('depart', g, flush=True)
sh('shell', 'input', 'tap', '420', '700'); time.sleep(14); shot('point_ajoute')
tap('Annuler', wait=6); shot('annule')
tap('Fermer', wait=2); shot('zone'); tap('Télécharger', wait=3)
for k in range(40):
    time.sleep(6); q = nodes()
    if q and not any('Téléchargement de' in a for a, _ in q): break
print('zone apres', k * 6, 's', flush=True); shot('zone_ok'); tap('Trouver une boucle', wait=6); shot('boucle_locale')
sh('shell', 'input', 'tap', '420', '760'); time.sleep(3); shot('local_point')
shot('avant_glisse'); w = find((255, 255, 255), 3, (40, 330, 900, 1050)); print('poignee', w, flush=True)
if w: sh('shell', 'input', 'draganddrop', str(w[0]), str(w[1]), str(w[0] - 150 if w[0] > 400 else w[0] + 150), str(w[1] + 90), '1800'); time.sleep(2.5); shot('local_glisse')
swipe(1000); swipe(1000); shot('bas_resultat'); swipe(-1000); swipe(-1000); tap('Fermer', wait=2); tap('Trouver une boucle', wait=6); sh('shell', 'input', 'tap', '420', '760'); time.sleep(2.5); shot('point_sur_boucle'); tap('Annuler', wait=2); shot('annule_local')
for sp in ('VTT', 'Trail', 'Course'):
    tap('Fermer', wait=1); tap(sp, wait=1.5); tap('Trouver une boucle', wait=8); shot('boucle_' + sp)

tap('Colorer', wait=2); shot('pente'); tap('Fond de carte', wait=2); tap('Nuit', wait=8); shot('nuit'); tap('Fond de carte', wait=2); tap('Vélo détaillé', wait=8); shot('velo'); tap('Fond de carte', wait=2); tap('Jour', wait=4)
tap('Prévoir', wait=2); tap('Demain', wait=2); shot('prevu')
# archive Strava française
def gpx(t0, n=900, dx=.05, name='x'):
    s = '<?xml version="1.0"?><gpx version="1.1" xmlns="http://www.topografix.com/GPX/1/1"><trk><name>' + name + '</name><type>cycling</type><trkseg>'
    for k in range(n):
        a = k / n * 2 * math.pi
        s += f'<trkpt lat="{44.2246 + dx * math.sin(a):.6f}" lon="{5.0105 + dx * 1.4 * math.cos(a):.6f}"><ele>{300 + 150 * math.sin(3 * a):.1f}</ele><time>{(t0 + datetime.timedelta(seconds=6 * k)).strftime("%Y-%m-%dT%H:%M:%SZ")}</time></trkpt>'
    return s + '</trkseg></trk></gpx>'
import gzip
n0 = datetime.datetime.now(datetime.UTC); d1, d2 = n0 - datetime.timedelta(hours=5), n0 - datetime.timedelta(days=9, hours=3)
z = zipfile.ZipFile('/tmp/export_123.zip', 'w'); c = io.StringIO(); w = csv.writer(c)
w.writerow(["ID de l'activité", "Date de l'activité", "Nom de l'activité", "Type d'activité", 'Nom du fichier'])
for i, (t, nm, ty) in enumerate([(d1, 'Archive, sortie du matin', 'Sortie à vélo'), (d2, 'Archive trail', 'Trail')]):
    z.writestr(f'activities/{i+1}.gpx.gz', gzip.compress(gpx(t, 900, .05 if i == 0 else .01).encode())); w.writerow([str(i + 1), t.isoformat(), nm, ty, f'activities/{i+1}.gpx.gz'])
z.writestr('activities/3.gpx.gz', gzip.compress(gpx(d1 + datetime.timedelta(seconds=20)).encode())); w.writerow(['3', 'x', 'Doublon', 'Sortie à vélo', 'activities/3.gpx.gz'])
z.writestr('activities/4.gpx.gz', gzip.compress(gpx(d2 - datetime.timedelta(days=1)).encode())); w.writerow(['4', 'x', 'Piscine', 'Natation', 'activities/4.gpx.gz'])
z.writestr('activities.csv', c.getvalue()); z.close()
sh('push', '/tmp/export_123.zip', '/sdcard/Download/export_123.zip')
tab(4); tap('Importer', wait=4)
if not tap('export_123', wait=2): tap('Show roots'); tap('Downloads', wait=3); tap('export_123', wait=2)
time.sleep(2); shot('import_zip'); time.sleep(5); tap('Sorties', wait=2); shot('apres_zip')
tab(3); shot('calendrier'); tab(0); [swipe(-1000) for _ in range(5)]; tap('Réglages'); shot('reglages'); tap('Coach et IA'); shot('reglage_ia'); back(); tap('Sorties iGPSPORT'); shot('reglage_igps'); back(); tap('Itinéraires hors'); shot('reglage_zones'); back(); back()
sh('shell', 'am', 'force-stop', P); time.sleep(2); sh('shell', 'am', 'start', '-n', P + '/.MainActivity'); time.sleep(14); shot('relance')
