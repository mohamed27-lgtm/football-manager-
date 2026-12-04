import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:football_manager/data.dart';
import 'package:football_manager/game_state.dart';
import 'package:football_manager/models.dart';
import 'package:football_manager/scout_report.dart';

List<Team> _pool(Random r, int base, int n, String tag) => [for (var i = 0; i < n; i++) createTeam(r, base + i, '$tag ${i + 1}', 3 + i % 5)];

GameState _newGame(int seed) {
  final r = Random(seed);
  final teams = [for (var i = 0; i < 20; i++) createTeam(r, i, 'نادي ${i + 1}', 3 + i % 4)];
  final py = Pyramid(
    world: _pool(r, 1000, 36, 'أوروبي'),
    worldEl: _pool(r, 1100, 36, 'يوروبا'),
    worldCo: _pool(r, 1200, 36, 'مؤتمر'),
    userSlots: 4,
    userSlotsEl: 1,
    userSlotsCo: 1,
    country: 'إسبانيا',
    leagueId: 1,
  );
  return GameState.fromData(teams, 0, 'الدوري التجريبي', pyramid: py);
}

Player? _target(GameState gs) {
  for (final t in gs.teams) {
    if (t == gs.user) continue;
    for (final p in t.squad) {
      if (!p.filler && !p.free && p.club != null) return p;
    }
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('عرض مهين (<72%) يُرفض ويقفل التفاوض ويُغضب النادي', () {
    final gs = _newGame(5);
    final p = _target(gs)!;
    final ask = gs.buyPrice(p);
    final r = gs.evaluateOffer(p, ask * 0.6, 1);
    expect(r.status, 'reject');
    expect(gs.negoBlock(p), isNotNull);
    gs.endNegotiation(p);
  });

  test('عرض 74% من السعر لا يُقبل أبداً في الجولة الأولى', () {
    for (var s = 0; s < 25; s++) {
      final gs = _newGame(100 + s);
      final p = _target(gs)!;
      final r = gs.evaluateOffer(p, gs.buyPrice(p) * 0.74, 1);
      expect(r.status == 'accept', isFalse, reason: 'seed $s');
    }
  });

  test('دفع السعر المطلوب كاملاً يُقبل', () {
    final gs = _newGame(8);
    final p = _target(gs)!;
    expect(gs.evaluateOffer(p, gs.buyPrice(p), 1).status, 'accept');
  });

  test('رغبة اللاعب ضمن النطاق وتقدير المدير يتطلب مديراً', () {
    final gs = _newGame(9);
    final p = _target(gs)!;
    final i = gs.interestLevel(p);
    expect(i.$1, inInclusiveRange(0, 3));
    gs.staff['director'] = 0;
    expect(gs.sellerHint(p, gs.buyPrice(p)), 0);
    gs.staff['director'] = 3;
    expect(gs.sellerHint(p, gs.buyPrice(p) * 1.0), 1);
    expect(gs.sellerHint(p, gs.buyPrice(p) * 0.5), 3);
  });

  test('احتمالات التقرير تجمع 100% وتزيد مع القوة والأرض', () {
    final a = ScoutReport.outcomeProbs(70, 70, true);
    expect(a.$1 + a.$2 + a.$3, closeTo(1, 1e-9));
    final b = ScoutReport.outcomeProbs(70, 70, false);
    expect(a.$1, greaterThan(b.$1));
    final c = ScoutReport.outcomeProbs(80, 70, true);
    expect(c.$1, greaterThan(a.$1));
  });

  test('تقرير الخصم: تشكيلة متوقعة وتوصيات وسجل لا ينهار', () {
    final gs = _newGame(12);
    final f = gs.userFixture!;
    final opp = gs.team(f.home == gs.user.id ? f.away : f.home);
    final rp = ScoutReport(gs, opp, f);
    final xi = rp.predictedXI();
    expect(xi.length, inInclusiveRange(9, 11));
    expect(xi.toSet().length, xi.length);
    expect(rp.tips(xi, rp.results()).length, lessThanOrEqualTo(6));
    for (var l = 0; l <= 5; l++) {
      gs.staff['analyst'] = l;
      expect(ScoutReport(gs, opp, f).fuzz(70, 1), isNotEmpty);
    }
  });

  test('راتب يفوق كبار المتقاضين بـ40% يثير غيرة غرفة الملابس', () {
    var seen = false;
    for (var s = 0; s < 40 && !seen; s++) {
      final gs = _newGame(300 + s);
      final p = _target(gs)!;
      gs.user.budget = 9999;
      final top = gs.user.squad.map((x) => x.wage).reduce((a, b) => a > b ? a : b);
      final before = gs.user.squad.fold<double>(0, (a, x) => a + x.morale);
      final err = gs.completeSigning(p, 1.0, wage: top * 2, years: 3);
      if (err != null) continue;
      seen = true;
      final after = gs.user.squad.where((x) => x.id != p.id).fold<double>(0, (a, x) => a + x.morale);
      expect(after, lessThan(before));
    }
    expect(seen, isTrue);
  });

  test('آخر سنة بالعقد ترفع طلب التجديد وكل نجم موقَّع يحمل بند فسخ', () {
    final gs = _newGame(14);
    final p = gs.user.squad.firstWhere((x) => !x.filler);
    p.contract = 3;
    final a = gs.renewDemand(p);
    p.contract = 1;
    expect(gs.renewDemand(p), greaterThan(a));
    expect(gs.clauseFor(p), greaterThan(p.value * 2));
    var ok = false;
    for (var s = 0; s < 40 && !ok; s++) {
      final g = _newGame(500 + s);
      Player? star;
      for (final tm in g.teams) {
        if (tm == g.user) continue;
        for (final x in tm.squad) {
          if (!x.filler && x.overall >= 72) star = x;
        }
      }
      if (star == null) continue;
      g.user.budget = 9999;
      if (g.completeSigning(star, 1.0, wage: 0.1, years: 3) == null) {
        expect(star.clause, isNotNull);
        ok = true;
      }
    }
    expect(ok, isTrue);
  });

  test('الصفقة الكبيرة بالدفعات: 40% فوراً والباقي على 4 أسابيع، وعمولة النجم أعلى', () {
    var ok = false;
    for (var s = 0; s < 40 && !ok; s++) {
      final g = _newGame(700 + s);
      final p = _target(g)!;
      g.user.budget = 20;
      if (!g.installmentDeal(12)) continue;
      expect(g.agentRate(p), inInclusiveRange(0.04, 0.09));
      final before = g.user.budget;
      if (g.completeSigning(p, 12, wage: 0.1, years: 3) != null) continue;
      ok = true;
      expect(g.instalments.length, 1);
      expect(before - g.user.budget, lessThan(12));
      expect(g.instalments.first['w'], 4);
    }
    expect(ok, isTrue);
  });

  test('مكافأة الأهداف تعوّض الراتب، وعمولة الوكيل تغيّر الكلفة والطلب', () {
    final g = _newGame(21);
    Player? fw;
    for (final tm in g.teams) {
      for (final x in tm.squad) {
        if (tm != g.user && !x.filler && x.pos == Pos.att) fw = x;
      }
    }
    final p = fw!;
    expect(g.goalBonusWeekly(p, 0.5), greaterThan(g.goalBonusWeekly(p, 0.1)));
    expect(g.agentFeeFor(p, 10, mode: 0), lessThan(g.agentFeeFor(p, 10)));
    expect(g.agentFeeFor(p, 10, mode: 2), greaterThan(g.agentFeeFor(p, 10)));
    final w = g.signDemand(p) * 0.9;
    final plain = g.playerSignOffer(p, w, 3, 1);
    final withBonus = g.playerSignOffer(p, w, 3, 1, goalBonus: 0.5);
    expect(plain.status == 'accept', isFalse);
    expect(withBonus.status == 'accept', isTrue);
  });

  test('هدافو الدوريات العالمية يُحفظون ويُستعادون مع الدوري', () {
    final l = WorldLeague(1, 'دوري', 'إسبانيا', 1, ['أ', 'ب'], [70, 60]);
    l.sc['س|أ'] = ['س', 'أ', 5, 2];
    final back = WorldLeague.fromJson(l.toJson());
    expect(back.sc['س|أ'], ['س', 'أ', 5, 2]);
  });

  test('جدول الدوري متوازن: نصف المباريات على الأرض ولا أكثر من 3 متتالية', () {
    for (var s = 0; s < 15; s++) {
      final g = _newGame(900 + s);
      for (final tm in g.teams) {
        var home = 0, away = 0, run = 0, mx = 0;
        bool? last;
        final opps = <int>{};
        for (final r in g.rounds) {
          final f = r.firstWhere((x) => x.home == tm.id || x.away == tm.id);
          final h = f.home == tm.id;
          h ? home++ : away++;
          run = last == h ? run + 1 : 1;
          last = h;
          if (run > mx) mx = run;
          opps.add(h ? f.away : f.home);
        }
        expect(home, away, reason: 'seed $s ${tm.name}');
        expect(mx, lessThanOrEqualTo(3), reason: 'seed $s ${tm.name}');
        expect(opps.length, g.teams.length - 1);
      }
    }
  });
}
