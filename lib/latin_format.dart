import 'dart:math';

/// صيغة التصفيات النهائية (الليغيّا) في الدوريات اللاتينية: البطل يُحسم بأدوار إقصائية بعد الموسم العادي.
class PlayoffSpec {
  final String name; // اسم المرحلة
  final bool playIn; // مباريات تأهيلية للمراكز 7–10 (الدوري المكسيكي)
  final bool twoLegs; // ذهاب وإياب (التعادل لصاحب الترتيب الأفضل)
  const PlayoffSpec(this.name, {this.playIn = false, this.twoLegs = true});
}

/// الدوري المكسيكي: الستة الأوائل مباشرة + ملحق للمراكز 7–10 ثم ربع/نصف/نهائي ذهاباً وإياباً.
/// الأرجنتين: أفضل 8 بمباراة واحدة. كولومبيا: أفضل 8 بالذهاب والإياب.
const kPlayoffSpecs = <String, PlayoffSpec>{
  'المكسيك': PlayoffSpec('الليغيّا', playIn: true),
  'الأرجنتين': PlayoffSpec('التصفيات النهائية', twoLegs: false),
  'كولومبيا': PlayoffSpec('الدور النهائي'),
};

class PlayoffResult {
  final int champion, runnerUp; // فهرس الفريق في ترتيب الدوري
  final List<String> log; // «الدور|المضيف a-b الضيف»
  final List<int> field; // المتأهلون إلى الأدوار الإقصائية
  PlayoffResult(this.champion, this.runnerUp, this.log, this.field);
}

/// نتيجة مباراة من قوة الفريقين (بواسون): الأرض مع أفضلية بسيطة
(int, int) poissonScore(double sh, double sa, Random rng) {
  int pois(double l) {
    final lim = exp(-l);
    var k = 0;
    var p = 1.0;
    do {
      k++;
      p *= rng.nextDouble();
    } while (p > lim);
    return k - 1;
  }

  final d = (sh - sa) * 0.02;
  return (pois((1.40 * exp(d) + 0.12).clamp(0.3, 4.0)), pois((1.10 * exp(-d)).clamp(0.3, 4.0)));
}

/// يُجري التصفيات: [order] فهارس الفرق مرتبةً من الأول، [strength] قوتها، [names] أسماؤها للسجل.
PlayoffResult runPlayoff(List<int> order, PlayoffSpec spec, double Function(int) strength, String Function(int) names, Random rng,
    {(int, int) Function(int home, int away)? play}) {
  final log = <String>[];
  (int, int) game(int h, int a) => play != null ? play(h, a) : poissonScore(strength(h), strength(a), rng);
  final seed = {for (var i = 0; i < order.length; i++) order[i]: i};

  // خروج مغلوب بين فريقين؛ الأعلى ترتيباً يستضيف الإياب أو المباراة الوحيدة
  int tie(String round, int x, int y) {
    final hi = seed[x]! <= seed[y]! ? x : y, lo = hi == x ? y : x;
    if (!spec.twoLegs) {
      final (g1, g2) = game(hi, lo);
      log.add('$round|${names(hi)} $g1-$g2 ${names(lo)}');
      if (g1 != g2) return g1 > g2 ? hi : lo;
      return rng.nextDouble() < 0.54 ? hi : lo;
    }
    final (a1, a2) = game(lo, hi); // الذهاب عند الأقل ترتيباً
    final (b1, b2) = game(hi, lo);
    log.add('$round (ذهاب)|${names(lo)} $a1-$a2 ${names(hi)}');
    log.add('$round (إياب)|${names(hi)} $b1-$b2 ${names(lo)}');
    final hiAgg = a2 + b1, loAgg = a1 + b2;
    return hiAgg >= loAgg ? hi : lo; // التعادل لصاحب الترتيب الأفضل
  }

  var field = order.take(8).toList();
  if (spec.playIn && order.length >= 10) {
    final s7 = tie('ملحق الليغيّا', order[6], order[7]);
    final l7 = s7 == order[6] ? order[7] : order[6];
    final w9 = tie('ملحق الليغيّا', order[8], order[9]);
    final s8 = tie('ملحق الليغيّا', l7, w9);
    field = [...order.take(6), s7, s8];
  }
  field.sort((a, b) => seed[a]!.compareTo(seed[b]!));
  var alive = field;
  var runner = alive.first;
  while (alive.length > 1) {
    final r = switch (alive.length) { 8 => 'ربع النهائي', 4 => 'نصف النهائي', _ => 'النهائي' };
    final next = <int>[];
    for (var i = 0; i < alive.length ~/ 2; i++) {
      final w = tie(r, alive[i], alive[alive.length - 1 - i]);
      if (alive.length == 2) runner = w == alive[0] ? alive[1] : alive[0];
      next.add(w);
    }
    next.sort((a, b) => seed[a]!.compareTo(seed[b]!));
    alive = next;
  }
  return PlayoffResult(alive.first, runner, log, field);
}
