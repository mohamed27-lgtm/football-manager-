import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:football_manager/data.dart';
import 'package:football_manager/game_state.dart';
import 'package:football_manager/models.dart';
import 'package:football_manager/tactical_fit.dart';

GameState _newGame(int seed) {
  final r = Random(seed);
  final teams = [for (var i = 0; i < 20; i++) createTeam(r, i, 'نادي ${i + 1}', 3 + i % 4)];
  List<Team> pool(int base, String tag) => [for (var i = 0; i < 36; i++) createTeam(r, base + i, '$tag ${i + 1}', 3 + i % 5)];
  final py = Pyramid(world: pool(1000, 'أ'), worldEl: pool(1100, 'ب'), worldCo: pool(1200, 'ج'), userSlots: 4, userSlotsEl: 1, userSlotsCo: 1, country: 'إسبانيا', leagueId: 1);
  return GameState.fromData(teams, 0, 'الدوري التجريبي', pyramid: py);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('ملاءمة التكتيك: خمسة بنود بين 0 و100 ومعامل ضمن الحدود', () {
    final g = _newGame(3);
    final xi = g.user.lineup;
    final items = TacticFit.analyze(g.user, xi);
    expect(items.length, 5);
    for (final i in items) {
      expect(i.score, inInclusiveRange(0, 100));
    }
    expect(TacticFit.factor(g.user, xi), inInclusiveRange(0.975, 1.02));
  });

  test('لاعبون مرهقون مع ضغط عالٍ وإيقاع سريع = ملاءمة منخفضة ومعامل أقل', () {
    final g = _newGame(4);
    final t = g.user;
    t.pressing = 2;
    t.tempo = 2;
    for (final p in t.lineup) {
      p.fitness = 100;
      p.load = 0;
    }
    final fresh = TacticFit.overall(TacticFit.analyze(t, t.lineup));
    final f1 = TacticFit.factor(t, t.lineup);
    for (final p in t.lineup) {
      p.fitness = 45;
      p.load = 70;
    }
    final tired = TacticFit.analyze(t, t.lineup);
    expect(tired.firstWhere((e) => e.key == 'press').score, lessThan(55));
    expect(TacticFit.overall(tired), lessThan(fresh));
    expect(TacticFit.factor(t, t.lineup), lessThan(f1));
  });

  test('الرادار سبعة محاور والاقتراح المضاد يتبع أسلوب الخصم', () {
    final g = _newGame(5);
    final xi = g.user.lineup;
    final rd = TacticFit.radar(g.user, xi);
    expect(rd.length, 7);
    for (final a in rd) {
      expect(a.$2, inInclusiveRange(0, 100));
    }
    final opp = g.teams.firstWhere((x) => x != g.user);
    opp.defLine = 2;
    var plan = CounterPlan.vs(g.user, opp, xi);
    expect(plan.set['passing'], 2);
    opp.defLine = 1;
    opp.mentality = 1;
    plan = CounterPlan.vs(g.user, opp, xi);
    expect(plan.set['width'], 2);
    expect(plan.reasons, isNotEmpty);
  });
}
