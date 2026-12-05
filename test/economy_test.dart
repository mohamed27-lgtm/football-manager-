import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:football_manager/data.dart';
import 'package:football_manager/economy_tier.dart';
import 'package:football_manager/game_state.dart';
import 'package:football_manager/models.dart';

GameState _newGame(int seed) {
  final r = Random(seed);
  final teams = [for (var i = 0; i < 20; i++) createTeam(r, i, 'نادي ${i + 1}', 3 + i % 4)];
  List<Team> pool(int base, String tag) => [for (var i = 0; i < 36; i++) createTeam(r, base + i, '$tag ${i + 1}', 3 + i % 5)];
  final py = Pyramid(world: pool(1000, 'أ'), worldEl: pool(1100, 'ب'), worldCo: pool(1200, 'ج'), userSlots: 4, userSlotsEl: 1, userSlotsCo: 1, country: 'إسبانيا', leagueId: 1);
  return GameState.fromData(teams, 0, 'الدوري التجريبي', pyramid: py);
}

Player _real(String? c) {
  final p = makePlayer(Random(1), Pos.mid, 72, 25, name: 'لاعب');
  p
    ..mv0 = 10.0
    ..ov0 = p.overall
    ..age0 = 25
    ..ctry = c
    ..ctry0 = c;
  return p;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('المستوى الاقتصادي: أفريقيا أفقر من أوروبا والمجهول محايد', () {
    expect(leagueEcon('إنجلترا'), 1.0);
    expect(leagueEcon('مصر'), lessThan(0.2));
    expect(leagueEcon('المغرب'), lessThan(leagueEcon('إنجلترا') / 5));
    expect(leagueEcon(''), 1.0);
    expect(leagueEcon(null), 1.0);
    expect(econValueShift('إنجلترا', 'مصر'), greaterThan(1.5));
    expect(econValueShift('مصر', 'إنجلترا'), lessThan(0.7));
    expect(econValueShift('مصر', 'مصر'), closeTo(1, 1e-9));
  });

  test('الراتب والقيمة يتبعان دوري اللاعب', () {
    final eg = _real('مصر'), en = _real('إنجلترا'), none = _real(null);
    expect(eg.baseWage, lessThan(en.baseWage / 3));
    expect(none.baseWage, closeTo(en.baseWage, 0.0011));
    expect(eg.baseWage, greaterThanOrEqualTo(0.002));
    // انتقال لاعب مصري إلى إنجلترا يرفع قيمته وراتبه الأساسي
    final before = eg.value;
    final wBefore = eg.baseWage;
    eg.ctry = 'إنجلترا';
    expect(eg.liveValue, greaterThan(before));
    expect(eg.baseWage, greaterThan(wBefore * 3));
    expect(eg.baseWageIn('مصر'), lessThan(eg.baseWageIn('إنجلترا')));
  });

  test('الحفظ والاستعادة تحفظ دولة اللاعب', () {
    final p = _real('المغرب')..ctry = 'إسبانيا';
    final b = Player.fromJson(p.toJson());
    expect(b.ctry, 'إسبانيا');
    expect(b.ctry0, 'المغرب');
  });

  test('أسعار التذاكر والرغبة تتبع غنى الدوري', () {
    final g = _newGame(31);
    final rich = g.refPrice(0);
    g.country = 'مصر';
    expect(g.refPrice(0), lessThan(rich));
    final star = _real('إنجلترا')
      ..potential = 90;
    final fromLow = _real('مصر');
    final a = g.interestLevel(star).$1;
    final b = g.interestLevel(fromLow).$1;
    expect(a, greaterThanOrEqualTo(b), reason: 'level 3 = not interested');
    expect(g.interestLevel(star).$2, contains('يرى دوريك أقل مستوى من دوريه الحالي'));
    expect(g.interestLevel(fromLow).$2, isNot(contains('يرى دوريك أقل مستوى من دوريه الحالي')));
  });
}
