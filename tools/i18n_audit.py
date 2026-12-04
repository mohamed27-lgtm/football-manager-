#!/usr/bin/env python3
"""فحص شامل للترجمة: يستخرج كل النصوص العربية في lib (بما فيها المتداخلة داخل ${...}) ويقارنها بـ kTr،
ثم يفحص جودة المدخلات (عدد {}، بقايا عربية، الفراغات، الأسطر، الرموز). الاستخدام: python3 tools/i18n_audit.py [out_dir]"""
import re, glob, json, sys, collections
AR = re.compile(r'[؀-ۿ]')

def unesc(t):
    return t.replace("\\'", "'").replace('\\n', '\n').replace('\\$', '$').replace('\\"', '"').replace('\\\\', '\\').replace('\\u200d', '‍')

def scan(src, base=0, out=None):
    """يعيد قائمة (بداية، نهاية، قالب) للنصوص (المتجاورة تُدمج)، ويضيف المتداخلة إلى out"""
    if out is None: out = []
    i = 0; n = len(src); lits = []
    while i < n:
        c = src[i]
        if c == '/' and src[i:i+2] == '//':
            j = src.find('\n', i); i = n if j < 0 else j; continue
        if c in '\'"':
            q = c
            raw = i > 0 and src[i-1] == 'r' and (i < 2 or not src[i-2].isalnum())
            triple = src[i:i+3] == q*3
            if triple:
                j = i + 3; end = src.find(q*3, j)
                if end < 0: break
                body = src[j:end]
                lits.append((i, end+3, body)); i = end + 3; continue
            j = i + 1; parts = []
            while j < n and src[j] != q:
                if src[j] == '\\' and not raw:
                    parts.append(src[j:j+2]); j += 2; continue
                if src[j] == '$' and not raw:
                    if src[j+1] == '{':
                        d = 1; k = j + 2
                        while d and k < n:
                            ch = src[k]
                            if ch == '{': d += 1
                            elif ch == '}': d -= 1
                            elif ch in '\'"':
                                qq = ch; k += 1
                                while src[k] != qq:
                                    k += 2 if src[k] == '\\' else 1
                            k += 1
                        inner = src[j+2:k-1]
                        # نصوص متداخلة داخل التعبير نفسه
                        for s2, e2, t2 in scan(inner, 0, out):
                            out.append(t2)
                        parts.append('{}'); j = k; continue
                    m = re.match(r'\$[A-Za-z_]\w*', src[j:])
                    if m: parts.append('{}'); j += m.end(); continue
                parts.append(src[j]); j += 1
            lits.append((i, j+1, ''.join(parts))); i = j + 1; continue
        i += 1
    res = []; k = 0
    while k < len(lits):
        s, e, t = lits[k]; k += 1
        while k < len(lits) and src[e:lits[k][0]].strip() == '':
            t += lits[k][2]; e = lits[k][1]; k += 1
        res.append((s, e, t))
    return res

def extract():
    keys = {}
    for f in sorted(glob.glob('lib/*.dart')):
        if f.endswith('translations.dart'): continue
        src = open(f, encoding='utf-8').read()
        nested = []
        top = scan(src, 0, nested)
        for s, e, t in top:
            if AR.search(t): keys.setdefault(unesc(t), f)
        for t in nested:
            if AR.search(t): keys.setdefault(unesc(t), f)
    return keys

def load_tr():
    s = open('lib/translations.dart', encoding='utf-8').read()
    d = {}
    for m in re.finditer(r"^  (?:'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\"):\s*\[(.*?)\],\s*$", s, re.M | re.S):
        k = unesc(m.group(1) if m.group(1) is not None else m.group(2))
        vals = re.findall(r"'((?:[^'\\]|\\.)*)'|\"((?:[^\"\\]|\\.)*)\"", m.group(3))
        d[k] = [unesc(a if a or not b else b) for a, b in vals]
    return d

def main():
    out = sys.argv[1] if len(sys.argv) > 1 else '.'
    keys = extract(); tr = load_tr()
    trk = set(tr)
    # مفتاح مغطّى إن وُجد حرفياً أو طابق قالباً قائماً
    tpl = []
    for k in tr:
        if '{}' in k and AR.search(k.replace('{}', '')):
            parts = k.split('{}')
            tpl.append(re.compile('^' + '(.*?)'.join(re.escape(p) for p in parts) + '$', re.S))
    def covered(k):
        if k in trk or k.strip() in trk: return True
        return any(t.match(k) for t in tpl)
    missing = {k: f for k, f in keys.items() if not covered(k)}
    # فحص الجودة
    issues = collections.defaultdict(list)
    for k, v in tr.items():
        if len(v) != 3: issues['عدد الترجمات ليس 3'].append(k); continue
        for idx, x in enumerate(v):
            lang = 'en fr es'.split()[idx]
            if not x.strip(): issues['ترجمة فارغة'].append((k, lang))
            if AR.search(x): issues['بقايا عربية في الترجمة'].append((k, lang, x))
            if x.count('{}') != k.count('{}'): issues['عدد {} مختلف'].append((k, lang, x))
            if x.strip() == k.strip() and AR.search(k): issues['مطابقة للأصل'].append((k, lang))
            if (k.startswith(' ') != x.startswith(' ')) or (k.endswith(' ') != x.endswith(' ')): issues['فراغات أطراف'].append((k, lang))
            if k.count('\n') != x.count('\n'): issues['عدد الأسطر'].append((k, lang))
            for em in re.findall(r'[\U0001F300-\U0001FAFF☀-➿]', k):
                if em not in x: issues['رمز ناقص'].append((k, lang)); break
        if len(set(v)) == 1 and AR.search(k) and len(k) > 12: issues['الثلاث متطابقة'].append(k)
    # استخدامات بالضم + (تتجاوز الترجمة)
    concat = []
    for f in sorted(glob.glob('lib/*.dart')):
        if f.endswith('translations.dart'): continue
        for ln, line in enumerate(open(f, encoding='utf-8'), 1):
            if AR.search(line) and re.search(r"['\"]\s*\+\s*\w|\w\s*\+\s*['\"]", line):
                concat.append(f'{f}:{ln}: {line.strip()[:140]}')
    json.dump({'keys': len(keys), 'translated': len(tr), 'missing': missing, 'issues': {k: v for k, v in issues.items()}, 'concat': concat}, open(out + '/audit.json', 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
    print('keys', len(keys), 'translated', len(tr), 'missing', len(missing))
    for k, v in issues.items(): print(k, len(v))
    print('concat', len(concat))

main()
