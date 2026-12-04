import 'dart:math';
import 'package:flutter/material.dart' hide Text;
import 'game_state.dart';
import 'i18n.dart';
import 'models.dart';
import 'rivalries.dart';
import 'widgets.dart';

/// سجل مباراة منتهية لفريق (من منظوره)
class ScoutResult {
  final String opp;
  final int gf, ga;
  final bool home;
  const ScoutResult(this.opp, this.gf, this.ga, this.home);
  String get r => gf > ga ? 'W' : (gf < ga ? 'L' : 'D');
}

/// تحليل ما قبل المباراة: بيانات دقيقة تُبنى من حالة الفريقين، وتزداد تفصيلاً ودقة بمستوى المحلل
class ScoutReport {
  final GameState gs;
  final Team opp;
  final Fixture fx;
  ScoutReport(this.gs, this.opp, this.fx);

  Team get me => gs.user;
  bool get homeGame => fx.home == me.id;

  /// مستوى المحلل 0..5: يحدد دقة الأرقام وما يُكشف من تفاصيل
  int get level => (gs.staff['analyst'] ?? 0).clamp(0, 5);

  static const ment = ['دفاعي', 'حذر', 'متوازن', 'هجومي', 'هجوم شامل'];
  static const lvl3 = ['منخفض', 'متوسط', 'عالٍ'];
  static const posNames = {Pos.gk: 'حراسة المرمى', Pos.def: 'الدفاع', Pos.mid: 'الوسط', Pos.att: 'الهجوم'};

  /// احتمالات (فوز، تعادل، خسارة) للمستخدم من نموذج بواسون على فارق القوة مع أفضلية الأرض
  static (double, double, double) outcomeProbs(double mine, double theirs, bool home) {
    final d = mine - theirs;
    final lm = (home ? 1.5 : 1.2) * exp(0.05 * d);
    final lo = (home ? 1.05 : 1.3) * exp(-0.05 * d);
    double pois(double l, int k) {
      var r = exp(-l);
      for (var i = 1; i <= k; i++) {
        r *= l / i;
      }
      return r;
    }

    var w = 0.0, dr = 0.0, l = 0.0;
    for (var i = 0; i <= 9; i++) {
      for (var j = 0; j <= 9; j++) {
        final p = pois(lm, i) * pois(lo, j);
        if (i > j) {
          w += p;
        } else if (i == j) {
          dr += p;
        } else {
          l += p;
        }
      }
    }
    final t = w + dr + l;
    return (w / t, dr / t, l / t);
  }

  /// نطاق بدل رقم دقيق عند ضعف المحلل (ضجيج ثابت لكل خصم وأسبوع حتى لا يتغير عند إعادة الفتح)
  String fuzz(double v, int salt) {
    if (level >= 4) return '${v.round()}';
    final unc = (4 - level).toDouble();
    final off = ((opp.id * 31 + gs.week * 17 + salt * 7) % 5) - 2;
    final c = v + off * unc * 0.4;
    return '${(c - unc).round()}–${(c + unc).round()}';
  }

  /// التشكيلة المتوقعة: أفضل المتاحين لكل مركز في تشكيلته المعلنة
  List<Player> predictedXI() {
    final used = <Player>{};
    final out = <Player>[];
    for (final pos in opp.slots) {
      final pool = opp.squad.where((p) => p.pos == pos && p.available && !used.contains(p)).toList()..sort((a, b) => b.effective.compareTo(a.effective));
      Player? pick = pool.isEmpty ? null : pool.first;
      if (pick == null) {
        final alt = opp.squad.where((p) => p.available && !used.contains(p) && (pos == Pos.gk ? p.pos == Pos.gk : p.pos != Pos.gk)).toList()..sort((a, b) => b.effective.compareTo(a.effective));
        pick = alt.isEmpty ? null : alt.first;
      }
      if (pick != null) {
        used.add(pick);
        out.add(pick);
      }
    }
    return out;
  }

  double avgRecent(Player p) => p.recent.isEmpty ? 0 : p.recent.reduce((a, b) => a + b) / p.recent.length;

  /// مباريات الدوري المنتهية للخصم بترتيبها
  List<ScoutResult> results() {
    final out = <ScoutResult>[];
    for (final r in gs.rounds) {
      for (final f in r) {
        if (!f.played || (f.home != opp.id && f.away != opp.id)) continue;
        final home = f.home == opp.id;
        final other = gs.team(home ? f.away : f.home).name;
        out.add(ScoutResult(other, home ? f.hg! : f.ag!, home ? f.ag! : f.hg!, home));
      }
    }
    return out;
  }

  double lineRating(Pos p, int k) {
    final xs = opp.squad.where((x) => x.pos == p && x.available).map((x) => x.overall).toList()..sort((a, b) => b.compareTo(a));
    if (xs.isEmpty) return 30;
    final n = min(k, xs.length);
    return xs.take(n).reduce((a, b) => a + b) / n;
  }

  String styleLabel() {
    final t = opp;
    if (t.pressing >= 2 && t.defLine >= 2) return 'ضغط عالٍ وخط مرتفع: يخنقون المنافس في نصف ملعبه';
    if (t.defLine <= 0 && t.mentality <= 1) return 'كتلة دفاعية منخفضة وهجمات مرتدة';
    if (t.passing >= 2) return 'لعب مباشر بكرات طويلة نحو المهاجمين';
    if (t.passing <= 0 && t.mentality >= 2) return 'استحواذ وبناء قصير من الخلف';
    if (t.width >= 2) return 'اعتماد على الأطراف والعرضيات';
    if (t.mentality >= 3) return 'نهج هجومي مفتوح يترك مساحات خلفه';
    return 'أسلوب متوازن بلا نقطة ضعف واضحة';
  }

  /// توصيات مرتبة بالأهمية (حتى 6)
  List<String> tips(List<Player> xi, List<ScoutResult> res) {
    final out = <(int, String)>[];
    void add(int pr, String s) => out.add((pr, s));
    final t = opp;
    if (t.defLine >= 2) add(8, 'يرفعون خط الدفاع: الكرات خلف المدافعين والسرعة سلاحك.');
    if (t.pressing >= 2) add(7, 'يضغطون عالياً: تمريرات قصيرة سريعة أو تجاوز الضغط بكرات طويلة.');
    if (t.mentality <= 1) add(6, 'يلعبون دفاعياً: اصبر ووسّع اللعب على الأطراف.');
    if (t.mentality >= 3) add(7, 'هجومهم مفتوح: الضربات المرتدة فرصتك.');
    if (t.width >= 2 && me.width <= 1) add(5, 'يلعبون عريضاً: ضيّق خطوطك أمام الأطراف.');
    final lines = {Pos.gk: lineRating(Pos.gk, 1), Pos.def: lineRating(Pos.def, 4), Pos.mid: lineRating(Pos.mid, 3), Pos.att: lineRating(Pos.att, 3)};
    final sorted = lines.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    if (sorted.first.key == Pos.def) add(8, 'دفاعهم هو الحلقة الأضعف: كثّف الهجوم.');
    if (sorted.first.key == Pos.gk) add(8, 'حارسهم أضعف من المعتاد: التسديد من بعيد مجدٍ.');
    if (sorted.first.key == Pos.mid) add(6, 'وسطهم هو الأضعف: اضغط عليهم لاستعادة الكرة مبكراً.');
    if (sorted.last.key == Pos.att) add(7, 'هجومهم هو سلاحهم: لا تترك المدافعين وحدهم.');
    if (level >= 2) {
      final tired = xi.where((p) => p.fitness < 70 || p.load > 55).length;
      if (tired >= 3) add(9, 'عدد من أساسييهم مرهقون: ارفع الإيقاع والضغط في الشوط الثاني.');
      final cold = xi.where((p) => p.recent.length >= 3 && avgRecent(p) < 6.2).length;
      if (cold >= 3) add(4, 'عدة لاعبين لديهم فورمة سيئة: فرصة لاستغلال ثقتهم المهزوزة.');
      final hot = xi.where((p) => p.recent.length >= 3 && avgRecent(p) >= 7.4).toList();
      if (hot.isNotEmpty) add(6, 'في الفورمة: ${hot.take(2).map((p) => p.name).join(' و')} — لا تمنحهما مساحة.');
    }
    if (level >= 3 && res.length >= 4) {
      final conceded = res.map((r) => r.ga).fold<int>(0, (a, b) => a + b) / res.length;
      final scored = res.map((r) => r.gf).fold<int>(0, (a, b) => a + b) / res.length;
      if (conceded >= 1.8) add(7, 'يتلقون أهدافاً كثيرة (${conceded.toStringAsFixed(1)} للمباراة): الهجوم المباشر مجدٍ.');
      if (scored < 0.9) add(5, 'هجومهم عقيم (${scored.toStringAsFixed(1)} هدف للمباراة): لا تخاطر بالتقدم الكامل.');
      final away = res.where((r) => !r.home).toList();
      if (!homeGame && away.length >= 3 && away.where((r) => r.r == 'L').length >= away.length * 0.6) {
        add(4, 'سجلهم خارج الأرض ضعيف.');
      }
    }
    final gap = opp.strength - me.strength;
    if (gap > 6) add(9, 'الفارق كبير لصالحهم: الدفاع المنظم والتحولات السريعة أفضل من المواجهة المفتوحة.');
    if (gap < -6) add(8, 'أنت الأقوى بوضوح: افرض الاستحواذ وكن صبوراً قبل الإحباط.');
    out.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final e in out.take(6)) e.$2];
  }
}

/// بطاقة التقرير على الصفحة الرئيسية
class ScoutCard extends StatelessWidget {
  final GameState gs;
  const ScoutCard({super.key, required this.gs});

  Widget _row(String k, String v, {Color? c}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Text(k, style: const TextStyle(color: kMuted, fontSize: 13)),
          const Spacer(),
          Flexible(child: Text(v, textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5, color: c))),
        ]),
      );

  Widget _title(String t) => Padding(padding: const EdgeInsets.fromLTRB(2, 14, 2, 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)));

  Widget _locked(int need) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text('🔒 يتطلب محللاً بمستوى $need أو أعلى لمزيد من التفاصيل', style: const TextStyle(color: kMuted, fontSize: 12)),
      );

  Color _col(double v) => v >= 75 ? const Color(0xFF1FA58A) : (v >= 62 ? const Color(0xFFF5A524) : const Color(0xFFE5533D));

  @override
  Widget build(BuildContext context) {
    final f = gs.userFixture;
    if (f == null || gs.fired || gs.seasonOver) return const SizedBox.shrink();
    Team opp;
    try {
      opp = gs.team(f.home == gs.user.id ? f.away : f.home);
    } catch (_) {
      return const SizedBox.shrink();
    }
    final rp = ScoutReport(gs, opp, f);
    final me = gs.user;
    final lv = rp.level;
    final diff = opp.strength - me.strength;
    final verdict = diff > 4 ? 'خصم أقوى منك' : diff < -4 ? 'أنت الأقوى على الورق' : 'مباراة متكافئة';
    final xi = rp.predictedXI();
    final res = rp.results();
    final table = gs.table;
    final oppPos = table.indexOf(opp) + 1;
    final derby = derbyOf(me.name, opp.name);
    final probs = ScoutReport.outcomeProbs(me.strength, opp.strength, rp.homeGame);
    final absent = opp.squad.where((p) => !p.available && !p.filler).toList()..sort((a, b) => b.overall.compareTo(a.overall));
    final tips = rp.tips(xi, res);
    final h2h = gs.h2h[opp.id] ?? const <String>[];

    final fm = gs.formOf(opp);
    final lastFive = res.length <= 5 ? res : res.sublist(res.length - 5);
    final homeRes = res.where((r) => r.home).toList(), awayRes = res.where((r) => !r.home).toList();
    String rec(List<ScoutResult> l) => l.isEmpty ? '—' : '${l.where((r) => r.r == 'W').length}-${l.where((r) => r.r == 'D').length}-${l.where((r) => r.r == 'L').length}';
    final gfAll = res.fold<int>(0, (a, r) => a + r.gf), gaAll = res.fold<int>(0, (a, r) => a + r.ga);
    final cs = res.where((r) => r.ga == 0).length, fts = res.where((r) => r.gf == 0).length;

    final threats = ([...opp.squad.where((p) => !p.filler)]..sort((a, b) => (b.goals * 2 + b.assists + b.overall * 0.05).compareTo(a.goals * 2 + a.assists + a.overall * 0.05))).take(3).toList();

    Widget line(Pos pos) {
      final names = [for (final p in xi.where((x) => x.pos == pos)) p];
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 74, child: Text(ScoutReport.posNames[pos]!, style: const TextStyle(color: kMuted, fontSize: 12.5))),
          Expanded(
            child: Wrap(spacing: 8, runSpacing: 2, children: [
              for (final p in names)
                Text(
                  '${p.name.split(' ').last}${lv >= 2 && p.recent.length >= 3 && rp.avgRecent(p) >= 7.4 ? ' 🔥' : ''}${lv >= 2 && (p.fitness < 70 || p.load > 55) ? ' 🔋' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                ),
            ]),
          ),
        ]),
      );
    }

    final lines = {Pos.gk: rp.lineRating(Pos.gk, 1), Pos.def: rp.lineRating(Pos.def, 4), Pos.mid: rp.lineRating(Pos.mid, 3), Pos.att: rp.lineRating(Pos.att, 3)};

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 18, 2, 8),
        child: Row(children: [
          const Text('تقرير الكشّاف', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          const Spacer(),
          Text('مستوى المحلل $lv/5', style: const TextStyle(color: kMuted, fontSize: 12)),
        ]),
      ),
      Panel(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('الخصم: ${opp.name} — $verdict', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          const SizedBox(height: 4),
          Text('${rp.homeGame ? 'على أرضك' : 'خارج أرضك'}${derby.$1 > 0 ? ' • ${derby.$2}' : ''}', style: const TextStyle(color: kMuted, fontSize: 12.5)),
          const SizedBox(height: 6),
          _row('القوة', '${rp.fuzz(opp.strength, 1)} مقابل ${me.strength.round()}'),
          _row('ترتيب الدوري', 'هم ${oppPos}º • أنت ${gs.position}º • نقاطهم ${opp.points}'),
          if (lv >= 1) ...[
            const SizedBox(height: 8),
            Row(children: [
              Expanded(flex: max(1, (probs.$1 * 100).round()), child: Container(height: 8, color: const Color(0xFF1FA58A))),
              Expanded(flex: max(1, (probs.$2 * 100).round()), child: Container(height: 8, color: kMuted)),
              Expanded(flex: max(1, (probs.$3 * 100).round()), child: Container(height: 8, color: const Color(0xFFE5533D))),
            ]),
            const SizedBox(height: 4),
            Row(children: [
              Text('فوز ${(probs.$1 * 100).round()}%', style: const TextStyle(fontSize: 12, color: Color(0xFF1FA58A), fontWeight: FontWeight.w800)),
              const Spacer(),
              Text('تعادل ${(probs.$2 * 100).round()}%', style: const TextStyle(fontSize: 12, color: kMuted, fontWeight: FontWeight.w800)),
              const Spacer(),
              Text('خسارة ${(probs.$3 * 100).round()}%', style: const TextStyle(fontSize: 12, color: Color(0xFFE5533D), fontWeight: FontWeight.w800)),
            ]),
            const Text('تقدير إحصائي من القوة وأفضلية الأرض، وليس نتيجة مضمونة', style: TextStyle(color: kMuted, fontSize: 11)),
          ] else
            _locked(1),
          _title('الأسلوب التكتيكي'),
          _row('التشكيلة', opp.formation.name),
          _row('العقلية', ScoutReport.ment[opp.mentality.clamp(0, 4)]),
          _row('الضغط', ScoutReport.lvl3[opp.pressing.clamp(0, 2)]),
          _row('الخط الدفاعي', ScoutReport.lvl3[opp.defLine.clamp(0, 2)]),
          if (lv >= 3) ...[
            _row('الإيقاع', ScoutReport.lvl3[opp.tempo.clamp(0, 2)]),
            _row('العرض', const ['ضيق', 'متوازن', 'عريض'][opp.width.clamp(0, 2)]),
            _row('التمرير', const ['قصير', 'مختلط', 'مباشر'][opp.passing.clamp(0, 2)]),
          ] else
            _locked(3),
          const SizedBox(height: 4),
          Text(rp.styleLabel(), style: const TextStyle(fontSize: 13, height: 1.4)),
          _title('التشكيلة المتوقعة'),
          for (final p in const [Pos.att, Pos.mid, Pos.def, Pos.gk]) line(p),
          if (lv < 2) _locked(2) else const Text('🔥 فورمة عالية  •  🔋 مرهق', style: TextStyle(color: kMuted, fontSize: 11.5)),
          if (absent.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('الغائبون: ${absent.take(5).map((p) => '${p.name.split(' ').last} (${p.injuredWeeks > 0 ? 'إصابة ${p.injuredWeeks} أسابيع' : 'إيقاف'})').join('، ')}', style: const TextStyle(fontSize: 13, color: Color(0xFFE5533D))),
          ],
          _title('أخطر لاعبيهم'),
          for (final p in threats)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(children: [
                Text('${p.name} (${p.overall})', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                const Spacer(),
                Text('${p.goals} هدف • ${p.assists} تمريرة${lv >= 2 && p.recent.isNotEmpty ? ' • تقييم ${rp.avgRecent(p).toStringAsFixed(1)}' : ''}', style: const TextStyle(color: kMuted, fontSize: 12)),
              ]),
            ),
          _title('نقاط القوة والضعف'),
          for (final e in lines.entries)
            _row(ScoutReport.posNames[e.key]!, rp.fuzz(e.value, 10 + e.key.index), c: _col(e.value)),
          if (lv >= 2) ...[
            _row('لياقة الأساسيين', '${(xi.isEmpty ? 0 : xi.fold<double>(0, (a, p) => a + p.fitness) / xi.length).round()}%'),
            _row('معنويات الفريق', '${(xi.isEmpty ? 0 : xi.fold<double>(0, (a, p) => a + p.morale) / xi.length).round()}%'),
          ],
          _title('السجل والاتجاه'),
          _row('آخر 5 مباريات', fm.isEmpty ? '—' : fm.reversed.map((r) => r == 'W' ? '✅' : r == 'L' ? '❌' : '➖').join(' ')),
          if (lastFive.isNotEmpty) ...[
            for (final r in lastFive.reversed) _row('${r.home ? 'أرضهم' : 'خارج'} ضد ${r.opp}', '${r.gf}-${r.ga}', c: r.r == 'W' ? const Color(0xFF1FA58A) : (r.r == 'L' ? const Color(0xFFE5533D) : null)),
          ],
          if (res.isNotEmpty) ...[
            _row('على أرضهم (ف-ت-خ)', rec(homeRes)),
            _row('خارج أرضهم (ف-ت-خ)', rec(awayRes)),
            _row('معدل التسجيل / التلقي', '${(gfAll / res.length).toStringAsFixed(1)} / ${(gaAll / res.length).toStringAsFixed(1)}'),
            _row('شباك نظيفة / مباريات بلا تسجيل', '$cs / $fts'),
          ],
          if (h2h.isNotEmpty) _row('مواجهاتك السابقة', h2h.reversed.take(5).map((r) => r == 'W' ? '✅' : r == 'L' ? '❌' : '➖').join(' ')),
          if (tips.isNotEmpty) ...[
            const Divider(height: 22),
            const Text('توصيات تكتيكية', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5)),
            const SizedBox(height: 4),
            for (final t in tips) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('• '), Expanded(child: Text(t, style: const TextStyle(fontSize: 13, height: 1.4)))])),
          ],
        ]),
      ),
    ]);
  }
}
