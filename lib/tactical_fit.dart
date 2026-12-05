import 'dart:math';
import 'models.dart';

/// بند ملاءمة: مدى تحمّل لاعبيك لهذا الخيار التكتيكي (0..100) مع ملاحظة قابلة للتنفيذ
class FitItem {
  final String key, label, note;
  final double score;
  const FitItem(this.key, this.label, this.score, this.note);
}

/// تحليل ملاءمة التكتيك للاعبين الفعليين في التشكيلة (دالة نقية بلا واجهة، يستخدمها المحرك والواجهة)
class TacticFit {
  static double _avg(Iterable<num> x) => x.isEmpty ? 0 : x.fold<double>(0, (a, b) => a + b) / x.length;

  /// قدرة التحمل البدني للتشكيلة: لياقة الميدانيين مخصوماً منها كبر السن والإرهاق التراكمي
  static double stamina(List<Player> xi) {
    final f = xi.where((p) => p.pos != Pos.gk).toList();
    if (f.isEmpty) return 70;
    return (_avg(f.map((p) => p.fitness)) - max(0, _avg(f.map((p) => p.age)) - 27) * 2.5 - _avg(f.map((p) => p.load)) * 0.25).clamp(0.0, 100.0).toDouble();
  }

  static double _score(double need, double have, double k) => (100 - max(0, need - have) * k).clamp(0.0, 100.0).toDouble();

  static List<FitItem> analyze(Team t, List<Player> xi) {
    final st = stamina(xi);
    final defs = xi.where((p) => p.pos == Pos.def).toList();
    final mids = xi.where((p) => p.pos == Pos.mid).toList();
    final atts = xi.where((p) => p.pos == Pos.att).toList();
    final defAvg = defs.isEmpty ? 55.0 : _avg(defs.map((p) => p.def));
    final builders = xi.where((p) => p.pos != Pos.gk && p.pos != Pos.att).toList();
    final pasAvg = builders.isEmpty ? 55.0 : _avg(builders.map((p) => p.pas));
    final atkAvg = atts.isEmpty ? 55.0 : _avg(atts.map((p) => p.atk));
    final ovAtt = atts.isEmpty ? 60.0 : _avg(atts.map((p) => p.overall));
    final ovDef = defs.isEmpty ? 60.0 : _avg(defs.map((p) => p.overall));

    final press = _score(const [45.0, 62.0, 82.0][t.pressing.clamp(0, 2)], st, 3);
    final tempo = _score(const [40.0, 60.0, 78.0][t.tempo.clamp(0, 2)], st, 3);
    final line = _score(const [0.0, 60.0, 72.0][t.defLine.clamp(0, 2)], defAvg, 5);
    final passNeed = const [68.0, 58.0, 48.0][t.passing.clamp(0, 2)];
    final build = t.passing == 2 ? min(_score(passNeed, (pasAvg + atkAvg) / 2, 4), _score(52, atkAvg - 8, 4)) : _score(passNeed, pasAvg, 4);
    final desired = (2 + (ovAtt - ovDef) / 5).clamp(0.0, 4.0);
    final ment = (100 - (t.mentality - desired).abs() * 18).clamp(0.0, 100.0).toDouble();

    return [
      FitItem('press', 'ملاءمة الضغط', press, press >= 70 ? 'لياقة لاعبيك تكفي لهذا الضغط' : 'لياقة أو أعمار لاعبيك لا تتحمل هذا الضغط: خفّضه أو أرح الأساسيين'),
      FitItem('tempo', 'ملاءمة الإيقاع', tempo, tempo >= 70 ? 'اللياقة تكفي لهذا الإيقاع' : 'الإيقاع يفوق لياقة فريقك: سيتراجع أداؤك في الشوط الثاني'),
      FitItem('line', 'ملاءمة الخط الدفاعي', line, line >= 70 ? 'خطك الدفاعي مناسب لقدرات مدافعيك' : 'مدافعوك لا يتحملون هذا الخط المتقدم: انزل بالخط أو غيّر المدافعين'),
      FitItem('build', 'ملاءمة بناء اللعب', build, build >= 70 ? 'أسلوب التمرير يناسب مهارة لاعبيك' : 'مهارة التمرير لدى لاعبيك أقل من متطلبات هذا الأسلوب'),
      FitItem(
          'ment',
          'ملاءمة العقلية',
          ment,
          ment >= 70
              ? 'العقلية متوافقة مع قوة هجومك ودفاعك'
              : (t.mentality > desired ? 'عقليتك أكثر هجومية مما يسمح به هجومك: لا تخاطر' : 'عقليتك دفاعية رغم قوة هجومك: أطلق مهاجميك')),
    ];
  }

  static double overall(List<FitItem> items) => items.isEmpty ? 75 : _avg(items.map((e) => e.score));

  /// معامل القوة الناتج عن الملاءمة: من -2.5% (تكتيك لا يناسب لاعبيك) إلى +2% (تكتيك يخدمهم)
  static double factor(Team t, List<Player> xi) => 1 + ((overall(analyze(t, xi)) - 75) * 0.0008).clamp(-0.025, 0.02).toDouble();

  /// محاور الرادار (0..100): هجوم، وسط، دفاع، تمرير، لياقة، خبرة، ألفة
  static List<(String, double)> radar(Team t, List<Player> xi) {
    double line(Pos p) => _avg(xi.where((x) => x.pos == p).map((x) => x.overall));
    final f = xi.where((p) => p.pos != Pos.gk).toList();
    return [
      ('الهجوم', line(Pos.att)),
      ('الوسط', line(Pos.mid)),
      ('الدفاع', line(Pos.def)),
      ('التمرير', _avg(f.map((p) => p.pas))),
      ('اللياقة', stamina(xi)),
      ('الخبرة', (_avg(xi.map((p) => p.age)) * 3.1).clamp(0.0, 100.0).toDouble()),
      ('الألفة', t.familiarity.clamp(0.0, 100.0).toDouble()),
    ];
  }
}

/// اقتراح مضاد لخصم محدد: قيم مقترحة للإعدادات مع أسبابها
class CounterPlan {
  final Map<String, int> set; // mentality, pressing, tempo, width, defLine, passing
  final List<String> reasons;
  const CounterPlan(this.set, this.reasons);

  static CounterPlan vs(Team me, Team opp, List<Player> xi) {
    final s = <String, int>{'mentality': 2, 'pressing': 1, 'tempo': 1, 'width': 1, 'defLine': 1, 'passing': 1};
    final r = <String>[];
    final st = TacticFit.stamina(xi);
    final defAvg = xi.where((p) => p.pos == Pos.def).isEmpty ? 60.0 : xi.where((p) => p.pos == Pos.def).map((p) => p.def).reduce((a, b) => a + b) / xi.where((p) => p.pos == Pos.def).length;
    final gap = opp.strength - me.strength;
    if (gap > 6) {
      s['mentality'] = 1;
      s['defLine'] = 0;
      s['tempo'] = 1;
      r.add('الخصم أقوى: كتلة منخفضة وحذر');
    } else if (gap < -6) {
      s['mentality'] = 3;
      if (st >= 75) s['pressing'] = 2;
      if (defAvg >= 68) s['defLine'] = 2;
      r.add('أنت الأقوى: فرض الإيقاع والضغط');
    }
    if (opp.defLine >= 2) {
      s['passing'] = 2;
      s['tempo'] = max(s['tempo']!, 2);
      r.add('خصمك يرفع خط دفاعه: كرات خلفه وسرعة');
    }
    if (opp.pressing >= 2) {
      final longBall = xi.where((p) => p.pos != Pos.gk).fold<int>(0, (a, p) => a + p.pas) / 10 < 62;
      s['passing'] = longBall ? 2 : 0;
      r.add(longBall ? 'خصمك يضغط عالياً: تجاوز الضغط بكرات طويلة' : 'خصمك يضغط عالياً: تمريرات قصيرة سريعة لتخطي الضغط');
    }
    if (opp.mentality <= 1) {
      s['width'] = 2;
      s['passing'] = min(s['passing']!, 1);
      r.add('خصمك دفاعي: وسّع اللعب واصبر');
    }
    if (opp.mentality >= 3) {
      s['defLine'] = min(s['defLine']!, 1);
      s['passing'] = 2;
      r.add('خصمك مندفع: اترك له المساحة واضرب مرتدة');
    }
    if (opp.width >= 2) {
      s['width'] = min(s['width']!, 1);
      r.add('خصمك يلعب على الأطراف: لا توسّع أكثر من اللازم');
    }
    if (r.isEmpty) r.add('لا ميزة تكتيكية واضحة عند الخصم: حافظ على أسلوبك');
    return CounterPlan(s, r);
  }
}
