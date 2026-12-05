import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:football_manager/data.dart';
import 'package:football_manager/game_state.dart';
import 'package:football_manager/models.dart';
import 'package:football_manager/sponsors.dart';

GameState _newGame(int seed, String country) {
  final r = Random(seed);
  final teams = [for (var i = 0; i < 20; i++) createTeam(r, i, 'نادي ${i + 1}', 3 + i % 4)];
  List<Team> pool(int base, String tag) => [for (var i = 0; i < 36; i++) createTeam(r, base + i, '$tag ${i + 1}', 3 + i % 5)];
  final py = Pyramid(world: pool(1000, 'أ'), worldEl: pool(1100, 'ب'), worldCo: pool(1200, 'ج'), userSlots: 4, userSlotsEl: 1, userSlotsCo: 1, country: 'إسبانيا', leagueId: 1);
  final g = GameState.fromData(teams, 0, 'الدوري التجريبي', pyramid: py);
  g.country = country;
  g.fans = 80;
  g.user.reputation = 5;
  g.user.budget = 500;
  // نعيد توليد العروض بدولة الدوري الجديدة: توقيع ثم إنهاء عقد
  final o = SponsorOffer(SponsorDeal('shirt', 'X', 0.1, 1), 0);
  g.sponsorOffers['shirt'] = [o];
  g.signSponsor(o);
  g.cancelSponsor(g.deals.first);
  return g;
}

double _avgWeekly(GameState g) {
  final all = [for (final l in g.sponsorOffers.values) ...l];
  return all.fold<double>(0, (a, o) => a + o.deal.weekly) / all.length;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('المنطقة التجارية: أوروبا الكبرى، الخليج، أفريقيا', () {
    expect(sponsorRegion('إنجلترا'), 'elite');
    expect(sponsorRegion('السعودية'), 'gulf');
    expect(sponsorRegion('مصر'), 'africa');
    expect(sponsorRegion('المغرب'), 'africa');
  });

  test('نادٍ أفريقي: علامات إقليمية فقط وعروض أقل بكثير من أوروبا', () {
    for (var s = 0; s < 6; s++) {
      final eg = _newGame(60 + s, 'مصر');
      final shirts = [for (final o in eg.sponsorOffers['shirt'] ?? const <SponsorOffer>[]) o.deal.brand];
      expect(shirts, isNotEmpty);
      for (final b in shirts) {
        expect(['Emirates', 'Qatar Airways', 'Etihad Airways', 'Samsung', 'Allianz'].contains(b), isFalse, reason: b);
      }
      final en = _newGame(60 + s, 'إنجلترا');
      expect(_avgWeekly(eg), lessThan(_avgWeekly(en) * 0.7));
    }
  });

  test('التفاوض: جولات محدودة وفرصة متناقصة', () {
    final g = _newGame(70, 'إنجلترا');
    final o = SponsorOffer(SponsorDeal('shirt', 'Test', 0.5, 2), 0, nego: 3);
    g.sponsorOffers['shirt'] = [o];
    expect(g.negotiateSponsor(o), contains('استنفدت'));
    final o2 = SponsorOffer(SponsorDeal('shirt', 'Test', 0.5, 2), 0);
    g.sponsorOffers['shirt'] = [o2];
    g.negotiateSponsor(o2);
    final l = g.sponsorOffers['shirt']!;
    if (l.isNotEmpty) {
      expect(l.first.nego, 1);
      expect(l.first.deal.weekly, closeTo(0.54, 0.001));
    }
  });

  test('نهاية الموسم: مكافأة الأداء وبند الهبوط والزيادة السنوية', () {
    final g = _newGame(71, 'إنجلترا');
    final d = SponsorDeal('shirt', 'Brand', 0.5, 3, target: 5, endBonus: 2.0, relCut: true, esc: 0.05);
    g.deals.add(d);
    final b0 = g.user.budget;
    g.sponsorSeasonEnd(3, g.div);
    expect(g.user.budget, closeTo(b0 + 2.0, 1e-9));
    expect(d.weekly, closeTo(0.525, 0.001));
    expect(d.years, 2);
    // هبوط: ينخفض الدخل 35% ولا مكافأة
    final d2 = SponsorDeal('kit', 'Kit', 1.0, 2, target: 5, endBonus: 2.0, relCut: true);
    g.deals.add(d2);
    final b1 = g.user.budget;
    g.div = g.div + 1;
    g.sponsorSeasonEnd(12, g.div - 1);
    expect(d2.weekly, closeTo(0.65, 0.001));
    expect(g.user.budget, closeTo(b1, 1e-9));
  });

  test('الحفظ والاستعادة يحفظ البنود', () {
    final d = SponsorDeal('shirt', 'B', 0.4, 3, target: 4, endBonus: 1.5, relCut: true, esc: 0.04);
    final b = SponsorDeal.fromJson(d.toJson());
    expect([b.target, b.endBonus, b.relCut, b.esc], [4, 1.5, true, 0.04]);
    final o = SponsorOffer(d, 1.0, nego: 2, ttl: 9, renewal: true);
    final bo = SponsorOffer.fromJson(o.toJson());
    expect([bo.nego, bo.ttl, bo.renewal], [2, 9, true]);
  });
}
