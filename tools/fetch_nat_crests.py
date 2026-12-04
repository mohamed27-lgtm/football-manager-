#!/usr/bin/env python3
"""يجلب روابط شعارات المنتخبات الوطنية من TheSportsDB (searchteams) إلى assets/nat_teams.json = {iso: رابط الشعار}.
التطبيق ينزّل الصورة نفسها لاحقاً من صفحة التنزيلات. ما لم يُعثر عليه يُسجَّل في data/nat_teams_miss.json."""
import json, os, re, sys, time, urllib.parse, urllib.request
from pathlib import Path

KEY = os.environ.get('SDB_KEY', '123').strip() or '123'
OUT = Path('assets/nat_teams.json')
MISS = Path('data/nat_teams_miss.json')
BASE = f'https://www.thesportsdb.com/api/v1/json/{KEY}/searchteams.php?t='
UA = {'User-Agent': 'Mozilla/5.0 (football-manager importer)'}
try:
    import pycountry
except Exception:
    pycountry = None

src = Path('lib/countries.dart').read_text(encoding='utf-8')
isos = []
for m in re.finditer(r'\|([a-z]{2}(?:-[a-z]{3})?)\|[AESMO]', src):
    if m.group(1) not in isos: isos.append(m.group(1))

SPECIAL = {
    'gb-eng': ['England'], 'gb-sct': ['Scotland'], 'gb-wls': ['Wales'], 'gb-nir': ['Northern Ireland'],
    'us': ['USA', 'United States'], 'ci': ['Ivory Coast', "Cote d'Ivoire"], 'cd': ['Congo DR', 'DR Congo'],
    'cg': ['Congo'], 'cz': ['Czech Republic', 'Czechia'], 'kr': ['South Korea', 'Korea Republic'],
    'kp': ['North Korea', 'Korea DPR'], 'cv': ['Cape Verde', 'Cabo Verde'], 'tr': ['Turkey', 'Turkiye'],
    'ir': ['Iran'], 'ru': ['Russia'], 'sy': ['Syria'], 'vn': ['Vietnam'], 'mk': ['North Macedonia', 'Macedonia'],
    'ps': ['Palestine'], 'bo': ['Bolivia'], 've': ['Venezuela'], 'tz': ['Tanzania'], 'mo': ['Macau'], 'hk': ['Hong Kong'],
    'sz': ['Eswatini', 'Swaziland'], 'tl': ['Timor-Leste', 'East Timor'], 'mm': ['Myanmar'], 'la': ['Laos'],
    'ae': ['United Arab Emirates', 'UAE'], 'gm': ['Gambia'], 'bs': ['Bahamas'], 'ie': ['Ireland', 'Republic of Ireland'],
}
def norm(s): return re.sub(r'[^a-z]', '', s.lower())
def names(iso):
    n = list(SPECIAL.get(iso, []))
    if pycountry and iso.upper() in {c.alpha_2 for c in pycountry.countries}:
        c = pycountry.countries.get(alpha_2=iso.upper())
        for a in ('common_name', 'name'):
            v = getattr(c, a, None)
            if v and v not in n: n.append(v)
    return n

done = json.loads(OUT.read_text(encoding='utf-8')) if OUT.exists() else {}
miss = json.loads(MISS.read_text(encoding='utf-8')) if MISS.exists() else []
todo = [i for i in isos if i not in done and i not in miss]
print('todo', len(todo), 'found', len(done), 'miss', len(miss))
NATIONAL = ('fifa', 'world cup', 'friendl', 'nations', 'qualif', 'euro', 'copa', 'afcon', 'cup of nations', 'asian cup', 'gold cup')

T0 = time.time()
LIMIT = float(os.environ.get('NAT_MAX_MIN') or 50) * 60
def flush():
    OUT.write_text(json.dumps(dict(sorted(done.items())), ensure_ascii=False, indent=0), encoding='utf-8')
    MISS.parent.mkdir(exist_ok=True)
    MISS.write_text(json.dumps(sorted(set(miss)), ensure_ascii=False), encoding='utf-8')

errs = 0
for k, iso in enumerate(todo):
    if time.time() - T0 > LIMIT:
        print('time limit reached'); break
    if k % 10 == 0: flush()
    cand = names(iso)
    if not cand:
        miss.append(iso); continue
    want = {norm(c) for c in cand}
    best = None
    failed = False
    for q in cand[:2]:
        body = None
        for attempt in range(3):
            time.sleep(4.5)
            try:
                req = urllib.request.Request(BASE + urllib.parse.quote(q), headers=UA)
                with urllib.request.urlopen(req, timeout=30) as r:
                    body = json.load(r)
                break
            except Exception as e:
                errs += 1
                print('fail', iso, repr(e)[:120])
                time.sleep(70 if '429' in repr(e) else 8)
        if body is None:
            failed = True
            if errs >= 12: print('too many errors, stopping'); flush(); sys.exit(0)
            break
        for t in body.get('teams') or []:
            if t.get('strSport') != 'Soccer' or not t.get('strBadge') or norm(t.get('strTeam') or '') not in want:
                continue
            lg = ' '.join(str(t.get(k) or '') for k in ('strLeague', 'strLeague2', 'strLeague3')).lower()
            score = (2 if any(w in lg for w in NATIONAL) else 0) + (1 if (t.get('strGender') or 'Male') == 'Male' else 0)
            if best is None or score > best[0]:
                best = (score, t['strBadge'])
        if best and best[0] >= 2: break
    if best:
        done[iso] = best[1]; print('ok', iso, best[1][-40:])
    elif not failed:
        miss.append(iso); print('miss', iso)

OUT.write_text(json.dumps(dict(sorted(done.items())), ensure_ascii=False, indent=0), encoding='utf-8')
MISS.parent.mkdir(exist_ok=True)
MISS.write_text(json.dumps(sorted(set(miss)), ensure_ascii=False), encoding='utf-8')
print('saved', len(done), 'misses', len(miss))
