import 'dart:math';
import 'attributes.dart';
import 'models.dart';
import 'rivalries.dart';
import 'tactical_fit.dart';

class MatchEvent {
  final int minute;
  final String type; // goal, yellow, red, injury, sub, miss, save, penalty, info
  final String text;
  final bool home;
  final bool major;
  const MatchEvent(this.minute, this.type, this.text, this.home,
      {this.major = true});
}

class Slot {
  Pos pos;
  Player p;
  DPos? d; // المركز الدقيق للخانة في التشكيلة (null = بلا تفاصيل: عقوبة 0.85 لمن يخرج عن خطه)
  Slot(this.pos, this.p);

  /// كفاءة اللاعب في هذه الخانة حسب قرب مركزه الدقيق منها
  double get fit => d == null ? (p.pos == pos ? 1.0 : 0.85) : posFit(p.dpos, d!);

  double get rate {
    if (p.pos == pos && d == null) return p.effective;
    if (pos == Pos.gk) return p.pos == Pos.gk ? p.effective : p.effective * 0.2;
    if (p.pos == Pos.gk) return p.effective * 0.3;
    return p.effective * fit;
  }
}

/// معايرة المحرك على أرقام الدوريات الحقيقية (قابلة للضبط في اختبارات المعايرة)
class EngineTune {
  static double shotScale = 0.26, shotExp = 0.7, gkExp = 0.9, xgScale = 0.23;
}

/// إحصاءات أداء لاعب في المباراة (تُبنى منها التقييمات)
/// معايرة التقييمات (أسلوب Sofascore): القاعدة والتكبير
const kRateBase = 6.25, kRateScale = 0.68;

class PerfStat {
  int passes = 0, passOk = 0, keyPasses = 0, shots = 0, onTarget = 0, tackles = 0, saves = 0;
}

class Side {
  final Team team;
  final bool isHome;
  final bool isUser;
  late List<Slot> slots;
  final Set<Player> out = {};
  final Map<int, int> yellowCount = {};
  final Map<Player, double> ratings = {};
  final Map<Player, PerfStat> perf = {};

  /// دقيقة الدخول والخروج لحساب دقائق اللعب (للمشاركين الأساسيين الدخول 0)
  final Map<Player, int> enterMin = {}, leaveMin = {};
  int minutesOf(Player p) => ((leaveMin[p] ?? 90) - (enterMin[p] ?? 0)).clamp(0, 90).toInt();
  PerfStat ps(Player p) => perf.putIfAbsent(p, PerfStat.new);
  int goals = 0, shots = 0, onTarget = 0, poss = 0, subsLeft = 5, fouls = 0, corners = 0;
  int passes = 0, passOk = 0, offsides = 0, bigChances = 0, bigMissed = 0;
  double xg = 0;
  double mom = 0; // الزخم النفسي -1..1 (يتبدد بسرعة)
  /// قانون التبديل الحديث: 5 تبديلات في 3 فرص كحد أقصى (الاستراحة لا تُحتسب فرصة)
  int subWindows = 0;
  int? lastSubKey;
  final List<({int minute, Player out, Player inn})> subLog = [];

  /// مهارة التمرير: متوسط تمرير اللاعبين الميدانيين
  double get passSkill {
    final l = slots.where((s) => s.pos != Pos.gk).toList();
    return l.isEmpty ? 40 : l.fold(0.0, (a, s) => a + s.p.pas) / l.length;
  }
  int mentalityBoost = 0;

  /// الخطط المشروطة التي طُبّقت، والقيم الأصلية لاستعادتها بعد المباراة
  final Set<int> firedPlans = {};
  Map<String, int>? planBase;
  final Map<String, int> planSet = {};

  /// دقائق تسديدات الفريق (لتحليل شدة الهجوم عبر المباراة) وتكتيكه عند البداية
  final List<int> shotMins = [];
  final int startPress, startTempo;

  Side(this.team, this.isHome, this.isUser)
      : startPress = team.pressing,
        startTempo = team.tempo {
    if (isUser) {
      team.repairLineup();
    } else {
      team.applyAiStyle();
      team.autoPick();
    }
    final s = team.slots;
    slots = [for (var i = 0; i < 11; i++) Slot(s[i], team.lineup[i])];
    final ds = team.dslots;
    if (ds.length == 11) {
      for (var i = 0; i < 11; i++) {
        slots[i].d = ds[i];
      }
      // فريق الحاسوب يوزّع لاعبيه على مراكز كل خط بأفضل مطابقة؛ المستخدم يُحاسَب على اختياره لكل خانة
      if (!isUser) {
        for (final line in [Pos.def, Pos.mid, Pos.att]) {
          final idx = [for (var i = 0; i < 11; i++) if (slots[i].pos == line) i];
          if (idx.length < 2) continue;
          final asg = bestAssign([for (final i in idx) slots[i].p.dpos], [for (final i in idx) ds[i]]);
          for (var k = 0; k < idx.length; k++) {
            slots[idx[k]].d = ds[idx[asg[k]]];
          }
        }
      }
    }
    if (isUser) team.onMatchStart(team.lineup.take(11));
    for (final sl in slots) {
      sl.p.apps++;
      if (isUser && sl.p.promise == 1) sl.p.promStarts++;
      ratings[sl.p] = 6.0;
      enterMin[sl.p] = 0;
    }
  }

  void bump(Player p, double v) =>
      ratings[p] = ((ratings[p] ?? 6.0) + v).clamp(3.0, 10.0).toDouble();

  List<Player> get bench => team.squad
      .where((p) =>
          p.available && !out.contains(p) && !slots.any((s) => s.p == p))
      .toList()
    ..sort((a, b) => b.effective.compareTo(a.effective));

  int get mentality => (team.mentality + mentalityBoost).clamp(0, 4).toInt();

  int count(Pos p) => slots.where((s) => s.pos == p).length;

  double lineAvg(Pos p) {
    final l = slots.where((s) => s.pos == p).toList();
    if (l.isEmpty) return 25;
    return l.fold(0.0, (a, s) => a + s.rate) / l.length;
  }

  double get _man => pow(slots.length / 11, 1.5).toDouble();

  /// الانسجام وتحليل الطاقم
  double get _form => (0.97 + 0.06 * team.cohesion / 100) * (1 + 0.008 * team.analystLvl) * (slots.any((s) => s.p.trait == 'قائد') ? 1.01 : 1.0);

  (double, double, double) get _roleFx => team.roleEffect(slots.map((s) => s.p));

  /// ملاءمة التكتيك للاعبين (للمستخدم فقط): من -2.5% إلى +2%
  double get _fitFx => isUser ? TacticFit.factor(team, [for (final s in slots) s.p]) : 1.0;

  double get attackPower =>
      _fitFx *
      team.familiarityFactor *
      (1 + _roleFx.$1) *
      (0.55 * lineAvg(Pos.att) + 0.45 * lineAvg(Pos.mid)) *
      (1 + 0.03 * (mentality - 2)) *
      pow(max(1, count(Pos.att)) / 2, 0.25) *
      _form *
      _man;

  double get defensePower =>
      _fitFx *
      team.familiarityFactor *
      (1 + _roleFx.$3) *
      (0.6 * lineAvg(Pos.def) + 0.25 * lineAvg(Pos.mid) + 0.15 * lineAvg(Pos.gk)) *
      (1 - 0.025 * (mentality - 2)) *
      pow(max(1, count(Pos.def)) / 4, 0.3) *
      _form *
      _man;

  double get midPower =>
      _fitFx *
      team.familiarityFactor *
      (1 + _roleFx.$2) *
      lineAvg(Pos.mid) *
      (1 + 0.04 * (team.pressing - 1)) *
      (1 - 0.03 * (team.passing - 1)) *
      (1 + 0.025 * (team.defLine - 1)) *
      pow(max(1, count(Pos.mid)) / 4, 0.35) *
      _form *
      _man;
}

class MatchSim {
  final Side home, away;
  final Random rng;
  int minute = 0;
  final List<MatchEvent> events = [];

  /// يُستدعى عند كل هدف: المسجّل، صانع الهدف (إن وُجد)، وفريقه — لتسجيل إحصاءات كل بطولة
  void Function(Player shooter, Player? assister, Team team)? onGoal;

  /// موضع الكرة: x من 0 إلى 1 عرضاً، y من 0 (مرمى الضيف أعلى) إلى 1 (مرمى المضيف أسفل)
  double ballX = 0.5, ballY = 0.5;
  bool attackHome = true;

  /// الحكم: 0.75 متساهل … 1.3 صارم. والطقس: صافٍ/ممطر/حار/رياح
  late final double refStrict = 0.75 + rng.nextDouble() * 0.55;
  late final String weather = () {
    final r = rng.nextDouble();
    return r < 0.62 ? 'clear' : r < 0.78 ? 'rain' : r < 0.9 ? 'hot' : 'wind';
  }();
  /// خسارة جودة الأرضية عن الحدّ المقبول (85): تؤثر على الفريقين لأن الملعب واحد
  double get pitchLoss => (85 - home.team.pitch).clamp(0.0, 65.0).toDouble();

  String get weatherText => switch (weather) { 'rain' => '🌧 أجواء ممطرة', 'hot' => '☀️ حرارة مرتفعة', 'wind' => '💨 رياح قوية', _ => '⛅ طقس معتدل' };
  String get refText => refStrict > 1.12 ? 'حكم صارم' : refStrict < 0.9 ? 'حكم متساهل' : 'حكم متوازن';

  MatchSim(Team h, Team a,
      {bool userHome = false, bool userAway = false, Random? random})
      : home = Side(h, true, userHome),
        away = Side(a, false, userAway),
        rng = random ?? Random();

  /// الديربي: مستواه واسمه (0 = لقاء عادي)
  late final (int, String) derby = derbyOf(home.team.name, away.team.name);
  double get _heat => 1 + 0.12 * derby.$1;

  bool get finished => minute >= 90;

  int _pgh = 0, _pga = 0;

  /// أجواء ملعب الفريق (0..1): مستوى الملعب وحجم الجماهير/السمعة
  double crowdOf(Team t) => ((t.stadium - 1) / 4.0 * 0.5 + (t.reputation.clamp(1, 5) - 1) / 4.0 * 0.5).clamp(0.0, 1.0).toDouble();

  void _momentum() {
    for (final s in [home, away]) {
      s.mom *= 0.94;
    }
    if (home.goals != _pgh || away.goals != _pga) {
      void g(Side sc, Side co, int n) {
        for (var i = 0; i < n; i++) {
          sc.mom = (sc.mom + 0.45).clamp(-1.0, 1.0).toDouble();
          co.mom = (co.mom - 0.3).clamp(-1.0, 1.0).toDouble();
        }
      }
      g(home, away, home.goals - _pgh);
      g(away, home, away.goals - _pga);
      _pgh = home.goals;
      _pga = away.goals;
    }
  }

  int get homePoss =>
      minute == 0 ? 50 : (home.poss * 100 / minute).round().clamp(0, 100).toInt();
  int get awayPoss => 100 - homePoss;

  String get lastText => events.isEmpty ? 'صافرة البداية' : events.last.text;

  (Player, Side, double)? get manOfMatch {
    (Player, Side, double)? best;
    for (final s in [home, away]) {
      s.ratings.forEach((p, r) {
        if (best == null || r > best!.$3) best = (p, s, r);
      });
    }
    return best;
  }

  void _log(String type, String text, bool isHome, {bool major = true}) =>
      events.add(MatchEvent(minute, type, text, isHome, major: major));

  T _weighted<T>(List<T> items, List<double> w) {
    final total = w.fold(0.0, (a, b) => a + b);
    var r = rng.nextDouble() * total;
    for (var i = 0; i < items.length; i++) {
      r -= w[i];
      if (r <= 0) return items[i];
    }
    return items.last;
  }

  void _setBall(Side a, double prog, double spread) {
    final y = 0.62 - 0.54 * prog;
    ballY = a.isHome ? y : 1 - y;
    ballX = (0.5 + (rng.nextDouble() - 0.5) * spread).clamp(0.12, 0.88).toDouble();
  }

  Player? _gk(Side s) {
    final l = s.slots.where((x) => x.pos == Pos.gk).toList();
    return l.isEmpty ? null : l.first.p;
  }

  void simulateAll() {
    while (!finished) {
      step();
    }
  }

  /// الخطط المشروطة للمستخدم: تُطبَّق مرة واحدة عند تحقق الشرط، وتُستعاد قيمه الأصلية بعد النهاية
  void _applyPlans(Side s, Side o) {
    final plans = s.team.plans;
    for (var i = 0; i < plans.length; i++) {
      final pl = plans[i];
      if (s.firedPlans.contains(i) || minute < pl.min) continue;
      final ok = switch (pl.cond) {
        'trail' => s.goals < o.goals,
        'lead' => s.goals > o.goals,
        'draw' => s.goals == o.goals,
        'down' => s.slots.length < 11,
        'up' => o.slots.length < 11 && s.slots.length >= 11,
        _ => false,
      };
      if (!ok) continue;
      s.firedPlans.add(i);
      final a = kPlanActs[pl.act]!;
      s.planBase ??= {'m': s.team.mentality, 'p': s.team.pressing, 't': s.team.tempo, 'd': s.team.defLine};
      s.team
        ..mentality = a.$2
        ..pressing = a.$3
        ..tempo = a.$4
        ..defLine = a.$5;
      s.planSet..['m'] = a.$2..['p'] = a.$3..['t'] = a.$4..['d'] = a.$5;
      _log('info', '📋 خطتك المشروطة: ${kPlanConds[pl.cond]} ← ${a.$1}', s.isHome);
    }
  }

  /// بعد صافرة النهاية: تعود التكتيكات لقيمها الأصلية إن لم يغيّرها المستخدم يدوياً بعد تطبيق الخطة
  void _restorePlans() {
    for (final s in [home, away]) {
      final b = s.planBase;
      if (b == null) continue;
      if (s.team.mentality == s.planSet['m']) s.team.mentality = b['m']!;
      if (s.team.pressing == s.planSet['p']) s.team.pressing = b['p']!;
      if (s.team.tempo == s.planSet['t']) s.team.tempo = b['t']!;
      if (s.team.defLine == s.planSet['d']) s.team.defLine = b['d']!;
      s.planBase = null;
    }
  }

  void step() {
    if (finished) return;
    minute++;
    if (minute == 1 && derby.$1 > 0) _log('info', '🔥 ${derby.$2}: لقاء مشحون بين ${home.team.name} و${away.team.name}', true, major: false);
    if (minute == 1) {
      _log('info', '🟢 صافرة البداية', true, major: false);
      _log('info', '$weatherText • $refText${pitchLoss >= 12 ? ' • 🌱 أرضية سيئة' : ''}', true, major: false);
    }

    for (final s in [home, away]) {
      final f = 0.2 *
          (1 +
              0.3 * (s.team.pressing - 1) +
              0.2 * (s.team.tempo - 1) +
              0.1 * (s.team.defLine - 1));
      final wf = weather == 'hot' ? 1.25 : weather == 'rain' ? 1.08 : 1.0;
      for (final sl in s.slots) {
        sl.p.fitness = max(0, sl.p.fitness - f * wf);
        sl.p.load = min(100, sl.p.load + 0.14 * wf);
      }
    }

    for (final s in [home, away]) {
      if (s.isUser) _applyPlans(s, identical(s, home) ? away : home);
    }
    for (final s in [home, away]) {
      if (s.isUser) continue;
      final o = identical(s, home) ? away : home;
      s.mentalityBoost = 0;
      if (minute > 70 && s.goals < o.goals) s.mentalityBoost = 2;
      if (minute > 75 && s.goals > o.goals) s.mentalityBoost = -2;
      if (minute == 56 || minute == 66 || minute == 76) _aiSub(s);
    }

    _momentum();
    final hm = home.midPower * (1.03 + 0.07 * crowdOf(home.team)) * (1 + 0.06 * home.mom);
    final am = away.midPower * (1 + 0.06 * away.mom);
    final ph = pow(hm, 3) / (pow(hm, 3) + pow(am, 3));
    final homeAtt = rng.nextDouble() < ph;
    final a = homeAtt ? home : away;
    final d = homeAtt ? away : home;
    a.poss++;
    // تمريرات الاستحواذ: العدد يتبع أسلوب التمرير، والدقة تتبع مهارة اللاعبين
    final k = 5 + rng.nextInt(6) + (a.team.passing - 1);
    final okRate = (0.58 + 0.0042 * a.passSkill - 0.02 * (a.team.passing - 1) - 0.012 * (d.team.pressing - 1) - (weather == 'rain' ? 0.03 : weather == 'wind' ? 0.015 : 0) - 0.0005 * pitchLoss).clamp(0.55, 0.93);
    var ok = 0;
    for (var i = 0; i < k; i++) {
      if (rng.nextDouble() < okRate) ok++;
    }
    a.passes += k;
    a.passOk += ok;
    // نسب التمريرات للاعبين (الوسط والخلف أكثر تمريراً)
    final pc = a.slots.where((x) => x.pos != Pos.gk || rng.nextDouble() < 0.3).toList();
    if (pc.isNotEmpty) {
      final c1 = _weighted(pc, pc.map((x) => x.p.pas * (x.pos == Pos.mid ? 1.6 : x.pos == Pos.def ? 1.2 : 0.8)).toList()).p;
      final st = a.ps(c1);
      st.passes += k;
      st.passOk += ok;
    }
    // تدخل دفاعي للخصم
    if (rng.nextDouble() < 0.33) {
      final dc = d.slots.where((x) => x.pos != Pos.gk).toList();
      if (dc.isNotEmpty) {
        final tp = _weighted(dc, dc.map((x) => x.p.def * (x.pos == Pos.def ? 2.0 : x.pos == Pos.mid ? 1.3 : 0.5)).toList()).p;
        d.ps(tp).tackles++;
      }
    }
    if (rng.nextDouble() < 0.05 * (1 + 0.2 * (d.team.defLine - 1))) a.offsides++;
    attackHome = a.isHome;
    _setBall(a, rng.nextDouble() * 0.75, 0.85);

    final ratio = a.attackPower / max(1, d.defensePower);
    // عرض اللعب والتمرير المباشر يزيدان عدد الفرص، وخط دفاع الخصم المرتفع يترك مساحات خلفه
    final pShot = (EngineTune.shotScale *
            pow(ratio, EngineTune.shotExp) *
            (1 + 0.08 * (a.team.tempo - 1)) *
            (1 + 0.05 * (a.team.width - 1)) *
            (1 + 0.06 * (a.team.passing - 1)) *
            (1 + 0.07 * (d.team.defLine - 1)) *
            _matchup(a, d))
        .clamp(0.05, 0.6)
        .toDouble();
    if (rng.nextDouble() < pShot) {
      _shot(a, d);
    } else if (rng.nextDouble() < 0.0045 * refStrict) {
      _penalty(a, d);
    }

    _discipline(d);
    // خطر الإصابة يرتفع مع إرهاق التشكيلة (متوسط اللياقة)
    double tire(Side x) => x.slots.isEmpty ? 0.0 : 1 - x.slots.fold<double>(0, (a, e) => a + e.p.fitness) / (100.0 * x.slots.length);
    double ld(Side x) => x.slots.isEmpty ? 0.0 : x.slots.fold<double>(0, (a, e) => a + e.p.load) / (100.0 * x.slots.length);
    final hs = 1 + 1.6 * tire(home) + 1.2 * ld(home), as = 1 + 1.6 * tire(away) + 1.2 * ld(away);
    if (rng.nextDouble() < 0.0012 * (hs + as) / 2 * (1 + 0.008 * pitchLoss)) _injury(rng.nextDouble() * (hs + as) < hs ? home : away);

    if (minute == 60) _insights();
    if (minute == 45) _log('info', '⏸ نهاية الشوط الأول', true);
    if (minute == 90) {
      _finalRatings();
      _restorePlans();
      _log('info', '🏁 نهاية المباراة', true);
    }
  }

  /// خطة ضد خطة: اللعب العريض يستغل ثلاثي الدفاع ويتعثر أمام الخماسي، والكتلة المنخفضة تُصعّب التمرير القصير
  double _matchup(Side a, Side d) {
    var m = 1.0;
    final back = d.count(Pos.def);
    if (a.team.width >= 2) m *= back >= 5 ? 0.92 : (back <= 3 ? 1.08 : 1.0);
    if (a.team.width == 0) m *= back <= 3 ? 0.95 : 1.02;
    if (d.team.defLine == 0 && a.team.passing == 0) m *= 0.9;
    if (d.team.defLine == 0 && a.team.passing == 2 && a.team.tempo >= 2) m *= 0.97;
    if (d.team.pressing >= 2 && a.team.passing == 0 && a.passSkill < 62) m *= 0.94;
    final mid = a.count(Pos.mid) - d.count(Pos.mid);
    m *= 1 + 0.015 * mid.clamp(-2, 2);
    return m;
  }

  /// ملاحظات تكتيكية للمدرب عند الدقيقة 60
  void _insights() {
    for (final s in [home, away]) {
      if (!s.isUser || s.slots.isEmpty) continue;
      final o = identical(s, home) ? away : home;
      final fit = s.slots.fold<double>(0, (a, e) => a + e.p.fitness) / s.slots.length;
      if (fit < 68 && (s.team.pressing >= 2 || s.team.tempo >= 2)) {
        _log('info', '💡 الضغط والإيقاع العاليان أنهكا لاعبيك (لياقة ${fit.round()}%). فكّر بالتبديل أو خفض الضغط', s.isHome, major: false);
      }
      if (o.team.defLine == 2 && s.team.passing == 2) {
        _log('info', '💡 خط دفاع الخصم مرتفع: الكرات المباشرة خلفه فعّالة', s.isHome, major: false);
      }
      if (o.team.defLine == 0 && s.team.passing == 0) {
        _log('info', '💡 الخصم متراجع بكتلة منخفضة: جرّب الكرات المباشرة أو اللعب العريض', s.isHome, major: false);
      }
      if (s.team.width >= 2 && o.count(Pos.def) >= 5) {
        _log('info', '💡 دفاع الخصم بخمسة مدافعين يخنق الأطراف: ضيّق اللعب أو ادفع بمهاجم إضافي', s.isHome, major: false);
      }
    }
  }

  void _finalRatings() {
    for (final s in [home, away]) {
      final o = identical(s, home) ? away : home;
      final res = s.goals > o.goals ? 0.4 : (s.goals < o.goals ? -0.3 : 0.0);
      for (final e in s.perf.entries) {
        final st = e.value;
        var v = 0.0;
        if (st.passes >= 12) v += ((st.passOk / st.passes) - 0.78) * 1.6;
        v += 0.22 * min(st.keyPasses, 4) + 0.1 * st.onTarget - 0.03 * (st.shots - st.onTarget);
        v += 0.1 * min(st.tackles, 8) + 0.22 * min(st.saves, 7);
        s.bump(e.key, v);
      }
      for (final sl in s.slots) {
        s.bump(sl.p, res);
        final back = sl.pos == Pos.gk || sl.pos == Pos.def;
        if (o.goals == 0 && back) s.bump(sl.p, 0.5);
        if (o.goals >= 3 && back) s.bump(sl.p, -0.4);
      }
      // أسلوب Sofascore: تقييمات بين 3 و10 بمتوسط نحو 6.7، ومن لعب دقائق قليلة تقترب تقييماته من المتوسط
      for (final p in s.ratings.keys.toList()) {
        final k = (s.minutesOf(p) / 90).clamp(0.15, 1.0).toDouble();
        final raw = s.ratings[p]!;
        // الحراس يحصلون على تصديات كثيرة تضخّم تقييمهم، فنعدّل قليلاً
        final shaped = kRateBase + (raw - 6.0) * kRateScale * (0.35 + 0.65 * k) - (p.pos == Pos.gk ? 0.3 : 0.0);
        s.ratings[p] = ((shaped.clamp(3.0, 10.0)) * 10).round() / 10;
      }
      s.ratings.forEach((p, r) {
        p.ratingSum += r;
        p.rated++;
        p.addRating(r);
      });
    }
  }

  void _shot(Side a, Side d) {
    final cands = a.slots.where((s) => s.pos != Pos.gk).toList();
    if (cands.isEmpty) return;
    // رقابة لصيقة: وجود مراقِب عند الخصم يخفف خطورة أفضل مهاجميه
    final hasMarker = d.slots.any((s) => d.team.instr[s.p.id] == 'mark');
    final star = cands.reduce((x, y) => x.p.atk >= y.p.atk ? x : y).p;
    double ins(Player p) {
      var f = kInstr[a.team.instr[p.id]]?.$7 ?? 1.0;
      if (hasMarker && identical(p, star)) f *= 0.75;
      return f;
    }
    final w = cands
        .map((s) =>
            (s.pos == Pos.att ? 5.0 : s.pos == Pos.mid ? 2.0 : 0.6) *
            s.p.atk *
            ins(s.p) *
            (0.5 + 0.5 * s.p.fitness / 100))
        .toList();
    final shooter = _weighted(cands, w).p;
    a.shots++;
    a.shotMins.add(minute);
    a.ps(shooter).shots++;
    final creators = cands.where((x) => x.p != shooter).toList();
    if (creators.isNotEmpty && rng.nextDouble() < 0.65) {
      a.ps(_weighted(creators, creators.map((x) => x.p.pas.toDouble()).toList()).p).keyPasses++;
    }
    _setBall(a, 0.95, 0.45);
    final gkP = _gk(d);
    final gks = d.slots.where((s) => s.pos == Pos.gk).toList();
    final gkR = gks.isEmpty ? 30.0 : gks.first.rate;
    final q = shooter.atk * (0.7 + 0.3 * shooter.fitness / 100);
    final longI = a.team.instr[shooter.id] == 'longshot';

    final onT = (0.36 +
            0.004 * (q - 65) -
            (longI ? 0.05 : 0) -
            0.025 * (a.team.width - 1) -
            0.02 * (a.team.passing - 1))
        .clamp(0.2, 0.6);
    // جودة الفرصة: فرصة محققة (12%) ، قريبة (25%) ، بعيدة/ضغط (63%)
    final cr = rng.nextDouble();
    final big = cr < 0.12;
    final qf = big ? 2.3 : (cr < 0.37 ? 1.25 : 0.68);
    final xgShot = (EngineTune.xgScale * pow(q / max(20, gkR), EngineTune.gkExp) * qf).clamp(0.03, 0.85).toDouble();
    final onTf = big ? (onT + 0.12).clamp(0.2, 0.8).toDouble() : onT.toDouble();
    a.xg += onTf * xgShot;
    if (big) a.bigChances++;
    if (rng.nextDouble() > onTf) {
      if (big) {
        a.bigMissed++;
        a.bump(shooter, -0.25);
        _log('miss', '😱 ${shooter.name} يهدر فرصة محققة!', a.isHome);
      }
      if (!big && rng.nextDouble() < 0.35) {
        _log('miss', '${shooter.name} يسدد بعيداً عن المرمى', a.isHome,
            major: false);
      }
      if (rng.nextDouble() < 0.38) _corner(a);
      return;
    }
    a.onTarget++;
    a.ps(shooter).onTarget++;
    final pg = xgShot;
    if (rng.nextDouble() < pg) {
      // مراجعة الفيديو: أحياناً يُلغى الهدف (تسلل أو خطأ قبله)
      if (rng.nextDouble() < 0.035) {
        _log('info', '📺 VAR: مراجعة هدف ${shooter.name}...', a.isHome);
        if (rng.nextDouble() < 0.6) {
          a.onTarget--;
          a.offsides++;
          _log('miss', '🚫 أُلغي الهدف بعد مراجعة الفيديو (تسلل)', a.isHome);
          return;
        }
        _log('info', '✅ VAR يؤكد الهدف', a.isHome, major: false);
      }
      a.goals++;
      shooter.goals++;
      a.bump(shooter, 1.2);
      if (gkP != null) d.bump(gkP, -0.3);
      Player? assister;
      if (rng.nextDouble() < 0.7) {
        final c = a.slots.where((s) => s.p != shooter && s.pos != Pos.gk).toList();
        if (c.isNotEmpty) {
          assister = _weighted(c, c.map((s) => s.p.pas.toDouble()).toList()).p;
          assister.assists++;
          a.bump(assister, 0.6);
        }
      }
      onGoal?.call(shooter, assister, a.team);
      ballX = 0.5;
      ballY = a.isHome ? 0.01 : 0.99;
      _log(
          'goal',
          '⚽ هدف! ${shooter.name}${assister != null ? ' (تمريرة ${assister.name})' : ''}',
          a.isHome);
    } else {
      if (big) a.bigMissed++;
      if (gkP != null) {
        d.bump(gkP, big ? 0.7 : 0.4);
        d.ps(gkP).saves++;
      }
      if (rng.nextDouble() < 0.55) _corner(a);
      if (rng.nextDouble() < 0.6) {
        _log('save', '🧤 تصدٍّ رائع لتسديدة ${shooter.name}', a.isHome,
            major: false);
      }
    }
  }

  /// قوة اللاعب في الكرات الهوائية (الطول والمركز)
  double _aerial(Player x) => max(0.3, ((x.height ?? 178) - 168) / 8.0) * (x.pos == Pos.def ? 1.0 : x.pos == Pos.att ? 1.2 : 0.55);

  void _corner(Side a) {
    a.corners++;
    final d = identical(a, home) ? away : home;
    _log('info', '🚩 ركنية لصالح ${a.team.name}', a.isHome, major: false);
    final outf = a.slots.where((s) => s.pos != Pos.gk).toList();
    if (outf.length < 2) return;
    // المنفّذ: الأفضل تمريراً؛ المستقبِل: الأطول والأقوى هوائياً
    final taker = a.team.takerAmong(a.team.cornerTaker, outf.map((s) => s.p)) ?? outf.reduce((x, y) => x.p.pas >= y.p.pas ? x : y).p;
    final tg = outf.where((s) => s.p != taker).toList();
    final head = _weighted(tg, tg.map((s) => _aerial(s.p) * (0.6 + s.p.atk / 100)).toList()).p;
    final dd = d.slots.where((s) => s.pos != Pos.gk).toList();
    final defAer = dd.isEmpty ? 1.0 : dd.fold<double>(0, (q, s) => q + _aerial(s.p) * (s.pos == Pos.def ? 1.0 : 0.6)) / dd.length;
    final gkP = _gk(d);
    // أسلوب التنفيذ: القائم الأول/البعيد يرفعان الخطورة قليلاً، والقصيرة تقلل الرأسية وقد تتحول لتسديدة مفتوحة
    final st = a.team.cornerStyle;
    final styleF = switch (st) { 1 => 1.10, 2 => 1.06, 3 => 0.6, _ => 1.0 };
    // دفاع المناطق يخفف خطر الرأسيات الطويلة، والرجل لرجل أقوى أمام الكرات القصيرة والمفاجئة
    final defF = d.team.cornerDef == 1 ? (st == 3 ? 1.0 : 0.92) : (st == 3 ? 0.9 : 1.0);
    final p = (0.020 * styleF * defF * pow(taker.pas / 70, 1.5) * (_aerial(head) / 1.25) / max(0.5, defAer / 0.95) * (72 / max(40, gkP?.gk ?? 60))).clamp(0.004, 0.06).toDouble();
    a.xg += p;
    if (st == 3 && rng.nextDouble() < 0.3) {
      _log('info', '🚩 ركنية قصيرة من ${taker.name} وتبادل للكرة قرب المنطقة', a.isHome, major: false);
      _shot(a, d);
      return;
    }
    if (rng.nextDouble() >= p) {
      if (rng.nextDouble() < 0.18) _log('miss', '${head.name} يرأس الكرة من الركنية ولا تجد طريقها', a.isHome, major: false);
      return;
    }
    a.shots++;
    a.onTarget++;
    a.ps(head).shots++;
    a.ps(head).onTarget++;
    a.goals++;
    head.goals++;
    taker.assists++;
    a.bump(head, 1.2);
    a.bump(taker, 0.6);
    if (gkP != null) d.bump(gkP, -0.3);
    onGoal?.call(head, taker, a.team);
    ballX = 0.5;
    ballY = a.isHome ? 0.01 : 0.99;
    _log('goal', '⚽ هدف من ركنية! ${head.name} (تمريرة ${taker.name})', a.isHome);
  }

  /// ركلة حرة خطيرة بعد خطأ قرب منطقة الجزاء
  void _freeKick(Side a, Side d) {
    final outf = a.slots.where((s) => s.pos != Pos.gk).toList();
    if (outf.isEmpty) return;
    final taker = a.team.takerAmong(a.team.fkTaker, outf.map((s) => s.p)) ?? outf.reduce((x, y) => (x.p.pas + x.p.atk) >= (y.p.pas + y.p.atk) ? x : y).p;
    final skill = (taker.pas + taker.atk) / 2;
    final gkP = _gk(d);
    final p = (0.05 * pow(skill / 75, 2.2) * (70 / max(40, gkP?.gk ?? 60)) * (1 + 0.08 * a.team.perk('sp'))).clamp(0.008, 0.15).toDouble();
    a.xg += p;
    _log('info', '🎯 ركلة حرة خطيرة لصالح ${a.team.name}', a.isHome, major: false);
    if (rng.nextDouble() >= p) {
      if (rng.nextDouble() < 0.5) _log('miss', '${taker.name} يسدد الركلة الحرة وتمر بجوار القائم', a.isHome, major: false);
      return;
    }
    a.shots++;
    a.onTarget++;
    a.ps(taker).shots++;
    a.ps(taker).onTarget++;
    a.goals++;
    taker.goals++;
    a.bump(taker, 1.3);
    if (gkP != null) d.bump(gkP, -0.4);
    onGoal?.call(taker, null, a.team);
    ballX = 0.5;
    ballY = a.isHome ? 0.01 : 0.99;
    _log('goal', '⚽ هدف من ركلة حرة مباشرة! ${taker.name}', a.isHome);
  }

  void _penalty(Side a, Side d) {
    final att = a.slots.where((s) => s.pos != Pos.gk).toList();
    if (att.isEmpty) return;
    att.sort((x, y) => y.p.atk.compareTo(x.p.atk));
    final shooter = a.team.takerAmong(a.team.penTaker, att.map((s) => s.p)) ?? att.first.p;
    a.shots++;
    ballX = 0.5;
    ballY = a.isHome ? 0.12 : 0.88;
    _log('penalty', '⚠️ ركلة جزاء لصالح ${a.team.name}!', a.isHome);
    _log('info', '🎯 ${shooter.name} يتقدم لتنفيذ الركلة', a.isHome, major: false);
    final gkP = _gk(d);
    final p = (0.74 + 0.003 * (shooter.atk - 70) - 0.0012 * ((gkP?.gk ?? 65) - 65) + 0.012 * a.team.perk('sp')).clamp(0.55, 0.92).toDouble();
    a.xg += p;
    if (rng.nextDouble() < p) {
      a.onTarget++;
      a.goals++;
      shooter.goals++;
      onGoal?.call(shooter, null, a.team);
      a.bump(shooter, 1.0);
      if (gkP != null) d.bump(gkP, -0.3);
      ballY = a.isHome ? 0.01 : 0.99;
      _log('goal', '⚽ هدف من ركلة جزاء! ${shooter.name}', a.isHome);
    } else {
      a.bump(shooter, -0.8);
      a.mom = (a.mom - 0.35).clamp(-1.0, 1.0).toDouble();
      d.mom = (d.mom + 0.2).clamp(-1.0, 1.0).toDouble();
      if (gkP != null) d.bump(gkP, 0.6);
      _log('miss', '❌ ${shooter.name} يهدر ركلة الجزاء!', a.isHome);
    }
  }

  void _discipline(Side d) {
    if (d.slots.isEmpty) return;
    if (rng.nextDouble() < 0.24 * refStrict * _heat * (1 + 0.25 * (d.team.pressing - 1))) {
      d.fouls++;
      if (rng.nextDouble() < 0.085) _freeKick(identical(d, home) ? away : home, d);
    }
    // انحياز الحكم الخفيف لأصحاب الأرض (أجواء الملعب تضغط على الحكم)
    final bias = d.isHome ? 1 - 0.1 * crowdOf(d.team) : 1 + 0.1 * crowdOf(identical(d, home) ? away.team : home.team);
    if (rng.nextDouble() < 0.04 * refStrict * _heat * bias * (1 + 0.4 * (d.team.pressing - 1))) {
      final c = d.slots.where((s) => s.pos != Pos.gk).toList();
      if (c.isEmpty) return;
      final sl = _weighted(
          c,
          c
              .map((s) => (s.pos == Pos.def ? 3.0 : s.pos == Pos.mid ? 2.5 : 1.0) * (s.p.trait == 'متقلب' ? 1.8 : 1.0) * ((d.yellowCount[s.p.id] ?? 0) > 0 ? 0.2 : 1.0))
              .toList());
      final p = sl.p;
      final n = (d.yellowCount[p.id] ?? 0) + 1;
      d.yellowCount[p.id] = n;
      p.yellows++;
      d.bump(p, -0.3);
      if (n >= 2) {
        _log('yellow', '🟨 إنذار ثانٍ للاعب ${p.name}', d.isHome);
        _sendOff(d, sl, 'إنذار ثانٍ وطرد', 1);
      } else {
        _log('yellow', '🟨 إنذار للاعب ${p.name}', d.isHome);
        if (p.yellows % 5 == 0) {
          p.suspendedMatches = max(p.suspendedMatches, p.yellows >= 10 ? 2 : 1);
          _log('info', '⛔ ${p.name} بلغ ${p.yellows} إنذارات ويغيب عن المباراة القادمة', d.isHome, major: false);
        }
      }
    }
    if (rng.nextDouble() < 0.00018) {
      final c = d.slots.where((s) => s.pos != Pos.gk).toList();
      if (c.isNotEmpty) {
        _sendOff(d, c[rng.nextInt(c.length)], 'بطاقة حمراء مباشرة', 2);
      }
    }
  }

  void _sendOff(Side d, Slot sl, String why, int games) {
    d.bump(sl.p, -1.5);
    d.mom = (d.mom - 0.4).clamp(-1.0, 1.0).toDouble();
    d.slots.remove(sl);
    d.out.add(sl.p);
    sl.p.suspendedMatches = max(sl.p.suspendedMatches, games);
    _log('red', '🟥 $why: ${sl.p.name}! الفريق يكمل بعشرة لاعبين', d.isHome);
  }

  void _injury(Side s) {
    if (s.slots.isEmpty) return;
    // الأكثر إرهاقاً والأكبر سناً ومن تكررت إصاباته أكثر عرضة
    double risk(Player x) => (110 - x.fitness) * (x.age >= 31 ? 1.5 : x.age >= 28 ? 1.2 : 1.0) * (1 + 0.12 * min(x.injuryCount, 5)) * (1 + x.load / 70) * x.fragilityFactor;
    final sl = _weighted(s.slots, s.slots.map((x) => risk(x.p)).toList());
    final p = sl.p;
    final old = p.age >= 31 ? 2 : p.age >= 28 ? 1 : 0;
    // نوع الإصابة: الإرهاق يزيد الشدّ العضلي والأوتار؛ الاحتكاك يسبّب الكاحل والركبة والكدمات
    final lf = p.load / 100;
    final kinds = <(String, double, int, int)>[
      ('شد عضلي', 26 + 30 * lf, 1, 4),
      ('إصابة الأوتار الخلفية', 12 + 16 * lf, 2, 6),
      ('التواء الكاحل', 18, 1, 5),
      ('كدمة قوية', 14, 1, 2),
      ('ارتجاج', 3, 1, 2),
      ('إصابة الركبة', 7, 4, 12),
      ('كسر', 2.5, 6, 12),
      ('تمزق الرباط الصليبي', 1.1 + 0.6 * lf, 24, 40),
    ];
    var r = rng.nextDouble() * kinds.fold<double>(0, (a, e) => a + e.$2);
    var kind = kinds.first;
    for (final k in kinds) {
      r -= k.$2;
      if (r < 0) {
        kind = k;
        break;
      }
    }
    p.injType = kind.$1;
    p.injuredWeeks = kind.$3 + rng.nextInt(kind.$4 - kind.$3 + 1) + (kind.$4 <= 6 ? old : old * 2) + (rng.nextDouble() < 0.03 * min(p.injuryCount, 4) ? 2 : 0);
    if (kind.$4 >= 40) {
      // الرباط الصليبي يترك أثراً دائماً خفيفاً على القدرات
      int d(int v) => max(20, v - 1 - rng.nextInt(3));
      p
        ..atk = d(p.atk)
        ..def = d(p.def)
        ..pas = d(p.pas);
    }
    p.injuryCount++;
    _log('injury', '🚑 إصابة ${p.name} — ${kind.$1} (${p.injuredWeeks} أسابيع)', s.isHome);
    Player? rep;
    if (s.subsLeft > 0) {
      final same = s.bench.where((b) => b.pos == sl.pos).toList();
      final other =
          s.bench.where((b) => b.pos != Pos.gk && sl.pos != Pos.gk).toList();
      rep = same.isNotEmpty ? same.first : (other.isNotEmpty ? other.first : null);
    }
    s.out.add(p);
    if (rep == null) {
      s.slots.remove(sl);
    } else {
      _doSub(s, sl, rep);
    }
  }

  void _doSub(Side s, Slot sl, Player inP, {bool half = false}) {
    s.subsLeft--;
    final key = half ? -1 : minute;
    if (s.lastSubKey != key) {
      if (!half) s.subWindows++;
      s.lastSubKey = key;
    }
    s.out.add(sl.p);
    s.leaveMin[sl.p] = minute;
    s.enterMin[inP] = minute;
    s.subLog.add((minute: minute, out: sl.p, inn: inP));
    _log('sub', '🔄 يدخل ${inP.name} بدلاً من ${sl.p.name}', s.isHome);
    sl.p = inP;
    inP.apps++;
    s.ratings.putIfAbsent(inP, () => 6.0);
  }

  void _aiSub(Side s) {
    if (s.subsLeft <= 0) return;
    if (s.subWindows >= 3 && s.lastSubKey != minute) return;
    final tired = s.slots.where((x) => x.pos != Pos.gk).toList()
      ..sort((a, b) => a.p.fitness.compareTo(b.p.fitness));
    if (tired.isEmpty || tired.first.p.fitness > 78) return;
    final sl = tired.first;
    final bs = s.bench.where((b) => b.pos == sl.pos).toList();
    if (bs.isEmpty) return;
    _doSub(s, sl, bs.first);
  }

  /// سبب منع التبديل (null = مسموح): التبديلات الخمسة والفرص الثلاث، والاستراحة لا تُحتسب فرصة
  String? subBlock(Side s, {bool half = false}) {
    if (finished) return 'انتهت المباراة';
    if (s.subsLeft <= 0) return 'استنفدت التبديلات الخمسة';
    final key = half ? -1 : minute;
    if (!half && s.lastSubKey != key && s.subWindows >= 3) {
      return 'استنفدت فرص التبديل الثلاث (الاستراحة بين الشوطين لا تُحتسب)';
    }
    return null;
  }

  /// تبديل بقرار المدرب: يعيد null عند النجاح أو سبب الرفض. اللاعب الذي خرج لا يعود
  String? substitute(Side s, Player outP, Player inP, {bool half = false}) {
    final why = subBlock(s, half: half);
    if (why != null) return why;
    final l = s.slots.where((x) => x.p == outP).toList();
    if (l.isEmpty) return 'اللاعب ليس في الملعب';
    if (!s.bench.contains(inP)) return 'اللاعب غير متاح على مقاعد البدلاء';
    _doSub(s, l.first, inP, half: half);
    return null;
  }

  /// حديث الاستراحة: 0 تشجيع، 1 تحدٍّ (مخاطرة)، 2 تهدئة
  String teamTalk(Side s, int kind) {
    final o = identical(s, home) ? away : home;
    final trailing = s.goals < o.goals;
    var msg = '';
    for (final sl in s.slots) {
      final p = sl.p;
      switch (kind) {
        case 0:
          p.morale = (p.morale + (trailing ? 7 : 4)).clamp(20, 100).toDouble();
        case 1:
          p.morale = (p.morale + (rng.nextDouble() < 0.6 ? 8 : -6)).clamp(20, 100).toDouble();
        default:
          p.morale = (p.morale + 2).clamp(20, 100).toDouble();
          p.fitness = (p.fitness + 3).clamp(0, 100).toDouble();
      }
    }
    msg = switch (kind) {
      0 => 'شجّعت اللاعبين وبثثت فيهم الثقة 👏',
      1 => 'تحدّيت اللاعبين… لنرَ كيف سيستجيبون 🔥',
      _ => 'هدّأت الأجواء وطلبت التركيز 🧘',
    };
    return msg;
  }
}
