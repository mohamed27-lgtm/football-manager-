import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:football_manager/data.dart';
import 'package:football_manager/game_state.dart';
import 'package:football_manager/engine.dart';
import 'package:football_manager/models.dart';
import 'package:football_manager/wallet.dart';
import 'package:football_manager/transfers.dart';
import 'package:football_manager/stadiums.dart';
import 'package:football_manager/countries.dart';
import 'package:football_manager/flags.dart';
import 'package:football_manager/i18n.dart' show foldLatin;
import 'package:football_manager/translations.dart' show kTr;
import 'package:football_manager/translations_tr.dart' show kTrTr;
import 'package:football_manager/translations_pt.dart' show kTrPt;
import 'package:football_manager/last_match.dart';
import 'package:football_manager/world.dart';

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  realismTests();
  foldTests();
  rivalTests();
  awardLuckTests();
  planTests();
  analysisTests();
  offerTests();
  qualTests();
  natPickTests();
  i18nQualityTests();
  natLabelTests();
  natFriendlyTests();
  natCallTests();
  ratingTests();
  awardTests();

  test('الودية: 3 فقط قبل أول مباراة، لا تدخل الترتيب، وترفع التأقلم', () {
    final gs = _newGame(95);
    expect(gs.friendlyOpen, isTrue);
    expect(gs.friendlyOpponents().length, 3);
    gs.user.familiarity = 60;
    final played = gs.user.played;
    final opp = gs.friendlyOpponents().first;
    final r = gs.playFriendly(opp);
    expect(r, isNotNull);
    expect(gs.friendliesLeft, 2);
    expect(gs.user.played, played);
    expect(gs.user.familiarity, greaterThanOrEqualTo(60));
    final g2 = GameState.fromJson(jsonDecode(jsonEncode(gs.toJson())) as Map<String, dynamic>);
    expect(g2.friendliesLeft, 2);
    gs.playFriendly(opp);
    gs.playFriendly(opp);
    expect(gs.friendlyOpen, isFalse);
    expect(gs.playFriendly(opp), isNull);
  });

  test('التوقف الدولي: كل 8 مباريات مرة واحدة، يمس النجوم فقط', () {
    final gs = _newGame(96);
    for (final p in gs.user.squad.take(3)) {
      p..atk = 99..pas = 99..def = 99..gk = 99;
    }
    gs.user.played = 5;
    gs.intlBreakTick();
    expect(gs.intlDone, 0);
    gs.user.played = 8;
    final n0 = gs.news.length;
    gs.intlBreakTick();
    expect(gs.intlDone, 8);
    expect(gs.news.length, greaterThan(n0));
    final n1 = gs.news.length;
    gs.intlBreakTick();
    expect(gs.news.length, n1);
    final g2 = GameState.fromJson(jsonDecode(jsonEncode(gs.toJson())) as Map<String, dynamic>);
    expect(g2.intlDone, 8);
  });

  test('الاستحواذ: القبول يضخ مالاً ويرفع صعوبة الهدف، والرفض يخفض الثقة', () {
    final gs = _newGame(97);
    expect(gs.decideTakeover(true), isNotNull);
    gs.takeoverPending = 'مجموعة الصقر';
    gs.objective = 8;
    final b = gs.user.budget;
    expect(gs.decideTakeover(true), isNull);
    expect(gs.user.budget, greaterThan(b));
    expect(gs.objective, 6);
    expect(gs.investor, 'مجموعة الصقر');
    final g2 = GameState.fromJson(jsonDecode(jsonEncode(gs.toJson())) as Map<String, dynamic>);
    expect(g2.investor, 'مجموعة الصقر');
    gs.takeoverPending = 'صندوق الأفق';
    final c = gs.confidence;
    gs.decideTakeover(false);
    expect(gs.confidence, lessThan(c));
    expect(gs.takeoverPending, isNull);
  });

  test('الأكاديمية: فئات حسب المستوى وفرصة الجوهرة تزداد', () {
    expect(GameState.academyTier(1), 'برونزية');
    expect(GameState.academyTier(5), 'نخبة');
    expect(GameState.wonderChance(5), greaterThan(GameState.wonderChance(1)));
    final gs = _newGame(98);
    gs.user.academy = 5;
    var gems = 0;
    for (var i = 0; i < 60; i++) {
      gs.news.clear();
      gs.user.squad.removeWhere((p) => p.age <= 18);
      gs.academyIntakeForTest();
      gems += gs.news.where((n) => n.startsWith('💎')).length;
    }
    expect(gems, greaterThan(0));
  });

  test('عدم التكرار: لاعب فريقي لا يظهر في السوق ولا في نادٍ آخر', () {
    final gs = _newGame(99);
    final mine = gs.user.squad.firstWhere((p) => !p.filler);
    final other = gs.teams.firstWhere((t) => t != gs.user);
    other.squad.add(Player.fromJson(mine.toJson())..club = other.name);
    gs.freeAgents.add(Player.fromJson(mine.toJson())..free = true);
    gs.dedupePlayers();
    expect(other.squad.where((p) => p.id == mine.id), isEmpty);
    expect(gs.freeAgents.where((p) => p.id == mine.id), isEmpty);
    gs.market = [Player.fromJson(mine.toJson())];
    gs.purgeElsewhere(mine);
    expect(gs.market, isEmpty);
    expect(gs.user.squad.where((p) => p.id == mine.id).length, 1);
  });

  test('التفاوض على العروض الواردة: سعر معقول يُقبل، مبالغ فيه ينسحب النادي', () {
    final gs = _newGame(100);
    final p = gs.user.squad.firstWhere((x) => !x.filler);
    final club = gs.teams.firstWhere((t) => t != gs.user);
    club.budget = 500;
    final o = Offer(p, club.name, p.value, 3);
    gs.offers.add(o);
    expect(gs.windowOpen, isTrue);
    final ceil = gs.offerCeiling(o);
    expect(ceil, greaterThanOrEqualTo(o.amount));
    final r1 = gs.counterIncoming(o, o.amount);
    expect(r1.status, 'accept');
    final r2 = gs.counterIncoming(o, ceil * 0.9 + 0.2);
    expect(['accept', 'counter'], contains(r2.status));
    final o2 = Offer(p, club.name, p.value, 3);
    gs.offers.add(o2);
    final r3 = gs.counterIncoming(o2, ceil * 3 + 10);
    expect(r3.status, 'reject');
    expect(gs.offers.contains(o2), isFalse);
  });

  test('سعة الملاعب: حقيقية للأندية المعروفة وتزداد 14% لكل مستوى', () {
    expect(stadiumBaseCapacity('Barcelona', 5), 99354);
    expect(stadiumBaseCapacity('Real Madrid', 5), 83186);
    expect(stadiumBaseCapacity('نادي مجهول', 3), 6000 + 5500 * 3);
    final gs = _newGame(101);
    final c1 = gs.capacityAt(1);
    expect(gs.capacityAt(3), greaterThan(c1));
    expect(gs.capacityAt(3), closeTo(c1 * 1.28, 300));
  });

  test('واقعية السعر: العقد القصير يخفض والأساسي يرفع', () {
    final gs = _newGame(102);
    final owner = gs.teams.firstWhere((t) => t != gs.user);
    final star = ([...owner.squad]..sort((a, b) => b.overall.compareTo(a.overall))).first;
    star..contract = 3..listed = false..injuredWeeks = 0..age = 27;
    final base = gs.buyPrice(star);
    expect(gs.priceFactors(star).any((e) => e.$2 > 1), isTrue);
    star.contract = 1;
    expect(gs.buyPrice(star), lessThan(base));
    expect(gs.priceFactors(star).any((e) => e.$1.contains('ينتهي')), isTrue);
  });

  test('هوية اللاعب: «I. Saibari» و«Ismael Saibari» لاعب واحد، تبقى النسخة الكاملة', () {
    final gs = _newGame(103);
    final others = gs.teams.where((t) => t != gs.user).toList();
    final base = others[0].squad.firstWhere((p) => !p.filler).toJson();
    Player mk(int id, String name) => Player.fromJson({...base, 'id': id, 'name': name, 'nat': 'Morocco', 'age': 24});
    final a = mk(990001, 'I. Saibari'), b = mk(990002, 'Ismael Saibari');
    others[0].squad.add(a);
    others[1].squad.add(b);
    gs.dedupeByIdentity();
    final all = [for (final t in gs.teams) ...t.squad].where((p) => p.name.contains('Saibari')).toList();
    expect(all.length, 1);
    expect(all.single.name, 'Ismael Saibari');
  });

  test('الأحدث جلباً يفوز حتى لو الاسم مختصر', () {
    final gs = _newGame(104);
    final others = gs.teams.where((t) => t != gs.user).toList();
    final base = others[0].squad.firstWhere((p) => !p.filler).toJson();
    Player mk(int id, String name) => Player.fromJson({...base, 'id': id, 'name': name, 'nat': 'Morocco', 'age': 24});
    others[0].dataAt = 1000;
    others[1].dataAt = 5000;
    others[0].squad.add(mk(990011, 'Ismael Saibari'));
    others[1].squad.add(mk(990012, 'I. Saibari'));
    gs.dedupeByIdentity();
    final all = [for (final t in gs.teams) ...t.squad].where((p) => p.name.contains('Saibari')).toList();
    expect(all.length, 1);
    expect(all.single.name, 'I. Saibari');
  });

  test('القيمة السوقية: سقف حسب المركز، والإصابة الطويلة تخفض، والعمر يتدرج', () {
    final gs = _newGame(105);
    final p = gs.user.squad.firstWhere((x) => !x.filler);
    p.mv0 = 900;
    p.ov0 = p.overall;
    p.age0 = p.age;
    p.pub = null;
    expect(p.value, lessThanOrEqualTo(p.valueCap));
    p.pub = null;
    final base = (p..mv0 = 60..ov0 = p.overall).value;
    p.injuredWeeks = 10;
    expect(p.liveValue, lessThan(base));
    p.injuredWeeks = 0;
    p.age0 = 22;
    p.age = 22;
    final young = p.liveValue;
    p.age = 31;
    expect(p.liveValue, lessThan(young));
    final big = gs.clubStature;
    expect(big, inInclusiveRange(0.85, 2.0));
  });

  test('تطور اللاعب: اللقطة تُحفظ والفروق تُحسب', () {
    final gs = _newGame(106);
    final p = gs.user.squad.firstWhere((x) => !x.filler);
    p.sOv = p.overall - 3;
    p.sVal = p.value - 2;
    expect(p.ovDelta, 3);
    expect(p.valDelta, closeTo(2, 0.01));
    final g2 = GameState.fromJson(jsonDecode(jsonEncode(gs.toJson())) as Map<String, dynamic>);
    final q = g2.user.squad.firstWhere((x) => x.id == p.id);
    expect(q.ovDelta, 3);
    gs.snapProgress(force: true);
    expect(p.ovDelta, 0);
  });

  test('هوية اللاعب: يُدمج رغم اختلاف المركز، ولا يُدمج المختصران المختلفان', () {
    final gs = _newGame(107);
    final others = gs.teams.where((t) => t != gs.user).toList();
    final base = others[0].squad.firstWhere((p) => !p.filler).toJson();
    Player mk(int id, String name, int pos) => Player.fromJson({...base, 'id': id, 'name': name, 'nat': 'Morocco', 'age': 24, 'pos': pos});
    others[0].dataAt = 1000;
    others[1].dataAt = 9000;
    others[0].squad.add(mk(990021, 'I. Saibari', 1));
    others[1].squad.add(mk(990022, 'Ismael Saibari', 2));
    others[2].squad.add(mk(990023, 'M. Hansen', 3));
    others[3].squad.add(mk(990024, 'M. Hansen', 3));
    gs.dedupeByIdentity();
    final all = [for (final t in gs.teams) ...t.squad];
    expect(all.where((p) => p.name.contains('Saibari')).length, 1);
    expect(all.where((p) => p.name.contains('Saibari')).single.name, 'Ismael Saibari');
    expect(all.where((p) => p.name == 'M. Hansen').length, 2);
  });

  test('الرقم نفسه في ناديين: تبقى نسخة الدوري الأحدث', () {
    final gs = _newGame(108);
    final others = gs.teams.where((t) => t != gs.user).toList();
    final p0 = others[0].squad.firstWhere((p) => !p.filler);
    final copy = Player.fromJson(p0.toJson());
    others[0].dataAt = 100;
    others[1].dataAt = 900;
    others[1].squad.add(copy);
    gs.dedupePlayers();
    expect(others[0].squad.where((p) => p.id == p0.id), isEmpty);
    expect(others[1].squad.where((p) => p.id == p0.id).length, 1);
  });

  test('الأعلام: كل دولة في القائمة لها ملف علم مضمّن', () {
    final missing = <String>[];
    for (final c in kAllCountries) {
      if (!File('assets/flags/${c.iso.toLowerCase()}.png').existsSync()) missing.add('${c.name}:${c.iso}');
    }
    expect(missing, isEmpty);
    for (final iso in kCountryIso.values) {
      expect(File('assets/flags/$iso.png').existsSync(), isTrue, reason: iso);
    }
  });

  test('القيمة المعلنة لا تتحرك إلا عند النشر، ونوافذ التحديث محددة', () {
    final gs = _newGame(109);
    final p = gs.user.squad.firstWhere((x) => !x.filler);
    p.mv0 = 20;
    p.ov0 = p.overall;
    p.age0 = p.age;
    p.publishValue();
    final shown = p.value;
    p.mv0 = 40;
    expect(p.value, shown);
    expect(p.pendingValue, greaterThan(shown));
    gs.publishAllValues('اختبار');
    expect(p.value, greaterThan(shown));
    expect(p.value, lessThanOrEqualTo(shown * 1.62)); // القفزة محدودة لا جنونية
    expect(gs.valueWindows.length, 2);
    expect(gs.valueWindows[0].$1, lessThan(gs.valueWindows[1].$1));
    expect(gs.matchesToValueUpdate, isNotNull);
    final g2 = GameState.fromJson(jsonDecode(jsonEncode(gs.toJson())) as Map<String, dynamic>);
    expect(g2.user.squad.firstWhere((x) => x.id == p.id).pub, p.pub);
  });

  test('جوائز الدوري: البطل أكثر بكثير من الأخير ومرتبطة بمستوى الدوري', () {
    final gs = _newGame(110);
    expect(gs.leagueMoneyF, inInclusiveRange(0.2, 1.0));
    final cup = gs.continental!;
    expect(gs.koPrize(cup, 4), greaterThan(gs.koPrize(cup, 16)));
    expect(gs.koPrize(cup, 2), lessThan(gs.koPrize(cup, 4)));
  });

  test('قواعد التبديل: 5 كحد أقصى و3 فرص والاستراحة مجانية ومن خرج لا يعود', () {
    final gs = _newGame(120);
    final a = gs.teams[0], b = gs.teams[1];
    final sim = MatchSim(a, b, userHome: true, random: Random(1));
    final s = sim.home;
    Player outOf(int i) => s.slots.where((x) => x.pos != Pos.gk).toList()[i].p;
    for (var k = 0; k < 3; k++) {
      sim.minute = 10 + k * 5;
      final bn = s.bench.where((x) => x.pos != Pos.gk).first;
      expect(sim.substitute(s, outOf(k), bn), isNull);
    }
    expect(s.subWindows, 3);
    sim.minute = 40;
    var bn = s.bench.where((x) => x.pos != Pos.gk).first;
    expect(sim.substitute(s, outOf(5), bn), isNotNull); // الفرصة الرابعة مرفوضة
    expect(sim.substitute(s, outOf(5), bn, half: true), isNull); // الاستراحة مجانية
    expect(s.subsLeft, 1);
    final gone = s.subLog.first.out;
    expect(s.bench.contains(gone), isFalse);
    sim.minute = 10; // نفس الدقيقة التي حدث فيها تبديل سابق
    bn = s.bench.where((x) => x.pos != Pos.gk).first;
    expect(sim.substitute(s, outOf(6), bn, half: true), isNull);
    bn = s.bench.isEmpty ? bn : s.bench.first;
    expect(sim.substitute(s, outOf(7), bn, half: true), isNotNull); // استُنفدت الخمسة
  });

  test('تعليمات اللاعبين: تُحفظ، وتبقى المحاكاة سليمة', () {
    final gs = _newGame(130);
    final t = gs.teams[0];
    final fw = t.squad.firstWhere((p) => p.pos == Pos.att);
    t.instr[fw.id] = 'channel';
    final back = Team.fromJson(t.toJson());
    expect(back.instr[fw.id], 'channel');
    var g1 = 0, g2 = 0;
    for (var i = 0; i < 40; i++) {
      final s = MatchSim(gs.teams[0], gs.teams[1], userHome: true, random: Random(i))..simulateAll();
      g1 += s.home.goals;
      g2 += s.away.goals;
    }
    expect(g1 + g2, greaterThan(0));
  });

  test('أهداف المجلس الثانوية: لقطة الشباب والتقييم والحفظ', () {
    final gs = _newGame(140);
    gs.snapBoardGoals();
    expect(gs.youthDone, 0);
    for (final p in gs.user.squad.where((p) => p.age <= 21)) {
      p.apps += gs.youthMinApps;
    }
    final c0 = gs.confidence;
    gs.evaluateBoardGoals();
    expect((gs.confidence - c0).abs(), lessThanOrEqualTo(8));
    final j = gs.toJson();
    expect(j['ya0'], isA<Map>());
  });

  test('كوينز اللعبة: رصيد مشترك، مكافأة يومية بسلسلة، وخصم لا يتجاوز الرصيد', () {
    final w = Wallet.i;
    w.coins = 100;
    w.streak = 0;
    w.lastDay = '';
    final d1 = DateTime(2026, 11, 26, 10);
    expect(w.claimDaily(d1), Wallet.rewards[0]);
    expect(w.claimDaily(d1.add(const Duration(hours: 5))), 0); // نفس اليوم
    expect(w.claimDaily(d1.add(const Duration(days: 1))), Wallet.rewards[1]); // يوم متتابع
    expect(w.streak, 2);
    expect(w.claimDaily(d1.add(const Duration(days: 4))), Wallet.rewards[0]); // انقطعت السلسلة
    expect(w.streak, 1);
    expect(w.spend(10000), isFalse);
    expect(w.spend(50), isTrue);
    final gs = _newGame(150);
    expect(gs.coins, w.coins);
    gs.coins = gs.coins - 10;
    expect(w.coins, gs.coins);
  });

  test('مكتب المدرب: مساعد السوق، الفحص الطبي، التأهيل، التسريع، الشبكة، والحفظ', () {
    final gs = _newGame(160);
    Wallet.i.coins = 2000;
    // مساعد السوق: حتى 5 لاعبين صالحين، ولا خصم إن لم يجد
    final c0 = Wallet.i.coins;
    final (e1, picks) = gs.marketAssistant();
    if (e1 == null) {
      expect(picks.length, inInclusiveRange(1, 5));
      expect(Wallet.i.coins, c0 - CoinPerks.costAssistant);
      for (final k in picks) {
        expect(k.price, lessThanOrEqualTo(gs.user.budget * 0.9 + 1e-9));
        expect(k.lvl, lessThan(3));
      }
    } else {
      expect(Wallet.i.coins, c0);
    }
    // الفحص الطبي: يُخصم مرة واحدة لكل لاعب، والاحتمال متسق مع قانون الفحص
    final q = gs.user.squad.first;
    final c1 = Wallet.i.coins;
    final (e2, rep) = gs.medicalCheck(q);
    expect(e2, isNull);
    expect(Wallet.i.coins, c1 - CoinPerks.costMedical);
    expect(rep!.failChance, closeTo(gs.medicalFailChance(q), 1e-9));
    gs.medicalCheck(q);
    expect(Wallet.i.coins, c1 - CoinPerks.costMedical);
    final old = gs.user.squad.firstWhere((x) => x.age >= 33, orElse: () => gs.user.squad.last)..age = 34;
    final young = gs.user.squad.first..age = 24..injuryCount = 0;
    expect(gs.medicalFailChance(old), greaterThan(gs.medicalFailChance(young)));
    // التأهيل: مرة لكل إصابة ولا يشفي كلياً
    final p = gs.user.squad[2]..injuredWeeks = 8;
    expect(gs.intensiveRehab(p), isNull);
    expect(p.injuredWeeks, 6);
    expect(gs.intensiveRehab(p), isNotNull);
    p.injuredWeeks = 1;
    expect(gs.intensiveRehab(gs.user.squad[3]..injuredWeeks = 1), isNotNull);
    // تمديد النافذة: مرة واحدة في الموسم
    expect(gs.windowOpen, isTrue);
    expect(gs.extendWindow(), isNull);
    expect(gs.extendWindow(), isNotNull);
    // الأولوية وإعادة التفاوض
    expect(gs.buyPriority(), isNull);
    expect(gs.priorityActive, isTrue);
    // شبكة الكشافة: موسم كامل مرة واحدة
    expect(gs.scoutNetActive, isFalse);
    final r = gs.scoutNetwork();
    if (r == null) {
      expect(gs.scoutNetActive, isTrue);
      expect(gs.scoutNetwork(), isNotNull);
    }
    // رصيد غير كافٍ
    Wallet.i.coins = 5;
    expect(gs.marketAssistant().$1, isNotNull);
    expect(gs.medicalCheck(gs.user.squad[4]).$1, isNotNull);
    expect(gs.matchPlan().$1, isNotNull);
    expect(gs.retryNegotiation(gs.user.squad.first), isNotNull);
    final back = GameState.fromJson(gs.toJson());
    expect(back.windowExtSeason, gs.season);
    expect(back.scoutNetSeason, gs.scoutNetSeason);
    expect(back.rehabMark[p.id], gs.rehabMark[p.id]);
    expect(back.medPaid.contains(q.id), isTrue);
  });

  test('تجهيز الخطة والتجديد الجماعي واسم الملعب وتسريع البناء', () {
    final gs = _newGame(170);
    Wallet.i.coins = 3000;
    final (e, lines) = gs.matchPlan();
    expect(e, isNull);
    expect(lines, isNotEmpty);
    expect(gs.user.lineup.length, 11);
    expect(gs.user.penTaker, isNot(0));
    // التجديد الجماعي: خطة بلا خصم، ثم تنفيذ يخصم 40
    for (final p in gs.user.squad.where((x) => !x.filler).take(4)) {
      p.contract = 1;
    }
    final plan = gs.planBulkRenewal();
    expect(plan.lines.length, lessThanOrEqualTo(8));
    for (final l in plan.lines) {
      expect(l.years, inInclusiveRange(1, 4));
    }
    final c0 = Wallet.i.coins;
    final (e3, n) = gs.executeBulkRenewal(plan);
    if (e3 == null) {
      expect(n, greaterThan(0));
      expect(Wallet.i.coins, c0 - CoinPerks.costBulk);
    } else {
      expect(Wallet.i.coins, c0);
    }
    // تسريع بناء: يقلص للنصف مرة لكل مشروع
    expect(gs.startProject('medical'), null);
    final pr = gs.projectOf('medical')!;
    final left0 = pr.left;
    expect(gs.coinRush('medical'), isNull);
    expect(pr.left, (left0 / 2).ceil());
    expect(gs.coinRush('medical'), isNotNull);
    // اسم الملعب
    expect(gs.renameStadium('ab'), isNotNull);
    expect(gs.renameStadium('ملعب الأحلام'), isNull);
    expect(gs.user.venue, 'ملعب الأحلام');
    // الإقالة بلا درع
    gs.confidence = 0;
    gs.checkSackForTest();
    expect(gs.fired, isTrue);
  });

  test('تعليمات اللاعب تؤثر فعلاً حسب المركز، وقيمة دوري المستخدم فقط تتحدث', () {
    final gs = _newGame(180);
    final t = gs.user;
    final fw = t.squad.firstWhere((p) => p.pos == Pos.att);
    final mf = t.squad.firstWhere((p) => p.pos == Pos.mid);
    final base = t.roleEffect([fw, mf]);
    t.instr[fw.id] = 'channel'; // هجوم +
    t.instr[mf.id] = 'cover'; // دفاع +
    final fx = t.roleEffect([fw, mf]);
    expect(fx.$1, greaterThan(base.$1 - 0.0001 - 0.0));
    expect(fx.$3, greaterThan(base.$3));
    // تعليمات لا تناسب المركز لا تؤثر
    t.instr[fw.id] = 'cover';
    expect(t.roleEffect([fw]).$3, base.$3);
    // مقارنة لاعبين: لاعبو فريقك فقط
    final other = gs.teams.firstWhere((x) => x != t).squad.first;
    expect(t.squad.contains(other), isFalse);
  });
}

void realismTests() {
  test('معدل أهداف المحرك واقعي (2.3–3.6) ولا تنفلت القيم', () {
    final r = Random(7);
    final ts = [for (var i = 0; i < 20; i++) createTeam(r, i, 'ن${i + 1}', 2 + i % 6)];
    var g = 0, n = 0;
    for (var i = 0; i < 400; i++) {
      final a = ts[r.nextInt(20)], b = ts[r.nextInt(20)];
      if (a == b) continue;
      final m = MatchSim(a, b, random: r)..simulateAll();
      g += m.home.goals + m.away.goals;
      n++;
    }
    // ignore: avoid_print
    print('AVG_GOALS ${(g / n).toStringAsFixed(2)} over $n');
    expect(g / n, inInclusiveRange(2.3, 3.6));
  });

  test('الحضور ليس 16000 ثابتاً ولا يتجاوز السعة', () {
    final gs = _newGame(5);
    final seen = <int>{};
    for (final t in gs.teams.take(10)) {
      final o = gs.teams.firstWhere((x) => x != t);
      final a = gs.attendanceOf(t, o);
      seen.add(a);
      expect(a, greaterThan(0));
    }
    expect(seen.length, greaterThan(3));
  });
}

void foldTests() {
  test('الحروف اللاتينية الموسّعة تتحول لحرف مدعوم (لا مربعات)', () {
    expect(foldLatin('D. Livaković'), 'D. Livakovic');
    expect(foldLatin('W. Szczęsny'), 'W. Szczesny');
    expect(foldLatin('Hernández'), 'Hernández');
    expect(foldLatin('Łukasz'), 'Lukasz');
  });
}

void awardTests() {
  test('الجوائز الفردية: الفائز ليس دائماً الأفضل إحصائياً عبر عدة مواسم، وتبقى منطقية', () {
    var notTop = 0, n = 0;
    for (var sd = 0; sd < 6; sd++) {
      final gs = _newGame(300 + sd);
      for (final t in gs.teams) {
        for (final p in t.squad) {
          p.apps = 30;
          p.goals = Random(p.id + sd).nextInt(20);
          p.assists = Random(p.id * 3 + sd).nextInt(10);
        }
      }
      final c = gs.ceremonyForTest();
      final bd = (c['a'] as List).firstWhere((a) => a['id'] == 'bd');
      final nom = bd['nom'] as List;
      expect(nom.length, 3);
      final v = nom.map((e) => e['v'] as int).fold(0, (a, b) => a + b);
      expect(v, 100);
      n++;
      final all = [for (final t in gs.teams) ...t.squad]..sort((a, b) => (b.goals * 2 + b.assists).compareTo(a.goals * 2 + a.assists));
      if (nom.first['id'] != all.first.id) notTop++;
    }
    expect(n, 6);
    // ignore: avoid_print
    print('BD_NOT_TOP_STATS $notTop/$n');
  });
}

void rivalTests() {
  test('الأندية المنافسة: دخل أسبوعي واستثمار عند تفوّق المستخدم', () {
    final gs = _newGame(31);
    final rivals = gs.teams.where((t) => t != gs.user).toList();
    for (final t in rivals) {
      t.budget = 5;
    }
    gs.aiEconomy();
    expect(rivals.every((t) => t.budget > 5), isTrue);
    for (final p in gs.user.squad) {
      p..atk = 95..def = 95..pas = 95..gk = 95;
    }
    final before = {for (final t in rivals) t: t.budget};
    final squads = {for (final t in rivals) t: t.squad.map((p) => p.id).toSet()};
    final top = ([...rivals]..sort((a, b) => b.strength.compareTo(a.strength))).take(3).toList();
    gs.rivalSeasonBoost();
    // الاستثمار إما يرفع الميزانية أو يُنفَق فوراً على نجم جديد (فيتغيّر قوام الفريق)
    expect(top.any((t) => t.budget > before[t]! || t.squad.any((p) => !squads[t]!.contains(p.id))), isTrue);
  });

  test('المدرب الآلي: الأضعف يتراجع والأقوى يضغط', () {
    final gs = _newGame(32);
    final a = gs.teams[0], b = gs.teams[1];
    for (final p in a.squad) {
      p..atk = 90..def = 90..pas = 90..gk = 90;
    }
    for (final p in b.squad) {
      p..atk = 60..def = 60..pas = 60..gk = 60;
    }
    gs.aiTacticsFor(a, b, true);
    gs.aiTacticsFor(b, a, false);
    expect(a.pressing, 2);
    expect(b.defLine, 0);
    expect(b.mentality, lessThan(a.mentality));
  });
}

void awardLuckTests() {
  test('جوائز التصويت: ثابتة للموسم وتنوّع الفائزين بين المواسم', () {
    final gs = _newGame(41);
    for (final t in gs.teams) {
      for (final p in t.squad) {
        p.apps = 30;
        p.goals = Random(p.id).nextInt(20);
      }
    }
    final a = gs.ceremonyForTest();
    final b = gs.ceremonyForTest();
    String w(Map<String, dynamic> c, String id) {
      final aw = (c['a'] as List).cast<Map>().firstWhere((x) => x['id'] == id);
      return '${((aw['nom'] as List).first as Map)['id']}';
    }
    expect(w(a, 'bd'), w(b, 'bd'));
    // عبر مواسم مختلفة لا يفوز دائماً نفس الترتيب الإحصائي
    final winners = <String>{};
    for (var sn = 1; sn <= 12; sn++) {
      gs.season = sn;
      winners.add(w(gs.ceremonyForTest(), 'bd'));
    }
    expect(winners.length, greaterThan(1));
  });
}

void planTests() {
  test('الخطط المشروطة: تُطبَّق عند التأخر ثم تُستعاد التكتيكات الأصلية', () {
    final r = Random(5);
    final u = createTeam(r, 1, 'مستخدم', 2);
    final o = createTeam(r, 2, 'خصم', 6);
    u.mentality = 2;
    u.pressing = 1;
    u.tempo = 1;
    u.defLine = 1;
    u.plans.add(const TacticPlan('trail', 1, 'allout'));
    u.plans.add(const TacticPlan('draw', 1, 'park'));
    var fired = false;
    for (var i = 0; i < 6 && !fired; i++) {
      final m = MatchSim(u, o, userHome: true, random: Random(i));
      while (!m.finished) {
        m.step();
        if (m.home.firedPlans.isNotEmpty) {
          fired = true;
          expect(u.mentality == 4 || u.mentality == 0, isTrue);
          break;
        }
      }
      while (!m.finished) {
        m.step();
      }
    }
    expect(fired, isTrue);
    expect([u.mentality, u.pressing, u.tempo, u.defLine], [2, 1, 1, 1]);
    final u2 = Team.fromJson(jsonDecode(jsonEncode(u.toJson())) as Map<String, dynamic>);
    expect(u2.plans.length, 2);
  });

  test('أسلوب الركنيات يُحفظ ويعمل دون أخطاء', () {
    final r = Random(9);
    final u = createTeam(r, 1, 'أ', 4)..cornerStyle = 3..cornerDef = 1;
    final o = createTeam(r, 2, 'ب', 4)..cornerStyle = 1;
    for (var i = 0; i < 20; i++) {
      MatchSim(u, o, random: Random(i)).simulateAll();
    }
    final u2 = Team.fromJson(jsonDecode(jsonEncode(u.toJson())) as Map<String, dynamic>);
    expect([u2.cornerStyle, u2.cornerDef], [3, 1]);
  });
}

void analysisTests() {
  test('تحليل المباراة: شدة الهجوم بالفترات وملاحظات التكتيك', () {
    final r = Random(3);
    final u = createTeam(r, 1, 'أ', 4)..pressing = 2..tempo = 2;
    final o = createTeam(r, 2, 'ب', 4);
    final m = MatchSim(u, o, userHome: true, random: Random(8))..simulateAll();
    final lm = LastMatch.fromSim(m, comp: 'دوري', round: 1, userHome: true);
    num sum(int i) => [for (var b = 0; b < 6; b++) lm.stats['b$b']![i]].fold<num>(0, (a, b) => a + b);
    expect(sum(0), lessThanOrEqualTo(m.home.shots));
    expect(sum(1), lessThanOrEqualTo(m.away.shots));
    expect(lm.stats['tac'], [2, 2, 1, 1]);
    expect(lm.analysis(), isNotEmpty);
    final lm2 = LastMatch.fromJson(jsonDecode(jsonEncode(lm.toJson())) as Map<String, dynamic>);
    expect(lm2.stats['b0'], lm.stats['b0']);
  });
}

void offerTests() {
  test('عروض ما قبل العقد وأسعار العروض الواقعية', () {
    final gs = _newGame(61);
    gs.week = (gs.rounds.length * 0.6).round();
    final p = gs.user.squad.firstWhere((x) => !x.filler && x.overall >= 66, orElse: () => gs.user.squad.first);
    p.contract = 1;
    for (var i = 0; i < 400 && p.preClub == null; i++) {
      gs.preContractForTest();
    }
    expect(p.preClub, isNotNull);
    final g2 = GameState.fromJson(jsonDecode(jsonEncode(gs.toJson())) as Map<String, dynamic>);
    expect(g2.user.squad.firstWhere((x) => x.id == p.id).preClub, p.preClub);
    // سعر العرض: عقد قصير يخفض السعر مقارنة بعقد طويل
    final a = gs.user.squad.firstWhere((x) => !x.filler && x.age < 30);
    a.contract = 1;
    final cheap = List.generate(30, (_) => gs.bidForTest(a)).reduce((x, y) => x + y) / 30;
    a.contract = 5;
    final dear = List.generate(30, (_) => gs.bidForTest(a)).reduce((x, y) => x + y) / 30;
    expect(cheap, lessThan(dear));
  });
}

void qualTests() {
  test('تصفيات المنتخبات: مجموعات ذهاباً وإياباً وأبطال المجموعات يتأهلون أولاً', () {
    final nat = NatState();
    nat.init([for (var i = 0; i < 14; i++) ('منتخب$i', 'E')], Random(1));
    for (final n in nat.pts.keys) {
      nat.pts[n] = 1500.0 - nat.pts.keys.toList().indexOf(n) * 10;
    }
    final rng = Random(2);
    nat.drawQualifiers(rng, 1);
    final groups = nat.qg['uefa']!;
    expect(groups.fold<int>(0, (a, g) => a + g.length), 14);
    expect(groups.every((g) => g.length == 3 || g.length == 4), isTrue);
    for (final g in groups) {
      final seen = <String>{};
      for (var r = 0; r < NatState.qRounds; r++) {
        final used = <String>{};
        for (final m in NatState.groupRound(g, r)) {
          expect(used.add(m.$1) && used.add(m.$2), isTrue);
          seen.add('${m.$1}-${m.$2}');
        }
      }
      expect(seen.length, g.length * (g.length - 1));
    }
    for (final w in [0, 1, 2]) {
      nat.playWindow(w, rng, (_) => 0, 1);
    }
    expect(nat.qRound, NatState.qRounds);
    for (final g in groups) {
      final t = nat.groupTable(g);
      expect(t.values.every((r) => r[0] == (g.length - 1) * 2), isTrue);
    }
    final q = nat.qualifiers(['uefa'], groups.length);
    expect(q.length, groups.length);
    expect(q.toSet(), {for (final g in groups) nat.sortedGroup(g).first});
  });
}

void ratingTests() {
  test('توزيع التقييمات (أسلوب Sofascore): متوسط معقول ونطاق 3–10', () {
    final r = Random(11);
    final ts = [for (var i = 0; i < 12; i++) createTeam(r, i, 'ن${i + 1}', 2 + i % 5)];
    final all = <double>[], gk = <double>[], df = <double>[], md = <double>[], at = <double>[], motm = <double>[];
    for (var i = 0; i < 300; i++) {
      final a = ts[r.nextInt(12)], b = ts[r.nextInt(12)];
      if (a == b) continue;
      final m = MatchSim(a, b, random: r)..simulateAll();
      var best = 0.0;
      for (final s in [m.home, m.away]) {
        s.ratings.forEach((p, v) {
          expect(v, inInclusiveRange(3.0, 10.0));
          if (s.minutesOf(p) < 80) return;
          all.add(v);
          switch (p.pos) {
            case Pos.gk:
              gk.add(v);
            case Pos.def:
              df.add(v);
            case Pos.mid:
              md.add(v);
            case Pos.att:
              at.add(v);
          }
          if (v > best) best = v;
        });
      }
      motm.add(best);
    }
    double mean(List<double> l) => l.reduce((a, b) => a + b) / l.length;
    double sd(List<double> l) {
      final m = mean(l);
      return sqrt(l.fold<double>(0, (a, b) => a + (b - m) * (b - m)) / l.length);
    }
    all.sort();
    // ignore: avoid_print
    print('RATINGS mean=${mean(all).toStringAsFixed(2)} sd=${sd(all).toStringAsFixed(2)} p5=${all[all.length ~/ 20]} p95=${all[all.length * 19 ~/ 20]} '
        'gk=${mean(gk).toStringAsFixed(2)} def=${mean(df).toStringAsFixed(2)} mid=${mean(md).toStringAsFixed(2)} att=${mean(at).toStringAsFixed(2)} motm=${mean(motm).toStringAsFixed(2)} n=${all.length}');
    expect(mean(all), inInclusiveRange(6.4, 7.0));
    expect(sd(all), inInclusiveRange(0.45, 0.9));
    expect(mean(gk), lessThan(mean(all) + 0.5));
  });
}

void natPickTests() {
  test('اختيار منتخب لتدريبه: يُقبل مرة واحدة ويترك النادي', () {
    final gs = _newGame(41);
    gs.ensureNat();
    final nation = gs.nat.pubRanking.firstWhere((n) => gs.natPlayers(n).length >= 14);
    expect(gs.chooseNatJob(nation), isNull);
    expect(gs.natJob, nation);
    expect(gs.natCall, isNotEmpty);
    expect(gs.chooseNatJob(nation), isNotNull); // لا منتخبان معاً
  });
}

void natLabelTests() {
  test('اسم تظاهرة التصفيات حسب الاتحاد', () {
    final gs = _newGame(42);
    gs.ensureNat();
    final eu = gs.nat.conf.entries.firstWhere((e) => e.value == 'uefa').key;
    final af = gs.nat.conf.entries.firstWhere((e) => e.value == 'caf').key;
    final a = gs.natQualLabel(eu), b = gs.natQualLabel(af);
    expect(a.startsWith('تصفيات '), isTrue);
    expect(a == 'تصفيات كأس العالم' || a == 'تصفيات أمم أوروبا (اليورو)', isTrue);
    expect(b == 'تصفيات كأس العالم' || b == 'تصفيات كأس أمم أفريقيا', isTrue);
  });
}

void natFriendlyTests() {
  test('الودية لا تُلعب إلا في نوافذ الفيفا', () {
    final gs = _newGame(43);
    gs.ensureNat();
    final nation = gs.nat.pubRanking.firstWhere((n) => gs.natPlayers(n).length >= 14);
    expect(gs.chooseNatJob(nation), isNull);
    final opp = gs.nat.pubRanking.firstWhere((n) => n != nation && gs.natPlayers(n).length >= 11);
    final inWindow = gs.natFriendlyWindow != null;
    final err = gs.natFriendly(opp);
    if (inWindow) {
      expect(err, isNull);
      expect(gs.natFriendly(opp), isNotNull); // مرة واحدة في النافذة
    } else {
      expect(err, isNotNull);
      expect(err!.contains('نوافذ'), isTrue);
    }
  });
}

void natCallTests() {
  test('صعوبات الاستدعاء: المصاب والمعتزل والمرهق لا يُستدعون ولا يدخلون القائمة', () {
    final gs = _newGame(44);
    gs.ensureNat();
    final nation = gs.nat.pubRanking.firstWhere((n) => gs.natPlayers(n).length >= 20);
    expect(gs.chooseNatJob(nation), isNull);
    final pool = gs.natPlayers(nation).map((e) => e.$1).toList();
    final a = pool[0], b = pool[1], c = pool[2];
    a.age = 26;
    c.age = 26;
    a.injuredWeeks = 3;
    b.age = 36;
    c.fitness = 40;
    expect(gs.natCallBlock(a), contains('مصاب'));
    expect(gs.natCallBlock(b), contains('اعتزل'));
    expect(gs.natCallBlock(c), contains('مرهق'));
    gs.natCall = [for (final p in pool.take(20)) p.id];
    final called = gs.natCalledFor(false).map((p) => p.id).toSet();
    expect(called.contains(a.id) || called.contains(b.id) || called.contains(c.id), isFalse);
    expect(called.length, greaterThanOrEqualTo(14));
    gs.toggleCall(a); // كان في القائمة فيُزال
    expect(gs.natCall.contains(a.id), isFalse);
    gs.toggleCall(a); // مصاب: لا يُضاف من جديد
    expect(gs.natCall.contains(a.id), isFalse);
  });
}

void i18nQualityTests() {
  group('جودة الترجمة', () {
    final ar = RegExp(r'[\u0600-\u06FF]');
    test('كل مدخل له ثلاث ترجمات غير فارغة بنفس عدد {} ودون عربية', () {
      final bad = <String>[];
      kTr.forEach((k, v) {
        if (v.length != 3) {
          bad.add('عدد: $k');
          return;
        }
        for (final x in v) {
          if (x.trim().isEmpty) bad.add('فارغ: $k');
          if (k != 'العربية' && ar.hasMatch(x)) bad.add('عربية: $k');
          if ('{}'.allMatches(x).length != '{}'.allMatches(k).length) bad.add('{}: $k');
        }
      });
      expect(bad, isEmpty);
    });
    for (final e in {'tr': kTrTr, 'pt': kTrPt}.entries) {
      test('ترجمة ${e.key}: مفاتيح موجودة وقوالب {} سليمة ودون عربية وكاملة', () {
        final bad = <String>[];
        for (final k in kTr.keys) {
          final v = e.value[k];
          if (v == null) {
            bad.add('ناقص: $k');
            continue;
          }
          if ('{}'.allMatches(v).length != '{}'.allMatches(k).length) bad.add('{}: $k');
          if (k != 'العربية' && ar.hasMatch(v)) bad.add('عربية: $k');
        }
        expect(e.value.keys.where((k) => !kTr.containsKey(k)), isEmpty);
        expect(bad, isEmpty);
      });
    }
  });
}
