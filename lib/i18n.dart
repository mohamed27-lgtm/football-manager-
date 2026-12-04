import 'package:flutter/material.dart' as m;
import 'settings.dart';
import 'translations.dart';
import 'translations_pt.dart';
import 'translations_tr.dart';

final RegExp _ar = RegExp(r'[؀-ۿ]');
final Map<String, String> _cache = {};
List<_Tpl>? _tpls;

class _Tpl {
  final RegExp re;
  final String key;
  final int weight;
  _Tpl(this.re, this.key, this.weight);
}

List<_Tpl> _templates() {
  final l = <_Tpl>[];
  kTr.forEach((k, v) {
    if (!k.contains('{}')) return;
    final parts = k.split('{}');
    final lit = parts.join();
    if (!_ar.hasMatch(lit)) return;
    final src = '^${parts.map(RegExp.escape).join('(.*?)')}\$';
    l.add(_Tpl(RegExp(src, dotAll: true), k, lit.length));
  });
  l.sort((a, b) => b.weight.compareTo(a.weight));
  return l;
}

String _fill(String t, List<String> args) {
  var i = 0;
  return t.replaceAllMapped('{}', (_) => i < args.length ? args[i++] : '');
}

/// ترجمة مفتاح لغةً محددة؛ التركية والبرتغالية تعودان للإنجليزية إن لم تتوفر ترجمة
String? _get(String k, int idx) {
  final e = kTr[k];
  if (idx <= 2) return e?[idx];
  final x = (idx == 3 ? kTrTr : kTrPt)[k];
  return x ?? e?[0];
}

String _tr(String s, int idx, int depth) {
  final e = _get(s, idx);
  if (e != null) return e;
  if (depth > 2) return s;
  final t = s.trim();
  if (t != s) {
    final e2 = _get(t, idx);
    if (e2 != null) return s.replaceFirst(t, e2);
  }
  _tpls ??= _templates();
  for (final tp in _tpls!) {
    final mt = tp.re.firstMatch(s);
    if (mt == null) continue;
    final args = <String>[
      for (var g = 1; g <= mt.groupCount; g++) _tr(mt.group(g) ?? '', idx, depth + 1),
    ];
    return _fill(_get(tp.key, idx)!, args);
  }
  return s;
}

/// يترجم نصاً عربياً إلى اللغة المختارة (يبقى كما هو إن لم تتوفر ترجمة)
String tr(String ar) {
  final l = AppSettings.i.lang;
  if (l == 'ar' || ar.isEmpty || !_ar.hasMatch(ar)) return ar;
  final idx = l == 'en' ? 0 : l == 'fr' ? 1 : l == 'es' ? 2 : l == 'tr' ? 3 : 4;
  final key = '$idx|$ar';
  final c = _cache[key];
  if (c != null) return c;
  final r = _tr(ar, idx, 0);
  if (_cache.length > 6000) _cache.clear();
  _cache[key] = r;
  return r;
}

const _foldPairs = 'ĀAāaĂAăaĄAąaĆCćcĈCĉcĊCċcČCčcĎDďdĐDđdĒEēeĔEĕeĖEėeĘEęeĚEěeĜGĝgĞGğgĠGġgĢGģgĤHĥhĦHħhĨIĩiĪIīiĬIĭiĮIįiİIıiĴJĵjĶKķkĹLĺlĻLļlĽLľlĿLŀlŁLłlŃNńnŅNņnŇNňnŌOōoŎOŏoŐOőoŔRŕrŖRŗrŘRřrŚSśsŜSŝsŞSşsŠSšsŢTţtŤTťtŨUũuŪUūuŬUŭuŮUůuŰUűuŲUųuŴWŵwŶYŷyŸYŹZźzŻZżzŽZžzȘSșsȚTțt';
final Map<int, String> _foldMap = {
  for (var i = 0; i + 1 < _foldPairs.length; i += 2) _foldPairs.codeUnitAt(i): _foldPairs[i + 1],
};

/// الخط العربي لا يحوي الحروف اللاتينية الموسّعة (ć ę ł ...) فتظهر مربعات: نحوّلها لأقرب حرف
String foldLatin(String s) {
  var need = false;
  for (final c in s.codeUnits) {
    if (c >= 0x100 && c < 0x250) {
      need = true;
      break;
    }
  }
  if (!need) return s;
  final b = StringBuffer();
  final trk = AppSettings.i.lang == 'tr';
  for (final c in s.codeUnits) {
    final keep = trk && (c == 0x11E || c == 0x11F || c == 0x130 || c == 0x131 || c == 0x15E || c == 0x15F);
    b.write((c >= 0x100 && c < 0x250 && !keep) ? (_foldMap[c] ?? String.fromCharCode(c)) : String.fromCharCode(c));
  }
  return b.toString();
}

/// بديل لـ Text يترجم النص تلقائياً وقت العرض
class Text extends m.StatelessWidget {
  final String data;
  final m.TextStyle? style;
  final m.TextAlign? textAlign;
  final int? maxLines;
  final m.TextOverflow? overflow;
  final bool? softWrap;
  final m.TextScaler? textScaler;
  final m.TextDirection? textDirection;
  final String? semanticsLabel;
  final m.StrutStyle? strutStyle;
  final m.TextWidthBasis? textWidthBasis;
  const Text(
    this.data, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.softWrap,
    this.textScaler,
    this.textDirection,
    this.semanticsLabel,
    this.strutStyle,
    this.textWidthBasis,
  });
  @override
  m.Widget build(m.BuildContext context) => m.Text(
        foldLatin(tr(data)),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        softWrap: softWrap,
        textScaler: textScaler,
        textDirection: textDirection,
        semanticsLabel: semanticsLabel,
        strutStyle: strutStyle,
        textWidthBasis: textWidthBasis,
      );
}
