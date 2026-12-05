part of 'game_state.dart';

/// واقعية الصفقات: لاعبون غير معروضين للبيع، غضب الأندية، رغبة اللاعب بالانضمام، وتقدير المدير الرياضي
extension TransferRealism on GameState {
  int get _absWeek => season * 100 + week;

  /// أساسي لا غنى عنه: من أفضل لاعبَين في ناديه ولم يُعرض للبيع (لا يبيعه إلا بمبلغ استثنائي)
  bool notForSale(Player p) {
    if (p.free || p.listed || p.club == null) return false;
    final owner = _ownerOf(p);
    if (owner == null) return false;
    final top = ([...owner.squad]..sort((a, b) => b.overall.compareTo(a.overall))).take(2).toList();
    return top.any((x) => x.id == p.id) && p.contract >= 2;
  }

  /// سبب منع التفاوض الآن (قفل بعد انسحاب سابق أو غضب النادي)، أو null
  String? negoBlock(Player p) {
    final a = clubAngerMap[p.club ?? ''];
    if (a != null && a > _absWeek) return '${p.club} غاضب من عرضك السابق ولن يتفاوض معك قبل ${a - _absWeek} أسابيع';
    final l = negoLockMap[p.id];
    if (l != null && l > _absWeek) return 'انسحبت المفاوضات على ${p.name} قبل قليل — لا عودة قبل ${l - _absWeek} أسابيع';
    return null;
  }

  /// رغبة اللاعب بالانضمام: (المستوى 0 متحمس، 1 مهتم، 2 متردد، 3 غير مهتم) + الأسباب
  (int, List<String>) interestLevel(Player p) {
    final why = <String>[];
    var score = 0.0; // أعلى = أكثر رغبة
    final a = user.strength + user.reputation * 2 + (position <= 4 ? 2 : 0) + (p.age >= 30 ? 4 : 0) + (p.free ? 3 : 0);
    final gap = p.overall - a;
    score -= gap * 0.6;
    if (gap > 6) why.add('يرى ناديك أقل من مستواه');
    if (position <= 4) {
      score += 1.5;
      why.add('ناديك في المقدمة');
    }
    final mates = user.squad.where((x) => x.pos == p.pos && !x.filler).toList()..sort((x, y) => y.overall.compareTo(x.overall));
    final starters = p.pos == Pos.gk ? 1 : (p.pos == Pos.att ? 3 : 4);
    final bar = mates.length >= starters ? mates[starters - 1].overall : 0;
    if (p.overall >= bar + 2) {
      score += 2;
      why.add('سيكون أساسياً');
    } else if (p.overall < bar - 3) {
      score -= 3;
      why.add('سيجلس على الدكة');
    }
    if (p.trait == 'طموح' && user.reputation < 3 && p.overall >= 70) {
      score -= 4;
      why.add('طموح ولا يرى مشروعاً كبيراً');
    }
    if (p.age >= 30) score += 1;
    if (p.free) score += 1.5;
    // مستوى الدوري: النجم القادم من دوري أغنى لا يحب الهبوط، ومن دوري أفقر يحلم بالصعود
    if (p.ctry != null && country.isNotEmpty) {
      final r = leagueEcon(p.ctry) / leagueEcon(country);
      if (r > 2.5) {
        score -= 3;
        why.add('يرى دوريك أقل مستوى من دوريه الحالي');
      } else if (r > 1.6) {
        score -= 1.5;
        why.add('يرى دوريك أقل مستوى من دوريه الحالي');
      } else if (r < 0.5) {
        score += 2;
        why.add('ينتقل إلى دوري أقوى: حافز كبير');
      }
    }
    final lvl = score >= 1.5 ? 0 : (score >= -1.5 ? 1 : (score >= -5 ? 2 : 3));
    return (lvl, why);
  }

  static const interestNames = ['متحمس للانضمام', 'مهتم بالانضمام', 'متردد ويطلب راتباً أعلى', 'غير مهتم وقد يرفض'];

  /// تقدير المدير الرياضي لردة فعل النادي البائع (يتطلب مديراً رياضياً): 0 لا تقدير، 1 يقبل غالباً، 2 سيفاوض، 3 قد يغضب
  /// الضجيج ثابت لكل لاعب وينقص مع ارتفاع مستوى المدير
  int sellerHint(Player p, double offer) {
    final d = staff['director'] ?? 0;
    if (d <= 0) return 0;
    final ask = buyPrice(p);
    final noise = (((p.id * 37 + 11) % 100) / 100 - 0.5) * 0.14 / d; // ±7% عند المستوى 1
    final r = offer / ask + noise;
    if (r >= 0.96) return 1;
    if (r >= 0.74) return 2;
    return 3;
  }
}
