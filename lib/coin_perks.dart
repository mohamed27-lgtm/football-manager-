part of 'game_state.dart';

/// صفقة مقترحة من مساعد السوق
class MarketPick {
  final Player p;
  final double price, score;
  final int lvl; // رغبة اللاعب 0 متحمس … 2 متردد
  final List<String> why;
  const MarketPick(this.p, this.price, this.score, this.lvl, this.why);
}

/// تقرير الفحص الطبي المسبق
class MedicalReport {
  final double failChance;
  final String fragility, verdict;
  final int injuries;
  final List<String> notes;
  const MedicalReport(this.failChance, this.fragility, this.injuries, this.verdict, this.notes);
}

/// سطر في خطة التجديد الجماعي
class RenewLine {
  final Player p;
  final double wage, bonus;
  final int years;
  const RenewLine(this.p, this.wage, this.years, this.bonus);
}

class BulkRenewPlan {
  final List<RenewLine> lines;
  final List<String> notes;
  final double wageDelta, cost;
  const BulkRenewPlan(this.lines, this.notes, this.wageDelta, this.cost);
}

/// خدمات مكتب المدرب: تُشترى بكوينز اللعبة وتوفّر الوقت دون أن تكسر الواقعية
/// (لا شفاء سحري ولا لاعبون أساطير ولا درع إقالة)
extension CoinPerks on GameState {
  static const costAssistant = 35;
  static const costMedical = 25;
  static const costPlan = 30;
  static const costBulk = 40;
  static const costRehab = 40;
  static const costBuild = 35;
  static const costNetwork = 150;
  static const costWindow = 80;
  static const costRetry = 30;
  static const costPriority = 50;
  static const costStadiumName = 60;

  String? _needCoins(int c) => Wallet.i.coins < c ? 'الكوينز غير كافية ($c مطلوبة)' : null;

  bool get windowExtended => windowExtSeason == season && week < windowExtUntil;
  bool get priorityActive => prioritySeason == season && week < priorityUntil;
  bool get scoutNetActive => scoutNetSeason == season;

  // ───────── مساعد السوق الذكي ─────────
  /// أفضل 5 لاعبين متاحين يناسبون ميزانيتك ومراكز تشكيلتك ومستعدون للانتقال. لا يُخصم شيء إن لم يجد.
  (String?, List<MarketPick>) marketAssistant() {
    final c = _needCoins(costAssistant);
    if (c != null) return (c, const []);
    final mine = {for (final p in user.squad) p.id};
    final seen = <int>{};
    final out = <MarketPick>[];
    final ds = user.dslots;
    for (final p in [...market, ...freeAgents.where((x) => !x.filler)]) {
      if (!seen.add(p.id) || mine.contains(p.id) || p.onLoan || p.filler) continue;
      if (negoBlock(p) != null || notForSale(p)) continue;
      final (lvl, reasons) = interestLevel(p);
      if (lvl >= 3) continue;
      final price = buyPrice(p);
      if (price > user.budget * 0.9) continue;
      final mates = user.squad.where((x) => x.pos == p.pos && !x.filler).toList()..sort((a, b) => b.overall.compareTo(a.overall));
      final starters = p.pos == Pos.gk ? 1 : (p.pos == Pos.att ? 3 : 4);
      final bar = mates.length >= starters ? mates[starters - 1].overall : 0;
      final gain = (p.overall - bar).toDouble();
      final fit = ds.map((d) => posFit(p.dpos, d)).reduce(max);
      final prospect = p.age <= 22 && p.potential >= bar + 6;
      if (gain <= 0 && !prospect) continue;
      final score = max(gain, 0) * fit + (p.age <= 23 ? (p.potential - p.overall) * 0.25 : 0) - price / max(1.0, user.budget) * 10 + (3 - lvl) * 1.2;
      final why = <String>[
        if (gain > 0) 'يتفوق على أساسيّ مركزه بـ ${gain.round()} نقاط' else 'موهبة صاعدة (${p.overall} ← ${p.potential})',
        p.free ? 'حرّ بلا مقابل (مكافأة توقيع فقط)' : 'سعره ${money1(price)} ضمن ميزانيتك',
        GameStateInterest.names[lvl],
        if (fit < 0.95) 'مركزه ${dposAr(p.dpos)} لا يطابق خانات تشكيلتك تماماً',
        if (reasons.isNotEmpty && lvl > 0) reasons.first,
      ];
      out.add(MarketPick(p, price, score, lvl, why));
    }
    if (out.isEmpty) return ('لم يجد المساعد صفقة مناسبة لميزانيتك وتشكيلتك الآن', const []);
    out.sort((a, b) => b.score.compareTo(a.score));
    Wallet.i.spend(costAssistant);
    return (null, out.take(5).toList());
  }

  // ───────── الفحص الطبي المسبق ─────────
  /// احتمال فشل الفحص عند التوقيع: العمر والإصابة الحالية وهشاشة البنية وكثرة الإصابات السابقة
  double medicalFailChance(Player p) =>
      ((0.03 + max(0, p.age - 28) * 0.012 + (p.injuredWeeks > 0 ? 0.04 : 0)) * p.fragilityFactor + 0.01 * min(p.injuryCount, 3)).clamp(0.01, 0.6).toDouble();

  MedicalReport _medReport(Player p) {
    final f = medicalFailChance(p);
    final notes = <String>[
      if (p.injuredWeeks > 0) 'مصاب حالياً (${p.injuredWeeks} أسابيع) وهذا يرفع خطر الفحص',
      if (p.age >= 31) 'عمره ${p.age}: الجسم يتراجع والفحص أصعب',
      if (p.fragility < 0) 'بنية هشّة: عرضة لإصابات متكررة',
      if (p.fragility > 0) 'بنية متينة: خطر إصابة أقل من المعتاد',
      if (p.injuryCount >= 3) 'سجل إصابات طويل (${p.injuryCount})',
      for (final l in p.injLog.reversed.take(2)) 'إصابة سابقة: ${l.split('|').skip(1).join(' — ')} أسابيع',
    ];
    final verdict = f < 0.06 ? 'سليم: يمكنك التفاوض بثقة' : (f < 0.12 ? 'مقبول: خطر محدود' : (f < 0.2 ? 'مرتفع: فكّر قبل إهدار جولات التفاوض' : 'خطير: الأرجح أن يفشل الفحص أو يتكرر غيابه'));
    return MedicalReport(f, p.fragilityLabel, p.injuryCount, verdict, notes);
  }

  /// يُخصم مرة واحدة لكل لاعب؛ التكرار مجاني
  (String?, MedicalReport?) medicalCheck(Player p) {
    if (!medPaid.contains(p.id)) {
      final c = _needCoins(costMedical);
      if (c != null) return (c, null);
      Wallet.i.spend(costMedical);
      medPaid.add(p.id);
      unawaited(save());
      notifyListeners();
    }
    return (null, _medReport(p));
  }

  // ───────── تجهيز خطة المباراة ─────────
  /// يختار التشكيلة بحسب اللياقة والإرهاق والمركز الدقيق، ويطبّق التكتيك المضاد للخصم، ويحدّد منفّذي الكرات الثابتة
  (String?, List<String>) matchPlan() {
    final f = userFixture;
    if (f == null || seasonOver) return ('لا توجد مباراة قادمة', const []);
    final c = _needCoins(costPlan);
    if (c != null) return (c, const []);
    final opp = team(f.home == user.id ? f.away : f.home);
    Wallet.i.spend(costPlan);
    user.autoPick(rotate: true);
    final xi = user.lineup.take(11).toList();
    final plan = CounterPlan.vs(user, opp, xi);
    setMentality(plan.set['mentality']!);
    setPressing(plan.set['pressing']!);
    setTempo(plan.set['tempo']!);
    setWidth(plan.set['width']!);
    setDefLine(plan.set['defLine']!);
    setPassing(plan.set['passing']!);
    final field = xi.where((p) => p.pos != Pos.gk).toList();
    if (field.isNotEmpty) {
      Player best(double Function(Player) k) => field.reduce((a, b) => k(a) >= k(b) ? a : b);
      setTaker(0, best((p) => p.atk * 1.0 + p.morale * 0.1).id);
      setTaker(1, best((p) => p.pas * 0.6 + p.atk * 0.4).id);
      setTaker(2, best((p) => p.pas * 1.0).id);
    }
    final tired = user.squad.where((p) => p.available && p.load >= 65).length;
    final lines = <String>[
      'التشكيلة: ${user.formation.name} باختيار حسب اللياقة والمركز الدقيق',
      ...plan.reasons,
      if (tired > 0) '$tired لاعبين مرهقون أُريحوا قدر الإمكان',
      'منفّذو الكرات الثابتة محدّدون (جزاء، حرة، ركنية)',
    ];
    news.insert(0, '📋 جهّز مساعدوك خطة مباراة ${opp.name}');
    unawaited(save());
    notifyListeners();
    return (null, lines);
  }

  // ───────── مُحسِّن تجديد العقود الجماعي ─────────
  /// يقترح تجديد لاعبي العقود المنتهية بأقل رواتب مقبولة ضمن سقف الرواتب وهيكلها (بلا تنفيذ ولا خصم)
  BulkRenewPlan planBulkRenewal({int maxPlayers = 8}) {
    final cands = user.squad.where((p) => !p.filler && !p.onLoan && p.contract <= 1 && p.age <= 35 && p.overall >= 58).toList()..sort((a, b) => b.overall.compareTo(a.overall));
    final notes = <String>[];
    if (cands.isEmpty) return const BulkRenewPlan([], ['لا يوجد لاعبون تحتاج عقودهم تجديداً الآن'], 0, 0);
    final others = user.squad.where((p) => !p.filler && !cands.contains(p)).map((p) => p.wage).fold<double>(0, max);
    final cap = others > 0 ? others * 1.4 : double.infinity;
    final lines = <RenewLine>[];
    var delta = 0.0, cost = 0.0;
    final weeklyRev = week >= 6 && ffpRevenue > 0 ? ffpRevenue / week : 0.0;
    for (final p in cands.take(maxPlayers)) {
      final wage = (renewDemand(p) * 1000).ceil() / 1000;
      if (wage >= cap) {
        notes.add('${p.name}: يطلب ${(wage * 1000).round()}K فوق هيكل الرواتب (غيرة محتملة) — فاوضه يدوياً');
        continue;
      }
      final years = p.age <= 29 ? 4 : (p.age <= 32 ? 2 : 1);
      final bonus = renewBonus(wage);
      final fee = agentFee(bonus);
      final d = wage - p.wage;
      if (cost + bonus + fee > user.budget * 0.5) {
        notes.add('${p.name}: تجاوز سقف إنفاق التجديدات (50% من الميزانية)');
        continue;
      }
      if (weeklyRev > 0 && (weeklyWages + staffWages + delta + d) / weeklyRev > 0.85) {
        notes.add('${p.name}: سيرفع الرواتب فوق 85% من الإيرادات (حد اللعب المالي)');
        continue;
      }
      lines.add(RenewLine(p, wage, years, bonus + fee));
      delta += d;
      cost += bonus + fee;
    }
    if (lines.isEmpty && notes.isEmpty) notes.add('لا تجديد مناسب ضمن الحدود');
    return BulkRenewPlan(lines, notes, delta, cost);
  }

  /// ينفّذ الخطة (يُخصم الثمن إن نُفّذ تجديد واحد على الأقل)
  (String?, int) executeBulkRenewal(BulkRenewPlan plan) {
    if (plan.lines.isEmpty) return ('لا يوجد ما يُجدَّد', 0);
    final c = _needCoins(costBulk);
    if (c != null) return (c, 0);
    var done = 0;
    for (final l in plan.lines) {
      if (!user.squad.contains(l.p)) continue;
      if (renewOffer(l.p, l.wage, l.years).status == 'accept') done++;
    }
    if (done == 0) return ('رفض اللاعبون العروض (لم يُخصم شيء)', 0);
    Wallet.i.spend(costBulk);
    news.insert(0, '🧾 جُدّدت عقود $done لاعبين دفعة واحدة بتوازن رواتب');
    unawaited(save());
    notifyListeners();
    return (null, done);
  }

  // ───────── برنامج التأهيل المكثف ─────────
  bool rehabDone(Player p) => rehabMark[p.id] == p.injuryCount;

  /// يقلّص إصابة قائمة أسبوعاً (أو أسبوعين لإصابة 6 أسابيع فأكثر)، مرة لكل إصابة
  String? intensiveRehab(Player p) {
    if (p.injuredWeeks < 2) return 'الإصابة قصيرة: لا تحتاج برنامجاً مكثفاً';
    if (rehabDone(p)) return 'خضع اللاعب لبرنامج تأهيل لهذه الإصابة بالفعل';
    final c = _needCoins(costRehab);
    if (c != null) return c;
    Wallet.i.spend(costRehab);
    final cut = p.injuredWeeks >= 6 ? 2 : 1;
    final before = p.injuredWeeks;
    p.injuredWeeks = max(1, p.injuredWeeks - cut);
    rehabMark[p.id] = p.injuryCount;
    news.insert(0, '🩺 برنامج تأهيل مكثف لـ ${p.name}: من $before إلى ${p.injuredWeeks} أسابيع');
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── تسريع بناء المنشآت ─────────
  bool buildRushed(Project p) => coinRushed.contains('${p.kind}${p.toLevel}');

  /// يقلّص المتبقي من مدة المشروع للنصف (مرة لكل مشروع، ويجتمع مع التسريع المالي وإضافة العمّال)
  String? coinRush(String kind) {
    final p = projectOf(kind);
    if (p == null) return 'لا يوجد مشروع';
    if (buildRushed(p)) return 'سبق تسريع هذا المشروع بالكوينز';
    if (p.left <= 1) return 'المشروع على وشك الانتهاء';
    final c = _needCoins(costBuild);
    if (c != null) return c;
    Wallet.i.spend(costBuild);
    coinRushed.add('${p.kind}${p.toLevel}');
    p.left = max(1, (p.left / 2).ceil());
    news.insert(0, '👷 مقاولون إضافيون لمشروع ${FacilitiesLogic.facNames[p.kind]}: يتبقى ${p.left} أسابيع');
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── شبكة الكشافة العالمية (موسم كامل) ─────────
  List<Player> _netFinds(int youth, int expiring) {
    final have = {for (final p in market) p.id};
    final mine = {for (final p in user.squad) p.id};
    final yp = <Player>[], ep = <Player>[];
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user) continue;
      for (final p in t.squad) {
        if (p.onLoan || p.filler || have.contains(p.id) || mine.contains(p.id)) continue;
        p.club = t.name;
        if (p.age <= 21 && p.potential >= 78) {
          yp.add(p);
        } else if (p.contract <= 1 && p.overall >= max(60, user.strength - 4) && p.age <= 33) {
          ep.add(p);
        }
      }
    }
    yp.sort((a, b) => b.potential.compareTo(a.potential));
    ep.sort((a, b) => b.overall.compareTo(a.overall));
    final y = yp.take(25).toList()..shuffle(rng);
    final e = ep.take(25).toList()..shuffle(rng);
    return [...y.take(youth), ...e.take(expiring)];
  }

  void _netAdd(List<Player> found) {
    for (final p in found) {
      market.add(Player.fromJson(p.toJson())..club = p.club);
      scoutFound.add(p.id);
    }
  }

  /// يفعّل الشبكة للموسم: دفعة اكتشافات فورية ثم اكتشاف جديد كل أسبوعين
  String? scoutNetwork() {
    if (scoutNetActive) return 'الشبكة مفعّلة طوال هذا الموسم';
    final c = _needCoins(costNetwork);
    if (c != null) return c;
    final first = _netFinds(4, 4);
    if (first.isEmpty) return 'لم تجد الشبكة لاعبين جدداً الآن';
    Wallet.i.spend(costNetwork);
    scoutNetSeason = season;
    _netAdd(first);
    news.insert(0, '🌍 شبكة الكشافة العالمية: ${first.length} اكتشافاً جديداً بينهم ${first.take(3).map((p) => p.name).join('، ')}');
    unawaited(save());
    notifyListeners();
    return null;
  }

  void _scoutNetWeekly() {
    if (!scoutNetActive || week % 2 != 0) return;
    final f = _netFinds(1, 1);
    if (f.isEmpty) return;
    _netAdd(f);
    news.insert(0, '🌍 شبكة الكشافة: اكتشاف جديد — ${f.map((p) => p.name).join('، ')}');
  }

  // ───────── خدمات أخرى واقعية ─────────
  /// تمديد النافذة جولتين بعد إغلاقها (مرة في الموسم، ويُشترى والنافذة مفتوحة)
  String? extendWindow() {
    if (!windowOpen) return 'النافذة مغلقة الآن؛ اشترِ التمديد وهي مفتوحة';
    if (windowExtSeason == season) return 'استخدمت التمديد في هذا الموسم';
    final c = _needCoins(costWindow);
    if (c != null) return c;
    final h = rounds.length ~/ 2;
    final end = week < 4 ? 4 : h + 3;
    Wallet.i.spend(costWindow);
    windowExtSeason = season;
    windowExtUntil = end + 2;
    news.insert(0, '⏱ مُدّدت نافذة الانتقالات جولتين إضافيتين');
    unawaited(save());
    notifyListeners();
    return null;
  }

  /// إعادة التفاوض بعد انسحاب البائع أو اللاعب (يعيد فتح الجولات الثلاث)
  String? retryNegotiation(Player p) {
    final c = _needCoins(costRetry);
    if (c != null) return c;
    Wallet.i.spend(costRetry);
    _reserve.remove(p.id);
    _rivalHeat.remove(p.id);
    negoLockMap.remove(p.id);
    if (p.club != null) clubAngerMap.remove(p.club!);
    notifyListeners();
    return null;
  }

  /// أولوية التفاوض: لا يتدخل أي نادٍ منافس في صفقاتك لأربع جولات
  String? buyPriority() {
    if (priorityActive) return 'الأولوية مفعّلة بالفعل';
    final c = _needCoins(costPriority);
    if (c != null) return c;
    Wallet.i.spend(costPriority);
    prioritySeason = season;
    priorityUntil = week + 4;
    news.insert(0, '🥇 أولوية التفاوض مفعّلة لأربع جولات: لن يخطف منافس صفقاتك');
    unawaited(save());
    notifyListeners();
    return null;
  }

  /// اسم الملعب: تغييره بكوينز (يظهر في صفحة الملعب)
  String? renameStadium(String name) {
    final n = name.trim();
    if (n.length < 3 || n.length > 30) return 'الاسم من 3 إلى 30 حرفاً';
    final c = _needCoins(costStadiumName);
    if (c != null) return c;
    Wallet.i.spend(costStadiumName);
    user.venue = n;
    news.insert(0, '🏟️ أصبح اسم ملعبك: $n');
    unawaited(save());
    notifyListeners();
    return null;
  }
}

/// أسماء مستويات رغبة اللاعب (مرجع للعرض)
class GameStateInterest {
  static const names = ['متحمس للانضمام', 'مهتم بالانضمام', 'متردد ويطلب راتباً أعلى', 'غير مهتم وقد يرفض'];
}
