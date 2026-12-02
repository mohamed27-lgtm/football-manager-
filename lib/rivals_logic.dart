part of 'game_state.dart';

/// تقوية الأندية المنافسة: اقتصاد أسبوعي، استثمارات تتناسب مع تفوقك، واستحواذات مفاجئة
extension RivalsLogic on GameState {
  double _sqVal(Team t) => t.squad.fold(0.0, (a, p) => a + p.value);

  /// دخل أسبوعي صافٍ للأندية الأخرى (كانت ميزانياتها تتغير بالصفقات فقط)
  void aiEconomy() {
    for (final t in teams) {
      if (t == user) continue;
      final sv = _sqVal(t);
      final cap = 40 + sv * 0.5;
      if (t.budget < cap) t.budget = min(cap, t.budget + 0.1 + sv * 0.0012);
    }
  }

  /// ينفق النادي على أفضل ما يجد خارج دوريك (نجوم أجانب/دوريات أخرى)
  bool _splurge(Team t) {
    final need = _needOf(t);
    final owners = [...foreign.values, ...upper, ...lower];
    Player? best;
    Team? from;
    for (final o in owners) {
      if (o.squad.length <= 19) continue;
      for (final p in o.squad) {
        if (p.filler || p.onLoan || p.overall < t.strength + 1 || p.overall > t.strength + 10) continue;
        if (p.value * 1.1 > t.budget * 0.9) continue;
        final pref = need != null && p.pos == need ? 2 : 0;
        if (best == null || p.overall + pref > best.overall + (need != null && best.pos == need ? 2 : 0)) {
          best = p;
          from = o;
        }
      }
    }
    if (best == null || from == null) return false;
    final fee = (best.value * (1.0 + rng.nextDouble() * 0.3) * 10).round() / 10;
    _moveAi(best, from, t, fee);
    return true;
  }

  /// يُستدعى مع نهاية الموسم: كلما تفوّقت على المنافسين زاد استثمار كبارهم، وقد يستحوذ مستثمر على نادٍ متوسط
  void rivalSeasonBoost() {
    final rivals = teams.where((t) => t != user).toList()..sort((a, b) => b.strength.compareTo(a.strength));
    if (rivals.length < 6) return;
    final top = rivals.take(3).toList();
    final avg = top.fold<double>(0, (a, t) => a + t.strength) / 3;
    final gap = user.strength - avg;
    if (gap > 2) {
      for (final t in top) {
        t.budget += (8 + gap * 3).clamp(8.0, 45.0).toDouble();
        _splurge(t);
        if (gap > 6) _splurge(t);
      }
      news.insert(0, '📰 كبار منافسيك يضخّون استثمارات ضخمة للحاق بك');
    }
    if (rng.nextDouble() < 0.5) {
      final mids = rivals.skip(4).take(max(1, rivals.length - 8)).toList();
      if (mids.isNotEmpty) {
        final t = mids[rng.nextInt(mids.length)];
        t.budget += 35 + rng.nextInt(40);
        _splurge(t);
        _splurge(t);
        news.insert(0, '🛢️ استحواذ استثماري جديد على ${t.name}: ميزانية ضخمة وصفقات كبرى في الطريق');
      }
    }
  }

  /// مدرب آلي أذكى: يضغط ويرفع الخط إن كان الأقوى، ويتراجع ويعتمد التمريرات المباشرة والمرتدات إن كان الأضعف
  void aiTacticsFor(Team t, Team o, bool home) {
    final d = t.strength - o.strength + (home ? 2 : -2);
    if (d >= 8) {
      t.mentality = d >= 12 ? 4 : 3;
      t.pressing = 2;
      t.defLine = 2;
      t.tempo = 1;
      t.passing = 1;
    } else if (d <= -8) {
      t.mentality = d <= -10 ? 0 : 1;
      t.pressing = 0;
      t.defLine = 0;
      t.tempo = 2;
      t.passing = 2;
      t.width = 1;
    } else {
      t.mentality = 2;
      t.pressing = 1 + (t.id % 2);
      t.defLine = 1;
      t.tempo = 1;
      t.passing = t.id % 3 == 0 ? 2 : 1;
    }
  }

  /// سعر عرض شراء واقعي: حول القيمة وتعدّله عوامل السوق (عقد قصير، عمر، موهبة شابة...)
  double _bidAmount(Player p, double lo, double hi) {
    final f = _priceFactor(p).clamp(0.8, 1.2).toDouble();
    return max(0.1, (p.value * (lo + rng.nextDouble() * (hi - lo)) * f * 10).round() / 10);
  }

  /// عروض ما قبل العقد: في النصف الثاني من الموسم تتفق أندية مع لاعبين يقترب عقدهم من النهاية
  void _preContractTick() {
    if (week < rounds.length * 0.5 || seasonOver || fired) return;
    for (final p in user.squad) {
      if (p.contract > 1 || p.preClub != null || p.onLoan || p.filler || p.overall < 64) continue;
      final chance = 0.05 * (p.morale < 55 ? 1.8 : 1.0) * (p.trait == 'طموح' ? 1.5 : 1.0);
      if (rng.nextDouble() > chance) continue;
      final pool = [
        ...teams.where((t) => t != user && p.overall >= t.strength - 6),
        ...worldBuyers(p, 0.1),
      ];
      if (pool.isEmpty) continue;
      final club = pool[rng.nextInt(pool.length)];
      p.preClub = club.name;
      p.morale = max(0, p.morale - 6);
      news.insert(0, '✍️ ${p.name} اتفق مبدئياً مع ${club.name} على الانضمام مجاناً في الصيف إن لم تجدد عقده');
      break;
    }
  }

  @visibleForTesting
  void preContractForTest() => _preContractTick();

  @visibleForTesting
  double bidForTest(Player p) => _bidAmount(p, 0.85, 1.3);
}
