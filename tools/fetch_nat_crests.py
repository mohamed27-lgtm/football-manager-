#!/usr/bin/env python3
"""يجلب معرّفات شعارات المنتخبات الوطنية من API-Football (/teams?search=) إلى assets/nat_teams.json = {iso: معرّف الفريق}.
التطبيق ينزّل الصورة نفسها لاحقاً من media.api-sports.io/football/teams/{id}.png (بلا مفتاح) من صفحة التنزيلات.
يكمل تدريجياً بميزانية طلبات يومية صغيرة، ويسجّل ما لم يُعثر عليه في data/nat_teams_miss.json."""
import json, os, re, sys, time, urllib.parse, urllib.request
from pathlib import Path

KEY = os.environ.get('API_FOOTBALL_KEY', '').strip()
BUDGET = int(os.environ.get('NAT_BUDGET') or 80)
OUT = Path('assets/nat_teams.json')
MISS = Path('data/nat_teams_miss.json')
if not KEY:
    print('no API key'); sys.exit(0)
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

used = 0
for iso in todo:
    if used >= BUDGET: break
    cand = names(iso)
    if not cand:
        miss.append(iso); continue
    want = {norm(c) for c in cand}
    found = None
    for q in cand[:2]:
        if used >= BUDGET: break
        word = max(re.findall(r'[A-Za-z]+', q), key=len)
        if len(word) < 3: continue
        time.sleep(6.6)
        url = 'https://v3.football.api-sports.io/teams?' + urllib.parse.urlencode({'search': word})
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers={'x-apisports-key': KEY}), timeout=40) as r:
                body = json.load(r)
        except Exception as e:
            print('fail', iso, repr(e)[:100]); used = BUDGET; break
        used += 1
        if body.get('errors'):
            print('api errors', body['errors']); used = BUDGET; break
        for it in body.get('response', []):
            t = it.get('team') or {}
            if t.get('national') and norm(t.get('name', '')) in want:
                found = t['id']; break
        if found: break
    if used >= BUDGET and not found: break
    if found:
        done[iso] = found; print('ok', iso, found)
    else:
        miss.append(iso); print('miss', iso)

OUT.write_text(json.dumps(dict(sorted(done.items())), ensure_ascii=False, indent=0), encoding='utf-8')
MISS.parent.mkdir(exist_ok=True)
MISS.write_text(json.dumps(sorted(set(miss)), ensure_ascii=False), encoding='utf-8')
print('saved', len(done), 'misses', len(miss))
