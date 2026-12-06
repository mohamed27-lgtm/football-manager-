import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'countries.dart' show kAllCountries;
import 'flags.dart' show kDomesticCupId;
import 'attributes.dart';
import 'tactical_fit.dart';
import 'continental.dart';
import 'economy_tier.dart';
import 'cups.dart';
import 'latin_format.dart';
import 'data.dart';
import 'engine.dart';
import 'finance.dart';
import 'models.dart';
import 'wallet.dart';
import 'names.dart';
import 'last_match.dart';
import 'calendar.dart';
import 'sponsors.dart';
import 'transfers.dart';
import 'world.dart';
import 'coaches.dart';
import 'stadiums.dart';
import 'importer.dart';
import 'bundled.dart';
import 'api_football.dart';

part 'awards_logic.dart';
part 'world_rank.dart';
part 'facilities_logic.dart';
part 'coin_perks.dart';
part 'rivals_logic.dart';
part 'tickets_logic.dart';
part 'club_logic.dart';
part 'loans_logic.dart';
part 'dual_logic.dart';
part 'jobs_logic.dart';
part 'intl_logic.dart';
part 'world_leagues.dart';
part 'national_logic.dart';
part 'transfer_realism.dart';

class NextMatch {
  final String comp, round, time;
  final Team home, away;
  final DateTime date;
  final int daysUntil;
  final Cup? cup;
  const NextMatch({required this.comp, required this.round, required this.home, required this.away, required this.date, required this.time, required this.daysUntil, this.cup});
}

class ScheduledMatch {
  final String comp, key, round, time;
  final DateTime date;
  final Team? home, away;
  const ScheduledMatch({required this.comp, required this.key, required this.round, required this.date, required this.time, this.home, this.away});
}

class Fixture {
  final int home, away;
  int? hg, ag;
  Fixture(this.home, this.away);
  bool get played => hg != null;
}

const trainingModes = <String, String>{
  'technical': 'فني',
  'physical': 'بدني',
  'mental': 'ذهني',
  'tactical': 'تكتيكي',
};

/// تحويل أنماط التدريب القديمة في الحفظات
String migrateTraining(String k) => switch (k) {
      'attack' || 'balanced' => 'technical',
      'fitness' => 'physical',
      'rest' => 'mental',
      'defense' || 'passing' => 'tactical',
      _ => trainingModes.containsKey(k) ? k : 'technical',
    };

enum TaskAction { offers, board, contracts, injuries, match, job }

class GameTask {
  final String id, title, body, reason, due;
  final bool urgent;
  final TaskAction action;
  const GameTask({required this.id, required this.title, required this.body, required this.reason, required this.due, required this.urgent, required this.action});
}

class SaveMeta {
  final int id, season, week, difficulty;
  final String club, league;
  final String? badge;
  final int at;
  int bytes = 0; // حجم الحفظ على الجهاز (تقريبي)
  SaveMeta(this.id, this.club, this.league, this.season, this.week, this.badge, this.at, this.difficulty);
  Map<String, dynamic> toJson() => {'id': id, 'club': club, 'league': league, 's': season, 'w': week, 'b': badge, 'at': at, 'd': difficulty};
  factory SaveMeta.fromJson(Map<String, dynamic> j) => SaveMeta(j['id'] as int, j['club'] as String, j['league'] as String,
      j['s'] as int, j['w'] as int, j['b'] as String?, (j['at'] as num).toInt(), (j['d'] as int?) ?? 1);
}

class GameState extends ChangeNotifier {
  /// يُضبط عند تسجيل الدخول ليكون لكل حساب حفظه الخاص
  static String slot = '';
  /// رقم خانة الحفظ الحالية (0 = الحفظ القديم)؛ كل مسيرة لها خانة مستقلة
  static int activeId = 0;
  int saveId = 0;
  static String _kOf(int id) => id == 0 ? 'fm_save_v2$slot' : 'fm_save_v2${slot}_g$id';
  static String get _key => _kOf(activeId);
  static String get _idxKey => 'fm_idx$slot';

  final Random rng = Random();
  late List<Team> teams;
  List<Team> upper = [], lower = []; // الدرجة الأعلى والأدنى
  String upperName = '', lowerName = '';
  int div = 1; // درجة نادي المستخدم الحالية

  /// مستوى الدوري (0.2 - 1.0) من متوسط قوة أنديته: الدوريات الكبرى توزع جوائز أكبر بكثير
  double get leagueMoneyF {
    final l = teams.where((t) => t.squad.isNotEmpty).toList();
    if (l.isEmpty) return 1.0;
    final avg = l.fold(0.0, (a, t) => a + t.strength) / l.length;
    return ((avg - 58) / 16).clamp(0.2, 1.0).toDouble();
  }

  /// نسبة جوائز البطولة القارية إلى دوري أبطال أوروبا (UEFA 2024/25: المشاركة 18.6M، دور الـ16 11M، الربع 12.5M، النصف 15M، النهائي 18.5M، اللقب +6.5M)
  double prizeScale(Cup c) {
    final swiss = realWorld && confedOf(country).swiss;
    return switch (c.key) {
      'con' => swiss ? 1.0 : (realWorld ? 0.3 : 0.5),
      'uel' => 0.32,
      'uecl' => swiss ? 0.15 : 0.1,
      _ => 0.5,
    };
  }

  /// جائزة بلوغ الدور التالي بعد الفوز في دور حجمه [size]
  double koPrize(Cup c, int size) => prizeScale(c) *
      switch (size) {
        32 => 11.0,
        16 => 12.5,
        8 => 15.0,
        4 => 18.5,
        _ => 6.5,
      };

  /// معامل الدخل حسب الدرجة (البث والجوائز أقل في الدرجات الدنيا)
  double get divFactor => div <= 1 ? 1.0 : (div == 2 ? 0.6 : 0.4);
  late Team user;
  late List<List<Fixture>> rounds;

  int season = 1;
  int week = 0;
  int objective = 6;

  /// أهداف المجلس الثانوية: مالي (نسبة الرواتب) وشباب (إشراك لاعبين ≤21 سنة). تُقاس من لقطة بداية الموسم
  final Map<int, int> youthApps0 = {};
  int get youthNeed => 3;
  int get youthMinApps => 8;
  int get youthDone => user.squad.where((p) => p.age <= 21 && p.apps - (youthApps0[p.id] ?? p.apps) >= youthMinApps).length;
  bool get finGoalOk => ffpRevenue <= 0 || ffpRatio <= 0.85;
  void snapBoardGoals() {
    youthApps0
      ..clear()
      ..addEntries(user.squad.where((p) => p.age <= 21).map((p) => MapEntry(p.id, p.apps)));
  }

  /// يقيّم الهدفين الثانويين عند نهاية الموسم (يُستدعى بعد هدف المركز)
  void evaluateBoardGoals() {
    final yo = youthDone >= youthNeed;
    final fo = finGoalOk && user.budget >= 0;
    if (fo) {
      confidence = min(100, confidence + 4);
      news.insert(0, '💼 الهدف المالي محقق: الرواتب ضمن ${(0.85 * 100).round()}% من الإيرادات');
    } else {
      confidence = max(0, confidence - 4);
      news.insert(0, '💼 أخفقت في الهدف المالي (الرواتب ${(ffpRatio * 100).round()}% من الإيرادات أو ميزانية سالبة)');
    }
    if (yo) {
      confidence = min(100, confidence + 4);
      news.insert(0, '🌱 هدف الشباب محقق: $youthDone لاعبين شباب لعبوا أكثر من $youthMinApps مباريات');
    } else {
      confidence = max(0, confidence - 2);
      news.insert(0, '🌱 لم يتحقق هدف الشباب ($youthDone من $youthNeed)');
    }
  }
  String leagueName = 'الدوري الافتراضي';
  String country = '';
  int leagueId = 0;
  double confidence = 60;
  String training = 'technical';
  int trainIntensity = 1; // 0 خفيف، 1 متوسط، 2 مكثف
  static const intensityGain = [0.7, 1.0, 1.35];
  static const intensityRec = [4.0, 0.0, -5.0];
  bool fired = false;
  bool seasonOver = false;
  final List<String> news = [];
  final List<String> roundResults = [];
  List<Player> market = [];
  /// لاعبون أحرار حقيقيون (أُطلقوا من أنديتهم أو انتهت عقودهم) + مواهب مولَّدة بعد الاعتزال
  List<Player> freeAgents = [];
  /// حفل جوائز نهاية الموسم: يُبنى عند انتهاء الدوري ويُمسح عند بدء الموسم الجديد
  Map<String, dynamic>? ceremony;
  /// جوائز مُحتسبة ومؤجَّلة لموعدها الحقيقي (الكرة الذهبية، ذا بيست، الولد الذهبي)
  List<Map<String, dynamic>> pendingAwards = [];
  /// دوريات العالم الأخرى تُلعب آلياً، وخزائن ألقاب كل الأندية (مفتاح النادي ← ألقابه)
  final List<WorldLeague> wLeagues = [];
  final Map<String, List<String>> clubHonours = {};
  final List<JobOffer> natOffers = []; // عروض تدريب منتخبات
  int natObjective = 0;
  String? natJob; // المنتخب الذي تدرّبه بجانب ناديك
  List<int> natCall = [];
  int natFriendlyWeek = -1;
  // مباريات المنتخب المباشرة: نافذة معلّقة بانتظار أن تلعبها، ومباراتك الجارية، ونتائج ما لُعب منها
  int natLiveWin = -1;
  final List<(String, String, bool)> natLiveFix = [];
  (String, String, bool)? natLiveCur;
  bool natLiveFr = false;
  final Map<String, (int, int)> natLiveRes = {};
  Map<Player, List<num>>? natLiveBackup;
  final List<List<dynamic>> natJobLog = []; // [موسم، خصم، لنا، علينا، 0 رسمية/1 ودية، 1 أرض/0 خارج]
  final Map<int, Map<String, Team>> wTeams = {}; // فرق الدوريات العالمية (مؤقتة، تُبنى عند الحاجة)
  List<WorldPlayer>? wpCache; // ذاكرة مؤقتة لترتيب لاعبي العالم (لا تُحفظ)
  String wpKey = '';
  final Map<int, WorldCup> wCups = {}; // الكؤوس المحلية في دول العالم
  final Map<String, String> worldChamps = {};
  final Map<String, List<String>> worldMoves = {}; // 'id|موسم' -> +صعد / -هبط
  final List<String> worldFeed = [];
  void touch() {
    notifyListeners();
    unawaited(save());
  }

  MatchSim? sim;
  Finance fin = Finance();
  void _wireFin() {
    fin.clockSeason = () => season;
    fin.clockWeek = () => week;
    fin.clockDay = () => dayCursor;
  }
  final List<Offer> offers = [];
  /// مباريات ودية متبقية في الإعداد (تُجدَّد كل موسم)
  int friendliesLeft = 3;
  /// آخر عدد مباريات رسمية جرى عنده توقف دولي (يمنع التكرار)
  int intlDone = 0;
  /// عرض استحواذ معلّق من مستثمر (اسمه) وموسم آخر استحواذ
  String? takeoverPending;
  int takeoverSeason = 0;
  String? investor;
  /// شائعات الانتقالات: لاعبك ← النادي المهتم والأسابيع المتبقية
  final List<({int pid, String club, int weeks})> rumors = [];
  final Set<int> watch = {};
  LastMatch? lastMatch;
  final Map<int, List<String>> h2h = {}; // خصم → آخر نتائجك أمامه (W/D/L)

  // ───────── التقويم: تاريخ ويوم ووقت كل مباراة ─────────
  /// اليوم الحالي ضمن الأسبوع (0 = الاثنين). يتقدم بعد كل مباراة كأس، ويعود للاثنين بعد جولة الدوري
  int dayCursor = 0;

  /// المباراة القادمة للمستخدم عبر كل البطولات، مرتبة بالتاريخ
  NextMatch? get nextMatch {
    if (seasonOver || fired) return null;
    final pc = pendingCup;
    if (pc != null) {
      final t = pc.userTie(user.id)!;
      final slot = GameCalendar.cup(pc.key, pc.round, t.home, t.away);
      return NextMatch(
        comp: pc.name,
        round: pc.roundName,
        home: team(t.home),
        away: team(t.away),
        date: GameCalendar.dateOf(season, week, slot.day),
        time: slot.time,
        daysUntil: slot.day - dayCursor,
        cup: pc,
      );
    }
    final f = userFixture;
    if (f == null) return null;
    final slot = GameCalendar.league(f.home, f.away, week, season);
    return NextMatch(
      comp: leagueName,
      round: 'الجولة ${week + 1}',
      home: team(f.home),
      away: team(f.away),
      date: GameCalendar.dateOf(season, week, slot.day),
      time: slot.time,
      daysUntil: slot.day - dayCursor,
    );
  }

  String matchDay() => nextMatch == null ? '—' : GameCalendar.dayNames[nextMatch!.date.weekday - 1];
  String matchTime() => nextMatch?.time ?? '—';
  String matchDate() => nextMatch == null ? '—' : GameCalendar.fmt(nextMatch!.date);
  int daysUntilMatch() => nextMatch == null ? 0 : nextMatch!.daysUntil.clamp(0, 9).toInt();

  /// تاريخ اليوم داخل اللعبة
  DateTime get today => GameCalendar.dateOf(season, week.clamp(0, 60).toInt(), dayCursor);

  /// جدول مباريات المستخدم القادمة في كل البطولات (للعرض فقط)
  List<ScheduledMatch> upcomingSchedule() {
    final out = <ScheduledMatch>[];
    for (var w = week; w < rounds.length; w++) {
      for (final f in rounds[w]) {
        if (f.played || (f.home != user.id && f.away != user.id)) continue;
        final slot = GameCalendar.league(f.home, f.away, w, season);
        out.add(ScheduledMatch(
          comp: leagueName,
          key: 'league',
          round: 'الجولة ${w + 1}',
          date: GameCalendar.dateOf(season, w, slot.day),
          time: slot.time,
          home: team(f.home),
          away: team(f.away),
        ));
      }
    }
    for (final c in allCups) {
      if (c.done || c.alive.isEmpty) continue;
      final inIt = c.alive.contains(user.id) || c.byes.contains(user.id);
      if (!inIt) continue;
      for (var r = c.round; r < c.schedule.length; r++) {
        final w = c.schedule[r];
        if (w < week) continue;
        final t = r == c.round ? c.userTie(user.id) : null;
        int? hId = t?.home, aId = t?.away;
        if (t == null && c.kind == 2 && r < c.lpRounds && r < c.lpFx.length) {
          for (final p in c.lpFx[r]) {
            if (p[0] == user.id || p[1] == user.id) {
              hId = p[0];
              aId = p[1];
            }
          }
        }
        final slot = GameCalendar.cup(c.key, r, hId ?? user.id, aId ?? r);
        out.add(ScheduledMatch(
          comp: c.name,
          key: c.key,
          round: _roundLabel(c, r),
          date: GameCalendar.dateOf(season, w, slot.day),
          time: slot.time,
          home: hId == null ? null : team(hId),
          away: aId == null ? null : team(aId),
        ));
      }
    }
    out.sort((a, b) {
      final k = a.date.compareTo(b.date);
      return k != 0 ? k : a.time.compareTo(b.time);
    });
    return out;
  }

  String _roundLabel(Cup c, int r) {
    return c.roundNameAt(r);
  }

  /// آخر نتائج فريق في الدوري: W فوز، D تعادل، L خسارة
  List<String> formOf(Team t, [int n = 5]) {
    final out = <String>[];
    for (final r in rounds) {
      for (final f in r) {
        if (!f.played || (f.home != t.id && f.away != t.id)) continue;
        final mine = f.home == t.id ? f.hg! : f.ag!;
        final opp = f.home == t.id ? f.ag! : f.hg!;
        out.add(mine > opp ? 'W' : (mine < opp ? 'L' : 'D'));
      }
    }
    return out.length <= n ? out : out.sublist(out.length - n);
  }

  void _record(MatchSim s, String comp, int round, int oppId, [String label = '']) {
    final lm = LastMatch.fromSim(s, comp: comp, round: round, label: label, userHome: s.home.team == user);
    lastMatch = lm;
    final l = h2h.putIfAbsent(oppId, () => []);
    l.add(lm.result);
    if (l.length > 10) l.removeAt(0);
    final dv = s.derby;
    final mine = s.home.team == user ? s.home.goals : s.away.goals;
    final theirs = s.home.team == user ? s.away.goals : s.home.goals;
    _gainXp(mine > theirs ? 10 : (mine == theirs ? 4 : 1));
    if (s.home.team == user) user.pitch = max(20, user.pitch - (3 + (s.weather == 'rain' ? 3 : 0))).toDouble();
    if (dv.$1 > 0) {
      if (mine > theirs) {
        _morale(user, 2.0 * dv.$1);
        confidence = min(100, confidence + dv.$1);
        news.insert(0, '🔥 فوز في ${dv.$2}! الجماهير تحتفل ومعنويات اللاعبين في السماء');
      } else if (mine < theirs) {
        _morale(user, -2.0 * dv.$1);
        confidence = max(0, confidence - dv.$1);
        news.insert(0, '🔥 خسارة في ${dv.$2}: غضب الجماهير يضغط على الإدارة والمدرب');
      }
    }
  }
  /// حالة مزايا الكوينز (انظر coin_perks.dart)
  int scoutNetSeason = -1; // موسم تفعيل شبكة الكشافة العالمية
  final Map<int, int> rehabMark = {}; // لاعب ← رقم إصابته التي خضع لتأهيل مكثف فيها
  final Set<String> coinRushed = {}; // مشاريع سُرّعت بالكوينز (نوع+مستوى)
  final Set<int> medPaid = {}; // لاعبون دُفع فحصهم الطبي المسبق
  Map<String, dynamic>? lastDeal;
  int windowExtUntil = -1, windowExtSeason = -1, priorityUntil = -1, prioritySeason = -1;

  /// كوينز اللعبة: رصيد مشترك بين الألعاب (انظر Wallet)
  int get coins => Wallet.i.coins;
  set coins(int v) => Wallet.i.add(v - Wallet.i.coins);
  static const createPlayerCost = 100;
  // ───────── مهام الكشافة ─────────
  final List<Map<String, dynamic>> missions = []; // {c: البلد, e: أسبوع الانتهاء, w: المدة}
  final List<int> scoutFound = []; // ids اللاعبين المكتشفين (تبقى في السوق)
  final List<String> scoutLog = [];
  final List<String> oplog = [];
  void logOp(String m) {
    oplog.insert(0, 'الأسبوع ${week + 1} • $m');
    if (oplog.length > 120) oplog.removeLast();
  }

  /// مهام تحتاج قرار الرئيس — تُشتق من حالة المسيرة الفعلية فلا تتكرر ولا تضيع، وتختفي فور معالجتها
  List<GameTask> get tasks {
    final t = <GameTask>[];
    if (fired) return t;
    for (final o in offers) {
      t.add(GameTask(
        id: 'offer-${o.player.id}',
        title: 'عرض شراء ${o.player.name}',
        body: '${o.club} يعرض ${money1(o.amount)} (قيمته ${money1(o.player.value)})',
        reason: 'عرض وارد على لاعب في تشكيلتك',
        due: 'ينتهي بعد ${o.weeksLeft} جولات',
        urgent: o.weeksLeft <= 1,
        action: TaskAction.offers,
      ));
    }
    if (boardKind != null) {
      t.add(GameTask(
        id: 'board', title: 'طلب من مجلس الإدارة', body: 'ينتظر المجلس قرارك', reason: 'قرار إداري', due: 'الآن', urgent: true, action: TaskAction.board));
    }
    if (!seasonOver && rounds.length - week <= 8 && expiring.isNotEmpty) {
      t.add(GameTask(
        id: 'contracts',
        title: '${expiring.length} عقود تنتهي هذا الموسم',
        body: expiring.take(3).map((p) => p.name).join('، '),
        reason: 'سيغادرون مجاناً إن لم تجدّد',
        due: 'قبل نهاية الموسم',
        urgent: false,
        action: TaskAction.contracts,
      ));
    }
    for (final o in jobOffers) {
      t.add(GameTask(
        id: 'job-${o.club}',
        title: 'عرض تدريب من ${o.club}',
        body: o.reason,
        reason: 'عقد ${o.years} مواسم • الهدف: المركز ${o.objective}',
        due: seasonOver ? 'قبل الموسم القادم' : 'ينتهي بعد ${o.ttl} أسابيع',
        urgent: false,
        action: TaskAction.job,
      ));
    }
    final inj = user.squad.where((p) => p.injuredWeeks > 0).toList();
    if (inj.isNotEmpty) {
      t.add(GameTask(
        id: 'injuries',
        title: '${inj.length} إصابات في الفريق',
        body: inj.take(3).map((p) => '${p.name} (${p.injuredWeeks} أسابيع)').join('، '),
        reason: 'تؤثر على التشكيلة الأساسية',
        due: 'قبل المباراة',
        urgent: false,
        action: TaskAction.injuries,
      ));
    }
    if (seasonOver) {
      t.add(GameTask(id: 'season', title: 'انتهى الموسم', body: 'ابدأ موسماً جديداً', reason: 'نهاية الموسم', due: 'الآن', urgent: true, action: TaskAction.match));
    } else if (user.lineup.length < 11) {
      t.add(GameTask(id: 'lineup', title: 'التشكيلة غير مكتملة', body: 'اختر 11 لاعباً قبل المباراة', reason: 'لا يمكن لعب مباراة بأقل من 11', due: 'قبل المباراة', urgent: true, action: TaskAction.injuries));
    }
    return t;
  }

  String? celebration;
  /// لقطة إحصاءات الفريق لحظة التتويج (قبل تصفير الموسم)
  Map<String, int>? celebStats;
  final Map<String, Map<String, int>> titleStats = {}; // إحصاءات كل لقب: 'البطولة|الموسم'
  void _snapCeleb(String comp) {
    celebStats = {
      's': season,
      'pts': user.points,
      'w': user.won,
      'd': user.drawn,
      'l': user.lost,
      'gf': user.gf,
      'ga': user.ga,
      'pl': user.played,
      'top': user.squad.fold<int>(0, (a, p) => p.goals > a ? p.goals : a),
    };
    final best = user.squad.fold<Player?>(null, (a, p) => a == null || p.goals > a.goals ? p : a);
    titleStats['$comp|$season'] = {...celebStats!, 'pid': best?.id ?? -1};
    titleScorers['$comp|$season'] = best?.name ?? '';
  }
  final Map<String, String> titleScorers = {};
  void toggleWatch(Player p) {
    if (!watch.remove(p.id)) watch.add(p.id);
    notifyListeners();
    save();
  }

  /// آخر نتائج النادي (من جدول المباريات الفعلي)
  List<(Fixture, bool)> recentResults([int n = 3]) {
    final out = <(Fixture, bool)>[];
    for (final r in rounds) {
      for (final f in r) {
        if (f.played && (f.home == user.id || f.away == user.id)) out.add((f, f.home == user.id));
      }
    }
    return out.length <= n ? out : out.sublist(out.length - n);
  }

  final List<Player> loanedOut = [];
  final Map<int, double> _reserve = {};
  /// قفل التفاوض بعد انسحاب البائع/اللاعب (معرّف اللاعب ← زمن مطلق season*100+week) وغضب النادي من عرض مهين
  final Map<int, int> negoLockMap = {};
  final Map<String, int> clubAngerMap = {};
  final List<Map<String, dynamic>> instalments = []; // دفعات صفقات مؤجلة: {n اللاعب، a قيمة الدفعة، w أسابيع متبقية}
  Cup? domestic, continental, europa, conference, superCup, cwc, ic, euroSuper;
  int userSlotsEl = 0, userSlotsCo = 0;
  List<Cup> get allCups => [for (final c in [domestic, continental, europa, conference, superCup, euroSuper, ic, cwc]) if (c != null) c];
  Cup? activeCup;
  final Map<int, Team> foreign = {};
  /// تصنيف Elo للأندية (الترتيب العالمي) بالاسم؛ يبدأ من قوة الفريق ويتغير بالنتائج
  final Map<String, double> elo = {};
  double eloOf(Team t) => elo[t.name] ?? 1500 + (t.strength - 65) * 18;

  /// نقاط تصنيف الأندية: تراكمية من الصفر، تزيد فقط بنتائج مباريات حقيقية (فوز 3، تعادل 1) × وزن البطولة
  final Map<String, double> clubPts = {};
  final List<String> ligLog = []; // سجل التصفيات النهائية (الدوريات اللاتينية)
  /// ترتيب الأندية العالمي في بداية الموسم (لسهم الصعود والهبوط)
  final Map<String, int> clubRkBase = {};
  void _award(String h, String a, int hg, int ag, double w) {
    double s(int x, int y) => x > y ? 3.0 : (x == y ? 1.0 : 0.0);
    clubPts[h] = (clubPts[h] ?? 0) + s(hg, ag) * w;
    clubPts[a] = (clubPts[a] ?? 0) + s(ag, hg) * w;
  }

  double _cupW(Cup c) => switch (c.key) { 'dom' || 'sup' => 1.0, 'ic' || 'cwc' => 2.0, _ => 1.5 };

  void _eloUpdate(Team h, Team a, int hg, int ag) {
    final eh = eloOf(h), ea = eloOf(a);
    final exp = 1 / (1 + pow(10, (ea - (eh + 50)) / 400));
    final res = hg > ag ? 1.0 : (hg == ag ? 0.5 : 0.0);
    final k = 22.0 * (1 + (hg - ag).abs().clamp(0, 4) * 0.25);
    elo[h.name] = eh + k * (res - exp);
    elo[a.name] = ea - k * (res - exp);
  }

  /// كل الأندية المعروفة مرتبة عالمياً
  /// نادٍ حقيقي فعلي (ليس «نادٍ ضيف» ولا اسماً مولَّداً من قوائم الأندية الوهمية)
  bool isRealClub(Team t) {
    if (t.name.startsWith('نادٍ ضيف')) return false;
    if (foreignClubNames.contains(t.name)) return false;
    if (const ['سبارتا الشمال', 'فيورينتينا الهضاب', 'أنتويرب الميناء'].contains(t.name)) return false;
    return true;
  }

  List<Team> get worldRanking {
    final all = {for (final t in [...teams, ...upper, ...lower, ...foreign.values].where(isRealClub)) t.name: t}.values.toList();
    all.sort((a, b) => eloOf(b).compareTo(eloOf(a)));
    return all;
  }

  bool realWorld = false; // أندية قارية حقيقية
  int userSlots = 3;
  final List<String> honours = [];
  final Map<String, int> staff = {'coach': 0, 'scout': 0, 'doctor': 0, 'analyst': 0, 'marketing': 0, 'director': 0};
  int? boardKind; // اجتماع إدارة معلّق
  bool boardPledge = false; // تعهّد للإدارة بإنهاء الدوري ضمن الثلاثة الأوائل
  List<int> lastXI = [];
  double fans = 50;
  final List<double> standMult = [1.0, 1.0, 1.0, 1.0]; // مضاعف سعر كل مدرج نسبةً للسعر المرجعي
  double seasonMult = 1.0; // مضاعف سعر بطاقات الموسم
  bool dynPricing = true; // تسعير ديناميكي حسب الطلب
  /// السعة الحقيقية للنادي عند المستوى 1، وكل مستوى توسعة يضيف 14%
  int capacityAt(int level) => (stadiumBaseCapacity(user.name, user.reputation) * (1 + 0.14 * (level - 1)) / 100).round() * 100;
  /// حضور مباراة فريق آخر على أرضه: سعة ملعبه الحقيقية × نسبة امتلاء تتبع سمعة الفريقين وتتفاوت من مباراة لأخرى
  int attendanceOf(Team home, Team away) {
    final cap = stadiumBaseCapacity(home.name, home.reputation) * (1 + 0.14 * (home.stadium - 1));
    final h = ((home.id * 73856093) ^ (away.id * 19349663) ^ (week * 83492791)) & 0xFFFF;
    final jitter = (h / 0xFFFF - 0.5) * 0.12;
    final fill = (0.60 + 0.06 * home.reputation + 0.025 * (away.reputation - 3) + jitter).clamp(0.5, 0.99);
    return (cap * fill / 10).round() * 10;
  }

  /// حجم النادي التجاري: الأندية الكبرى بملاعب كبيرة تجني بثاً ورعاية أكثر (0.85 - 2.0)
  double get clubStature => sqrt(stadiumBaseCapacity(user.name, user.reputation) / 30000).clamp(0.85, 2.0).toDouble();

  int get stadiumCapacity => (capacityAt(user.stadium) * (stadiumBuilding ? 0.85 : 1.0)).round();
  final List<Project> projects = [];
  final List<Campaign> campaigns = [];
  final List<double> fanHist = []; // شعبية النادي في نهاية كل موسم
  int difficulty = 1; // 0 سهل، 1 عادي، 2 صعب
  bool introSeen = false;
  /// ختم زمني لكل خبر (تاريخ اللعبة|الساعة) ليُجمَّع في صندوق الرسائل
  final Map<String, String> newsStamp = {};
  final Set<String> readMsgs = {};
  /// إحصاءات كل بطولة على حدة: مفتاح البطولة ← معرّف اللاعب ← [أهداف، صناعة]
  final Map<String, Map<int, List<int>>> compStats = {};
  final Map<int, List<String>> compNames = {}; // معرّف اللاعب ← [الاسم، النادي]

  MatchSim _newSim(Team h, Team a, String key, {bool userHome = false, bool userAway = false}) {
    final s = MatchSim(h, a, userHome: userHome, userAway: userAway, random: rng);
    s.onGoal = (sh, asst, tm) {
      final m = compStats.putIfAbsent(key, () => {});
      m.putIfAbsent(sh.id, () => [0, 0])[0]++;
      compNames[sh.id] = [sh.name, tm.name];
      if (asst != null) {
        m.putIfAbsent(asst.id, () => [0, 0])[1]++;
        compNames[asst.id] = [asst.name, tm.name];
      }
    };
    return s;
  }

  JobOffer? renewal; // عرض تجديد العقد من إدارة ناديك
  int renewDecidedSeason = -1;
  final List<JobOffer> jobOffers = []; // عروض تدريب من أندية أخرى
  String? pendingJob; // نادٍ ينتقل إليه المدرب مع بداية الموسم
  int? pendingAbroad; // معرّف دوري الوجهة إن كان الانتقال إلى دولة أخرى
  double mgrRep = 50; // سمعة المدرب
  int mgrEnd = 0; // آخر موسم في عقد المدرب (0 = غير محدد)
  bool resigned = false;
  bool jobsGen = false;
  final List<int> attHist = []; // حضور آخر المباريات على أرضك
  int campaignWeek = -99;
  String? runCampaign() {
    if (week - campaignWeek < 4) return 'الحملة التالية بعد ${4 - (week - campaignWeek)} جولات';
    if (user.budget < 1.0) return 'الميزانية لا تكفي (1.0M)';
    user.budget -= 1.0;
    fin.add('staff', 1.0);
    fans = min(100, fans + 3);
    campaignWeek = week;
    news.insert(0, '📣 أطلقت حملة تسويقية: شعبية النادي +3');
    unawaited(save());
    notifyListeners();
    return null;
  }
  @override
  void notifyListeners() {
    if (news.isNotEmpty && rounds.isNotEmpty) {
      final d = today;
      final n = DateTime.now();
      final stamp = '${d.year}-${d.month}-${d.day}|${n.hour.toString().padLeft(2, '0')}:${n.minute.toString().padLeft(2, '0')}';
      for (final x in news.take(12)) {
        newsStamp.putIfAbsent(x, () => stamp);
      }
      if (newsStamp.length > 150) {
        final keep = news.take(60).toSet();
        newsStamp.removeWhere((k, _) => !keep.contains(k));
      }
    }
    super.notifyListeners();
  }
  bool indTrain = false; // تدريب فردي للمواهب الشابة
  void setIndTrain(bool v) { indTrain = v; notifyListeners(); unawaited(save()); }
  final List<Map<String, dynamic>> history = [];
  /// قاعة الشهرة: كل لاعب لعب لناديك → {n: الاسم، p: المركز، a: المباريات، g: الأهداف، s: التمريرات الحاسمة، f: أول موسم، l: آخر موسم}
  final Map<int, Map<String, dynamic>> legends = {};

  /// نقاط الأسطورة: الحضور والأهداف والصناعة بأوزان (الحارس والمدافع أقل تهديفاً فتُعوَّض بالحضور)
  static num legendScore(Map<String, dynamic> e) => (e['a'] as int) + 4 * (e['g'] as int) + 2 * (e['s'] as int);

  /// أساطير النادي مرتبة: يلزم 40 مباراة على الأقل أو 100 نقطة
  List<Map<String, dynamic>> get hallOfFame {
    final l = [
      for (final e in legends.entries)
        if ((e.value['a'] as int) >= 40 || legendScore(e.value) >= 100) {...e.value, 'id': e.key, 'sc': legendScore(e.value)}
    ]..sort((a, b) => (b['sc'] as num).compareTo(a['sc'] as num));
    return l.take(12).toList();
  }

  /// يحدّث أرقام لاعبي ناديك من سجلهم (المواسم السابقة) + الموسم الجاري
  void _updateLegends() {
    for (final p in user.squad) {
      var a = p.apps, gl = p.goals, s = p.assists;
      var first = season, last = season;
      var any = p.apps > 0;
      for (final c in p.career) {
        if (c['t'] != user.name) continue;
        a += (c['a'] as num).toInt();
        gl += (c['g'] as num).toInt();
        s += (c['as'] as num).toInt();
        final cs = (c['s'] as num).toInt();
        if (cs < first) first = cs;
        if (cs > last) last = cs;
        any = true;
      }
      if (!any) continue;
      legends[p.id] = {'n': p.name, 'p': p.pos.index, 'a': a, 'g': gl, 's': s, 'f': first, 'l': last};
    }
  }
  String bigWin = '', bigLoss = '';
  int bigWinD = 0, bigLossD = 0;
  int pressWeek = -1;
  final List<SponsorDeal> deals = [];
  final Map<String, String> _renewBrand = {}; // راعٍ راضٍ سيقدم عرض تجديد في الموسم القادم
  Map<String, List<SponsorOffer>> sponsorOffers = {};
  int ffpBreaches = 0;
  bool transferBan = false;
  final Map<String, double> sellOns = {}; // معرّف اللاعب -> نسبة من بيعه لاحقاً تعود لنادي المستخدم
  int pointsPenaltyNext = 0;
  final Map<int, double> _renewRes = {};

  Set<Player> _suspBefore = {};
  Set<Player> _injBefore = {};

  GameState.fromData(List<Team> t, int userId, this.leagueName, {Pyramid? pyramid}) {
    teams = t;
    if (pyramid != null) {
      div = pyramid.div;
      upper = pyramid.upper;
      upperName = pyramid.upperName;
      lower = pyramid.lower;
      lowerName = pyramid.lowerName;
      country = pyramid.country;
      leagueId = pyramid.leagueId;
      if (pyramid.world.isNotEmpty) {
        realWorld = true;
        userSlots = pyramid.userSlots;
        userSlotsEl = pyramid.userSlotsEl;
        userSlotsCo = pyramid.userSlotsCo;
        void reg(List<Team> l, int base) {
          for (var i = 0; i < l.length; i++) {
            l[i].id = base + i;
            foreign[base + i] = l[i];
          }
        }

        reg(pyramid.world, 1000);
        reg(pyramid.worldEl, 1100);
        reg(pyramid.worldCo, 1200);
      }
    }
    user = teams.firstWhere((x) => x.id == userId);
    _wireFin();
    coefBook.reset();
    _buildFixtures();
    _setupCups(null);
    _setupWorldCups();
    fans = 20.0 + user.reputation * 12;
    _genSponsorOffers();
    _seedFreeAgents();
    market = _scoutedMarket();
    _setObjective();
    snapBoardGoals();
    news.add('مرحباً بك مدرباً لنادي ${user.name} في $leagueName. هدف الإدارة: المركز $objective أو أفضل.');
  }

  GameState.fromJson(Map<String, dynamic> j) {
    teams = [
      for (final t in j['teams'] as List) Team.fromJson(t as Map<String, dynamic>)
    ];
    user = teams.firstWhere((t) => t.id == j['user']);
    div = (j['div'] as int?) ?? 1;
    upperName = (j['upN'] as String?) ?? '';
    lowerName = (j['loN'] as String?) ?? '';
    upper = [for (final t in (j['upper'] as List?) ?? const []) Team.fromJson(t as Map<String, dynamic>)];
    lower = [for (final t in (j['lower'] as List?) ?? const []) Team.fromJson(t as Map<String, dynamic>)];
    season = j['season'] as int;
    week = j['week'] as int;
    objective = j['objective'] as int;
    scoutNetSeason = (j['snt'] as int?) ?? -1;
    rehabMark
      ..clear()
      ..addAll({for (final e in ((j['rhb'] as Map?) ?? const {}).entries) int.parse(e.key as String): e.value as int});
    coinRushed
      ..clear()
      ..addAll(((j['crs'] as List?) ?? const []).cast<String>());
    medPaid
      ..clear()
      ..addAll(((j['mdp'] as List?) ?? const []).cast<int>());
    lastDeal = j['ldl'] == null ? null : Map<String, dynamic>.from(j['ldl'] as Map);
    windowExtUntil = (j['wxu'] as int?) ?? -1;
    windowExtSeason = (j['wxs'] as int?) ?? -1;
    priorityUntil = (j['pru'] as int?) ?? -1;
    for (final e in ((j['nlk'] as Map?) ?? const {}).entries) {
      negoLockMap[int.parse(e.key.toString())] = (e.value as num).toInt();
    }
    instalments
      ..clear()
      ..addAll(((j['ins'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)));
    for (final e in ((j['cng'] as Map?) ?? const {}).entries) {
      clubAngerMap[e.key.toString()] = (e.value as num).toInt();
    }
    prioritySeason = (j['prs'] as int?) ?? -1;
    youthApps0.clear();
    ((j['ya0'] as Map<String, dynamic>?) ?? {}).forEach((k, v) => youthApps0[int.parse(k)] = v as int);
    leagueName = (j['league'] as String?) ?? leagueName;
    if (j['fin'] != null) fin = Finance.fromJson(j['fin'] as Map<String, dynamic>);
    _wireFin();
    confidence = (j['conf'] as num).toDouble();
    training = migrateTraining(j['training'] as String);
    trainIntensity = (j['tint'] as int?) ?? 1;
    indTrain = (j['itr'] as bool?) ?? false;
    attHist.addAll(((j['ah'] as List?) ?? const []).cast<int>());
    campaignWeek = (j['cw'] as int?) ?? -99;
    fired = j['fired'] as bool;
    for (final x in (j['jobs'] as List?) ?? const []) {
      jobOffers.add(JobOffer.fromJson(x as Map<String, dynamic>));
    }
    pendingJob = j['pj'] as String?;
    pendingAbroad = j['pab'] as int?;
    for (final e in ((j['cs'] as Map?) ?? const {}).entries) {
      compStats[e.key as String] = {
        for (final x in (e.value as Map).entries) int.parse(x.key as String): [for (final n in x.value as List) n as int]
      };
    }
    for (final e in ((j['cnm'] as Map?) ?? const {}).entries) {
      compNames[int.parse(e.key as String)] = [for (final n in e.value as List) n as String];
    }
    mgrRep = ((j['mr'] as num?) ?? 50).toDouble();
    mgrEnd = (j['me'] as int?) ?? 0;
    renewDecidedSeason = (j['rds'] as int?) ?? -1;
    renewal = j['rn'] == null ? null : JobOffer.fromJson(Map<String, dynamic>.from(j['rn'] as Map));
    resigned = (j['rs'] as bool?) ?? false;
    jobsGen = (j['jg'] as bool?) ?? false;
    seasonOver = j['over'] as bool;
    news.addAll((j['news'] as List).cast<String>());
    newsStamp.addAll(((j['nst'] as Map?) ?? const {}).cast<String, String>());
    roundResults.addAll((j['results'] as List).cast<String>());
    market = [
      for (final p in j['market'] as List) Player.fromJson(p as Map<String, dynamic>)
    ];
    for (final x in (j['wl'] as List?) ?? const []) {
      wLeagues.add(WorldLeague.fromJson(Map<String, dynamic>.from(jsonDecode(jsonEncode(x)) as Map)));
    }
    ((j['clh'] as Map?) ?? const {}).forEach((k, v) => clubHonours[k as String] = (v as List).cast<String>());
    ((j['wcp'] as List?) ?? const []).forEach((x) {
      final c = WorldCup.fromJson(Map<String, dynamic>.from(jsonDecode(jsonEncode(x)) as Map));
      wCups[c.lid] = c;
    });
    ((j['wch'] as Map?) ?? const {}).forEach((k, v) => worldChamps[k as String] = v as String);
    ((j['wmv'] as Map?) ?? const {}).forEach((k, v) => worldMoves[k as String] = (v as List).cast<String>());
    worldFeed.addAll(((j['wf'] as List?) ?? const []).cast<String>());
    for (final e in ((j['tst'] as Map?) ?? const {}).entries) {
      titleStats['${e.key}'] = {for (final x in (e.value as Map).entries) '${x.key}': (x.value as num).toInt()};
    }
    natJob = j['nj'] as String?;
    natObjective = (j['nob'] as int?) ?? 0;
    for (final x in ((j['nof'] as List?) ?? const [])) {
      natOffers.add(JobOffer.fromJson(Map<String, dynamic>.from(x as Map)));
    }
    natCall = ((j['ncl'] as List?) ?? const []).cast<int>().toList();
    for (final r in ((j['njl'] as List?) ?? const [])) {
      natJobLog.add(List<dynamic>.from(r as List));
    }
    for (final e in ((j['tsc'] as Map?) ?? const {}).entries) {
      titleScorers['${e.key}'] = '${e.value}';
    }
    pendingAwards = [for (final a in (j['pa'] as List?) ?? const []) Map<String, dynamic>.from(jsonDecode(jsonEncode(a)) as Map)];
    ceremony = j['cer'] == null ? null : Map<String, dynamic>.from(jsonDecode(jsonEncode(j['cer'])) as Map);
    freeAgents = [for (final p in (j['fa'] as List?) ?? const []) Player.fromJson(p as Map<String, dynamic>)];
    rounds = [
      for (final r in j['rounds'] as List)
        [
          for (final f in r as List)
            Fixture(f[0] as int, f[1] as int)
              ..hg = f[2] as int?
              ..ag = f[3] as int?
        ]
    ];
    friendliesLeft = (j['fl'] as int?) ?? 3;
    intlDone = (j['ib'] as int?) ?? 0;
    valUpdPlayed = (j['vup'] as int?) ?? 0;
    valUpdLabel = (j['vul'] as String?) ?? 'بداية الموسم';
    takeoverPending = j['tkp'] as String?;
    takeoverSeason = (j['tks'] as int?) ?? 0;
    investor = j['inv'] as String?;
    for (final r in (j['rmr'] as List?) ?? const []) {
      rumors.add((pid: r[0] as int, club: r[1] as String, weeks: r[2] as int));
    }
    for (final o in (j['offers'] as List?) ?? const []) {
      final hit = user.squad.where((p) => p.id == o['pid']);
      if (hit.isNotEmpty) {
        offers.add(Offer(hit.first, o['club'] as String, (o['amt'] as num).toDouble(), o['w'] as int));
      }
    }
    for (final p in (j['loanedOut'] as List?) ?? const []) {
      loanedOut.add(Player.fromJson(p as Map<String, dynamic>));
    }
    realWorld = (j['rw'] as bool?) ?? false;
    for (final e in ((j['elo'] as Map?) ?? const {}).entries) {
      elo[e.key as String] = (e.value as num).toDouble();
    }
    country = (j['ctry'] as String?) ?? '';
    leagueId = (j['lid'] as int?) ?? 0;
    userSlots = (j['uslots'] as int?) ?? 3;
    userSlotsEl = (j['uel'] as int?) ?? 0;
    userSlotsCo = (j['uco'] as int?) ?? 0;
    for (final t in (j['foreign'] as List?) ?? const []) {
      final tm = Team.fromJson(t as Map<String, dynamic>);
      foreign[tm.id] = tm;
    }
    honours.addAll(((j['honours'] as List?) ?? const []).cast<String>());
    oplog.addAll(((j['oplog'] as List?) ?? const []).cast<String>());
    watch.addAll(((j['watch'] as List?) ?? const []).cast<int>());
    dayCursor = (j['dc'] as int?) ?? 0;
    if (j['lm'] != null) {
      try {
        lastMatch = LastMatch.fromJson(Map<String, dynamic>.from(j['lm'] as Map));
      } catch (_) {}
    }
    for (final e in ((j['h2h'] as Map?) ?? const {}).entries) {
      h2h[int.parse(e.key as String)] = (e.value as List).cast<String>();
    }
    for (final m in (j['missions'] as List?) ?? const []) {
      missions.add(Map<String, dynamic>.from(m as Map));
    }
    scoutFound.addAll(((j['sfound'] as List?) ?? const []).cast<int>());
    scoutLog.addAll(((j['slog'] as List?) ?? const []).cast<String>());
    final st = j['staff'] as Map<String, dynamic>?;
    if (st != null) st.forEach((k, v) => staff[k] = v as int);
    boardKind = j['bk'] as int?;
    boardPledge = (j['bp'] as bool?) ?? false;
    lastXI = [for (final x in (j['lxi'] as List?) ?? const []) x as int];
    fans = (j['fans'] as num?)?.toDouble() ?? (20.0 + user.reputation * 12);
    final tl = (j['tl'] as int?) ?? 1;
    final sm = (j['sm'] as List?)?.map((e) => (e as num).toDouble()).toList();
    for (var i = 0; i < 4; i++) {
      standMult[i] = sm != null && sm.length == 4 ? sm[i] : const [0.8, 1.0, 1.25][tl.clamp(0, 2)];
    }
    seasonMult = (j['xm'] as num?)?.toDouble() ?? 1.0;
    dynPricing = (j['dp'] as bool?) ?? true;
    difficulty = (j['diff'] as int?) ?? 1;
    introSeen = (j['intro'] as bool?) ?? true;
    for (final h in (j['history'] as List?) ?? const []) {
      history.add(Map<String, dynamic>.from(h as Map));
    }
    mgrXp = (j['mxp'] as int?) ?? 0;
    for (final e in ((j['lg'] as Map?) ?? const {}).entries) {
      final id = int.tryParse('${e.key}');
      if (id != null) legends[id] = Map<String, dynamic>.from(e.value as Map);
    }
    bigWin = (j['bigWin'] as String?) ?? '';
    bigLoss = (j['bigLoss'] as String?) ?? '';
    bigWinD = (j['bigWinD'] as int?) ?? 0;
    bigLossD = (j['bigLossD'] as int?) ?? 0;
    pressWeek = (j['pressWeek'] as int?) ?? -1;
    for (final d in (j['deals'] as List?) ?? const []) {
      deals.add(SponsorDeal.fromJson(Map<String, dynamic>.from(d as Map)));
    }
    final so = j['sOffers'] as Map?;
    if (so != null) {
      sponsorOffers = {
        for (final e in so.entries)
          e.key as String: [
            for (final o in e.value as List) SponsorOffer.fromJson(Map<String, dynamic>.from(o as Map))
          ]
      };
    } else {
      _genSponsorOffers();
    }
    final nj = j['nat'] as Map<String, dynamic>?;
    if (nj != null) {
      for (final e in (nj['pts'] as Map).entries) {
        nat.pts[e.key as String] = (e.value as num).toDouble();
      }
      for (final e in ((nj['start'] as Map?) ?? const {}).entries) {
        nat.start[e.key as String] = (e.value as num).toDouble();
      }
      for (final e in ((nj['cur'] as Map?) ?? const {}).entries) {
        nat.cur[e.key as String] = [for (final x in e.value as List) (x as num).toDouble()];
      }
      for (final e in ((nj['past'] as Map?) ?? const {}).entries) {
        nat.past[e.key as String] = [for (final x in e.value as List) (x as num).toDouble()];
      }
      for (final e in ((nj['qp'] as Map?) ?? const {}).entries) {
        nat.qp[e.key as String] = e.value as int;
      }
      for (final e in ((nj['qgd'] as Map?) ?? const {}).entries) {
        nat.qgd[e.key as String] = e.value as int;
      }
      for (final e in ((nj['qg'] as Map?) ?? const {}).entries) {
        nat.qg[e.key as String] = [for (final g in e.value as List) (g as List).cast<String>()];
      }
      nat.qSeason = (nj['qs'] as int?) ?? 0;
      nat.qRound = (nj['qr'] as int?) ?? 0;
      nat.winDone.addAll(((nj['wd'] as List?) ?? const []).cast<int>());
      for (final e in ((nj['pub'] as Map?) ?? const {}).entries) {
        nat.pub[e.key as String] = (e.value as num).toDouble();
      }
      for (final e in ((nj['prk'] as Map?) ?? const {}).entries) {
        nat.prevRk[e.key as String] = e.value as int;
      }
      nat.pubDate = (nj['pd'] as String?) ?? '';
      nat.pendRel = (nj['pr'] as bool?) ?? false;
      for (final l in (nj['log'] as List?) ?? const []) {
        nat.log.add(List<dynamic>.from(l as List));
      }
      for (final h in (nj['hist'] as List?) ?? const []) {
        nat.history.add(NatTour.fromJson(h as Map<String, dynamic>));
      }
    }
    coefBook.load(j['coef'] as Map<String, dynamic>?);
    ligLog
      ..clear()
      ..addAll(((j['lig'] as List?) ?? const []).cast<String>());
    for (final e in ((j['cp'] as Map?) ?? const {}).entries) {
      clubPts[e.key as String] = (e.value as num).toDouble();
    }
    for (final e in ((j['crk'] as Map?) ?? const {}).entries) {
      clubRkBase[e.key as String] = (e.value as num).toInt();
    }
    for (final e in ((j['cc'] as Map?) ?? const {}).entries) {
      contChamps[e.key as String] = e.value as String;
    }
    for (final h in (j['ch'] as List?) ?? const []) {
      cupHist.add(Map<String, dynamic>.from(h as Map));
    }
    ffpBreaches = (j['ffpB'] as int?) ?? 0;
    transferBan = (j['ban'] as bool?) ?? false;
    for (final x in (j['cmp'] as List?) ?? const []) {
      campaigns.add(Campaign.fromJson(Map<String, dynamic>.from(x as Map)));
    }
    fanHist.addAll(((j['fh'] as List?) ?? const []).map((e) => (e as num).toDouble()));
    for (final x in (j['prj'] as List?) ?? const []) {
      projects.add(Project.fromJson(Map<String, dynamic>.from(x as Map)));
    }
    ((j['so'] as Map?) ?? const {}).forEach((k, v) => sellOns[k as String] = (v as num).toDouble());
    pointsPenaltyNext = (j['ppn'] as int?) ?? 0;
    final cj = j['cups'] as Map<String, dynamic>?;
    if (cj != null) {
      domestic = Cup.fromJson(cj['dom'] as Map<String, dynamic>);
      continental = Cup.fromJson(cj['con'] as Map<String, dynamic>);
      if (cj['eur'] != null) europa = Cup.fromJson(cj['eur'] as Map<String, dynamic>);
      if (cj['uecl'] != null) conference = Cup.fromJson(cj['uecl'] as Map<String, dynamic>);
      if (cj['sup'] != null) superCup = Cup.fromJson(cj['sup'] as Map<String, dynamic>);
      if (cj['esup'] != null) euroSuper = Cup.fromJson(cj['esup'] as Map<String, dynamic>);
      if (cj['cwc'] != null) cwc = Cup.fromJson(cj['cwc'] as Map<String, dynamic>);
      if (cj['ic'] != null) ic = Cup.fromJson(cj['ic'] as Map<String, dynamic>);
    } else {
      _setupCups(null);
      _advanceCups();
    }
    var maxId = 0;
    for (final t in [...teams, ...foreign.values]) {
      for (final p in t.squad) {
        maxId = max(maxId, p.id);
      }
    }
    for (final p in market) {
      maxId = max(maxId, p.id);
    }
    pidCounter = max(pidCounter, maxId);
    _fillInfoAll();
  }

  /// يكمّل معلومات اللاعبين الناقصة في الحفظ القديم (القدم والمركز الدقيق وجنسية لاعبي دوريك)
  void _fillInfoAll() {
    for (final t in [...teams, ...upper, ...lower]) {
      for (final p in t.squad) {
        fillPlayerInfo(p, country: country);
      }
    }
    for (final t in foreign.values) {
      for (final p in t.squad) {
        fillPlayerInfo(p);
      }
    }
    for (final p in [...freeAgents, ...market]) {
      fillPlayerInfo(p);
    }
    dedupePlayers();
    _identityDeduped = true;
    dedupeByIdentity();
    if (user.squad.any((p) => p.pub == null)) publishAllValues(valUpdLabel);
    _valuesPublished = true;
    market.removeWhere((m) => user.squad.any((p) => p.id == m.id));
  }

  /// النادي الحالي للاعب أينما كان في العالم (للعرض في بطاقة اللاعب)
  String? clubOfPlayer(Player p) {
    if (user.squad.contains(p)) return user.name;
    if (p.club != null && p.club!.isNotEmpty) return p.club;
    for (final t in [...teams, ...upper, ...lower]) {
      if (t.squad.contains(p)) return t.name;
    }
    for (final ts in wTeams.values) {
      for (final t in ts.values) {
        if (t.squad.contains(p)) return t.name;
      }
    }
    return null;
  }

  Team team(int id) => id >= 1000 ? foreign[id]! : teams[id];

  // ───────── الحفظ ─────────
  Map<String, dynamic> toJson() => {
        'v': 2,
        'user': user.id,
        'season': season,
        'week': week,
        'objective': objective,
        'snt': scoutNetSeason,
        'rhb': {for (final e in rehabMark.entries) '${e.key}': e.value},
        'crs': coinRushed.toList(),
        'mdp': medPaid.toList(),
        'ldl': lastDeal,
        'wxu': windowExtUntil,
        'wxs': windowExtSeason,
        'pru': priorityUntil,
        'nlk': {for (final e in negoLockMap.entries) '${e.key}': e.value},
        'cng': clubAngerMap,
        'ins': instalments,
        'prs': prioritySeason,
        'ya0': {for (final e in youthApps0.entries) '${e.key}': e.value},
        'league': leagueName,
        'fin': fin.toJson(),
        'offers': [for (final o in offers) o.toJson()],
        if (friendliesLeft != 3) 'fl': friendliesLeft,
        if (intlDone != 0) 'ib': intlDone,
        'vup': valUpdPlayed,
        'vul': valUpdLabel,
        if (takeoverPending != null) 'tkp': takeoverPending,
        if (takeoverSeason != 0) 'tks': takeoverSeason,
        if (investor != null) 'inv': investor,
        if (rumors.isNotEmpty) 'rmr': [for (final r in rumors) [r.pid, r.club, r.weeks]],
        'foreign': [for (final t in foreign.values) t.toJson()],
        'rw': realWorld,
        'elo': elo,
        'ctry': country,
        'lid': leagueId,
        'uslots': userSlots,
        'uel': userSlotsEl,
        'uco': userSlotsCo,
        'honours': honours,
        'oplog': oplog,
        'watch': watch.toList(),
        'coins': coins,
        'dc': dayCursor,
        'lm': lastMatch?.toJson(),
        'h2h': {for (final e in h2h.entries) '${e.key}': e.value},
        'missions': missions,
        'sfound': scoutFound,
        'slog': scoutLog,
        'staff': staff,
        'bk': boardKind,
        'div': div,
        'upN': upperName,
        'loN': lowerName,
        'upper': [for (final t in upper) t.toJson()],
        'lower': [for (final t in lower) t.toJson()],
        'bp': boardPledge,
        'lxi': lastXI,
        'fans': fans,
        'tl': ticketLevel,
        'sm': standMult,
        'xm': seasonMult,
        'dp': dynPricing,
        'diff': difficulty,
        'intro': introSeen,
        'history': history,
        if (mgrXp > 0) 'mxp': mgrXp,
        if (legends.isNotEmpty) 'lg': {for (final e in legends.entries) '${e.key}': e.value},
        'bigWin': bigWin,
        'bigLoss': bigLoss,
        'bigWinD': bigWinD,
        'bigLossD': bigLossD,
        'pressWeek': pressWeek,
        'deals': [for (final d in deals) d.toJson()],
        'sOffers': {
          for (final e in sponsorOffers.entries) e.key: [for (final o in e.value) o.toJson()]
        },
        'ffpB': ffpBreaches,
        'ban': transferBan,
        'prj': [for (final p in projects) p.toJson()],
        'cmp': [for (final c in campaigns) c.toJson()],
        'fh': fanHist,
        'so': sellOns,
        'ppn': pointsPenaltyNext,
        'cups': {'dom': domestic!.toJson(), 'con': continental!.toJson(), 'eur': europa?.toJson(), 'uecl': conference?.toJson(), 'sup': superCup?.toJson(), 'esup': euroSuper?.toJson(), 'cwc': cwc?.toJson(), 'ic': ic?.toJson()},
        'nat': {'pts': nat.pts, 'start': nat.start, 'cur': nat.cur, 'past': nat.past, 'log': nat.log, 'qp': nat.qp, 'qgd': nat.qgd, 'qg': nat.qg, 'qs': nat.qSeason, 'qr': nat.qRound, 'wd': nat.winDone.toList(), 'pub': nat.pub, 'prk': nat.prevRk, 'pd': nat.pubDate, 'pr': nat.pendRel, 'hist': [for (final t in nat.history) t.toJson()]},
        'cp': clubPts,
        'lig': ligLog,
        'coef': coefBook.toJson(),
        'crk': clubRkBase,
        'cc': contChamps,
        'ch': cupHist,
        'loanedOut': [for (final p in loanedOut) p.toJson()],
        'conf': confidence,
        'training': training,
        'tint': trainIntensity,
        'itr': indTrain,
        'ah': attHist,
        'cw': campaignWeek,
        'fired': fired,
        'jobs': [for (final o in jobOffers) o.toJson()],
        'pj': pendingJob,
        'pab': pendingAbroad,
        'cs': {for (final e in compStats.entries) e.key: {for (final x in e.value.entries) '${x.key}': x.value}},
        'cnm': {for (final e in compNames.entries) '${e.key}': e.value},
        'mr': mgrRep,
        'me': mgrEnd,
        'rds': renewDecidedSeason,
        'rn': renewal?.toJson(),
        'rs': resigned,
        'jg': jobsGen,
        'over': seasonOver,
        'news': news,
        'nst': newsStamp,
        'results': roundResults,
        'teams': [for (final t in teams) t.toJson()],
        'market': [for (final p in market) p.toJson()],
        'fa': [for (final p in freeAgents) p.toJson()],
        'cer': ceremony,
        'pa': pendingAwards,
        'wl': [for (final l in wLeagues) l.toJson()],
        'clh': clubHonours,
        'wcp': [for (final c in wCups.values) c.toJson()],
        'wch': worldChamps,
        'wmv': worldMoves,
        'wf': worldFeed,
        'tst': titleStats,
        'nj': natJob,
        'nob': natObjective,
        'nof': [for (final o in natOffers) o.toJson()],
        'ncl': natCall,
        'njl': natJobLog,
        'tsc': titleScorers,
        'rounds': [
          for (final r in rounds)
            [
              for (final f in r) [f.home, f.away, f.hg, f.ag]
            ]
        ],
      };

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      final key = _kOf(saveId);
      final old = p.getString(key);
      // نسخة احتياطية: تُحفظ نسخة سابقة كل 6 حفظات حتى لا تضيع المسيرة عند خلل
      _saves++;
      if (old != null && _saves % 6 == 1) await p.setString('${key}_bak', old);
      await p.setString(key, jsonEncode(toJson()));
      await _writeMeta(p);
    } catch (_) {}
  }

  Future<void> _writeMeta(SharedPreferences p) async {
    final list = await _readIdx(p);
    list.removeWhere((m) => m.id == saveId);
    list.add(SaveMeta(saveId, user.name, leagueName, season, week, user.badge, DateTime.now().millisecondsSinceEpoch, difficulty));
    await p.setString(_idxKey, jsonEncode([for (final m in list) m.toJson()]));
  }

  static Future<List<SaveMeta>> _readIdx(SharedPreferences p) async {
    final raw = p.getString(_idxKey);
    final out = <SaveMeta>[];
    if (raw != null) {
      try {
        for (final e in jsonDecode(raw) as List) {
          final m = SaveMeta.fromJson(Map<String, dynamic>.from(e as Map));
          if (p.containsKey(_kOf(m.id))) out.add(m);
        }
      } catch (_) {}
    }
    // ترحيل الحفظ القديم (قبل الخانات المتعددة)
    if (!out.any((m) => m.id == 0) && p.containsKey(_kOf(0))) {
      try {
        final g = GameState.fromJson(jsonDecode(p.getString(_kOf(0))!) as Map<String, dynamic>);
        out.add(SaveMeta(0, g.user.name, g.leagueName, g.season, g.week, g.user.badge, 0, g.difficulty));
      } catch (_) {}
    }
    return out;
  }

  static Future<List<SaveMeta>> listSaves() async {
    try {
      final p = await SharedPreferences.getInstance();
      final l = await _readIdx(p);
      for (final m in l) {
        m.bytes = (p.getString(_kOf(m.id)) ?? '').length;
      }
      l.sort((a, b) => b.at.compareTo(a.at));
      return l;
    } catch (_) {
      return [];
    }
  }

  /// معرّف جديد لمسيرة جديدة
  static Future<int> newSaveId() async {
    final l = await listSaves();
    return l.fold<int>(0, (a, m) => m.id > a ? m.id : a) + 1;
  }

  static Future<void> deleteSave(int id) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_kOf(id));
      await p.remove('${_kOf(id)}_bak');
      final l = await _readIdx(p);
      l.removeWhere((m) => m.id == id);
      await p.setString(_idxKey, jsonEncode([for (final m in l) m.toJson()]));
    } catch (_) {}
  }

  static int _saves = 0;

  static Future<bool> hasBackup() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.containsKey('${_key}_bak');
    } catch (_) {
      return false;
    }
  }

  /// يستعيد النسخة الاحتياطية مكان الحفظ الحالي
  static Future<bool> restoreBackup() async {
    try {
      final p = await SharedPreferences.getInstance();
      final b = p.getString('${_key}_bak');
      if (b == null) return false;
      await p.setString(_key, b);
      return true;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> hasSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      return p.containsKey(_key);
    } catch (_) {
      return false;
    }
  }

  static Future<GameState?> load([int? id]) async {
    try {
      if (id != null) activeId = id;
      final p = await SharedPreferences.getInstance();
      final s = p.getString(_key);
      if (s == null) return null;
      return GameState.fromJson(jsonDecode(s) as Map<String, dynamic>)..saveId = activeId;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearSave() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.remove(_key);
    } catch (_) {}
  }

  // ───────── الجدول ─────────
  void _buildFixtures() {
    final ids = teams.map((t) => t.id).toList();
    final n = ids.length;
    List<List<Fixture>>? best;
    var bestScore = 1 << 30;
    // نولّد عدة جداول متوازنة ونختار الأقل تتابعاً للعب على الأرض أو خارجها
    for (var attempt = 0; attempt < 60; attempt++) {
      final arr = [...ids]..shuffle(rng);
      final cand = n.isEven ? _balancedRounds(arr) : _circleRounds(arr);
      final s = fixtureStreakScore(cand, ids);
      if (s < bestScore) {
        bestScore = s;
        best = cand;
      }
      if (s == 0) break;
    }
    rounds = best!;
  }

  /// مقياس عدم التوازن: مجموع ما يتجاوز 2 من تتابع الأرض أو الخارج لكل فريق (0 = ممتاز)
  static int fixtureStreakScore(List<List<Fixture>> rounds, List<int> ids) {
    var bad = 0;
    for (final id in ids) {
      var run = 0;
      bool? last;
      for (final r in rounds) {
        final f = r.where((x) => x.home == id || x.away == id).firstOrNull;
        if (f == null) continue;
        final h = f.home == id;
        run = (last == h) ? run + 1 : 1;
        last = h;
        if (run > 2) bad += run - 2;
      }
    }
    return bad;
  }

  /// طريقة الدائرة مع ثبات الفريق الأخير: الأرض والخارج بالتناوب تقريباً (أقصى كسر واحد لكل فريق في نصف الموسم)
  List<List<Fixture>> _balancedRounds(List<int> arr) {
    final n = arr.length, m = n - 1;
    final first = <List<Fixture>>[];
    for (var r = 0; r < m; r++) {
      final round = <Fixture>[];
      // لقاءات الفرق العادية: i+j ≡ r (mod m)
      for (var i = 0; i < m; i++) {
        final j = ((r - i) % m + m) % m;
        if (j > i) {
          // المضيف: من يكون (i-j) mod m فردياً
          final host = (((i - j) % m + m) % m).isOdd ? i : j;
          round.add(Fixture(arr[host], arr[host == i ? j : i]));
        }
      }
      // الفريق الثابت يواجه من يحقق 2i ≡ r (mod m)
      var k = 0;
      for (var i = 0; i < m; i++) {
        if ((2 * i) % m == r) {
          k = i;
          break;
        }
      }
      round.add(k.isEven ? Fixture(arr[n - 1], arr[k]) : Fixture(arr[k], arr[n - 1]));
      first.add(round);
    }
    final second = [
      for (final r in first) [for (final f in r) Fixture(f.away, f.home)]
    ];
    // نخلط ترتيب الجولات الداخلية قليلاً بلا كسر التوازن: نكتفي بتدوير البداية
    final sh = rng.nextInt(m);
    final firstRot = [...first.sublist(sh), ...first.sublist(0, sh)];
    final secondRot = [...second.sublist(sh), ...second.sublist(0, sh)];
    return [...firstRot, ...secondRot];
  }

  List<List<Fixture>> _circleRounds(List<int> arr) {
    final n = arr.length;
    final first = <List<Fixture>>[];
    for (var r = 0; r < n - 1; r++) {
      final round = <Fixture>[];
      for (var i = 0; i < n ~/ 2; i++) {
        var h = arr[i], a = arr[n - 1 - i];
        if ((r + i).isOdd) {
          final t = h;
          h = a;
          a = t;
        }
        round.add(Fixture(h, a));
      }
      first.add(round);
      arr.insert(1, arr.removeLast());
    }
    final second = [
      for (final r in first) [for (final f in r) Fixture(f.away, f.home)]
    ];
    return [...first, ...second];
  }

  void _setObjective() {
    final rank = (teams.toList()..sort((a, b) => b.strength.compareTo(a.strength)))
            .indexOf(user) +
        1;
    objective = max(1, min(teams.length - 1, rank - 1));
  }

  Fixture? get userFixture => week < rounds.length
      ? rounds[week].firstWhere((f) => f.home == user.id || f.away == user.id)
      : null;

  List<Team> get table => [...teams]..sort((a, b) {
      final c = b.points.compareTo(a.points);
      if (c != 0) return c;
      final g = b.gd.compareTo(a.gd);
      if (g != 0) return g;
      return b.gf.compareTo(a.gf);
    });

  int get position => table.indexOf(user) + 1;

  double get weeklyWages => user.squad.fold(0.0, (a, p) => a + p.wage);

  static const diffNames = ['سهل', 'عادي', 'صعب'];

  /// يُطبَّق مرة واحدة عند بدء المسيرة: يغيّر الميزانية الابتدائية وثقة الإدارة
  void startCareer(int d) {
    difficulty = d;
    final m = [1.3, 1.0, 0.7][d];
    user.budget = user.budget * m;
    confidence = [75.0, 60.0, 45.0][d];
    introSeen = true;
    logOp('بدء المسيرة بمستوى ${diffNames[d]}');
    unawaited(save());
    notifyListeners();
  }

  List<Player> get expiring => user.squad.where((p) => p.contract <= 1).toList();

  // ───────── التكتيك ─────────
  void setFormation(Formation f) {
    if (user.formation != f) user.shakeFamiliarity(14);
    user.setFormation(f);
    notifyListeners();
  }

  void setMentality(int v) {
    if ((user.mentality - v).abs() >= 2) user.shakeFamiliarity(5);
    user.mentality = v;
    notifyListeners();
  }

  void setPressing(int v) {
    user.pressing = v;
    notifyListeners();
  }

  void setTempo(int v) {
    user.tempo = v;
    notifyListeners();
  }

  void setWidth(int v) {
    user.width = v;
    notifyListeners();
  }

  void setDefLine(int v) {
    user.defLine = v;
    notifyListeners();
  }

  void setRole(Player p, String? role) {
    if (role == null || !kRoles.containsKey(role) || kRoles[role]!.$2 != p.pos) {
      user.roles.remove(p.id);
    } else {
      user.roles[p.id] = role;
    }
    notifyListeners();
  }

  void setTaker(int kind, int id) {
    switch (kind) {
      case 0:
        user.penTaker = id;
      case 1:
        user.fkTaker = id;
      default:
        user.cornerTaker = id;
    }
    notifyListeners();
  }

  void setPassing(int v) {
    user.passing = v;
    notifyListeners();
  }

  void autoPickUser() {
    user.autoPick();
    notifyListeners();
  }

  void putInLineup(int idx, Player p) {
    final j = user.lineup.indexOf(p);
    final old = user.lineup[idx];
    user.lineup[idx] = p;
    if (j >= 0) user.lineup[j] = old;
    notifyListeners();
  }

  void setIntensity(int v) {
    trainIntensity = v;
    notifyListeners();
    unawaited(save());
  }

  void setTraining(String t) {
    training = t;
    notifyListeners();
  }

  // ───────── المباراة ─────────
  void startMatch() {
    final f = userFixture;
    if (f == null) return;
    _suspBefore = {
      for (final t in teams) ...t.squad.where((p) => p.suspendedMatches > 0)
    };
    _injBefore = {
      for (final t in teams) ...t.squad.where((p) => p.injuredWeeks > 0)
    };
    final h = team(f.home), a = team(f.away);
    _prepMatch();
    sim = _newSim(h, a, 'league', userHome: h == user, userAway: a == user);
    notifyListeners();
  }

  void _morale(Team t, double d) {
    for (final p in t.squad) {
      p.morale = (p.morale + d).clamp(20, 100).toDouble();
    }
  }

  void _applyResult(Fixture f, int hg, int ag) {
    f.hg = hg;
    f.ag = ag;
    final h = team(f.home), a = team(f.away);
    _eloUpdate(h, a, hg, ag);
    _award(h.name, a.name, hg, ag, 1.0);
    h.played++;
    a.played++;
    h.gf += hg;
    h.ga += ag;
    a.gf += ag;
    a.ga += hg;
    h.addForm(hg > ag ? 'W' : (hg < ag ? 'L' : 'D'));
    a.addForm(hg < ag ? 'W' : (hg > ag ? 'L' : 'D'));
    if (hg > ag) {
      h.won++;
      a.lost++;
      _morale(h, 4);
      _morale(a, -4);
    } else if (hg < ag) {
      a.won++;
      h.lost++;
      _morale(a, 4);
      _morale(h, -4);
    } else {
      h.drawn++;
      a.drawn++;
    }
  }

  /// المدرب الآلي يختار العقلية حسب قوة الخصم والملعب
  void _aiTactics(Team h, Team a) {
    if (h != user) aiTacticsFor(h, a, true);
    if (a != user) aiTacticsFor(a, h, false);
  }

  void finishMatchday() {
    final s = sim;
    final f = userFixture;
    if (s == null || f == null) return;
    s.simulateAll();
    _record(s, leagueName, week + 1, f.home == user.id ? f.away : f.home, 'الجولة ${week + 1}');
    roundResults.clear();
    _applyResult(f, s.home.goals, s.away.goals);
    roundResults.add(
        '${team(f.home).name} ${s.home.goals} - ${s.away.goals} ${team(f.away).name}');

    for (final fx in rounds[week]) {
      if (identical(fx, f)) continue;
      _aiTactics(team(fx.home), team(fx.away));
      final m = _newSim(team(fx.home), team(fx.away), 'league')..simulateAll();
      _applyResult(fx, m.home.goals, m.away.goals);
      roundResults.add(
          '${team(fx.home).name} ${m.home.goals} - ${m.away.goals} ${team(fx.away).name}');
    }

    final myG = f.home == user.id ? f.hg! : f.ag!;
    final opG = f.home == user.id ? f.ag! : f.hg!;
    final opp = team(f.home == user.id ? f.away : f.home);
    final diff = myG - opG;
    final line = '${team(f.home).name} ${f.hg}-${f.ag} ${team(f.away).name} (موسم $season)';
    if (diff > bigWinD) {
      bigWinD = diff;
      bigWin = line;
    }
    if (-diff > bigLossD) {
      bigLossD = -diff;
      bigLoss = line;
    }
    fans = (fans + (diff > 0 ? 1.2 : (diff < 0 ? -1.0 : 0.0)) + (position <= 3 ? 0.3 : 0.0)).clamp(0, 100).toDouble();
    _pressHeadline(opp.name, myG, opG);
    if (myG > opG) {
      confidence += 3;
      news.insert(0, '✅ فوز على ${opp.name} ($myG-$opG)');
    } else if (myG < opG) {
      confidence -= 3;
      news.insert(0, '❌ خسارة أمام ${opp.name} ($myG-$opG)');
    } else {
      news.insert(0, '➖ تعادل مع ${opp.name} ($myG-$opG)');
    }

    for (final t in teams) {
      for (final p in t.squad) {
        if (_suspBefore.contains(p) && p.suspendedMatches > 0) p.suspendedMatches--;
        if (_injBefore.contains(p) && p.injuredWeeks > 0) p.injuredWeeks--;
        var rec = 22.0;
        if (t == user) {
          rec += 1.5 * (staff['doctor'] ?? 0) + 0.8 * (user.medical - 1);
          if (p.injuredWeeks > 1 && rng.nextDouble() < 0.1 * (staff['doctor'] ?? 0) + 0.07 * (user.medical - 1)) p.injuredWeeks--;
          if (training == 'mental') rec += 8;
          if (training == 'physical') rec += 4;
          if (training != 'mental') rec += intensityRec[trainIntensity];
          if (training == 'mental') p.morale = min(100, p.morale + 1.2);
          rec += 1.5 * (user.trainingLvl - 1) + 1.5 * user.perk('fit');
          if (user.perk('motiv') > 0) p.morale = min(100, p.morale + 0.25 * user.perk('motiv'));
          _train(p);
        }
        if (p.adapt > 0) p.adapt--;
        p.fitness = min(100, p.fitness + rec * (1 - p.load / 320));
        // الإرهاق التراكمي يتراجع بالراحة (أسرع مع التدريب الذهني/الخفيف)
        p.load = max(0, p.load * (t == user && (training == 'mental' || trainIntensity == 0) ? 0.72 : 0.8) - 1);
        if (t == user && p.injuredWeeks == 0 && !_injBefore.contains(p)) _trainingInjury(p);
      }
    }
    _lockerRoom();
    _pitchTick();
    _promisesTick();
    intlBreakTick();
    _valueWindowTick();
    _updateLegends();
    for (final p in user.squad) {
      if (p.injuredWeeks > 0 && !_injBefore.contains(p)) {
        p.logInjury(season);
        news.insert(0, p.injType == null ? '🚑 أُصيب ${p.name} لمدة ${p.injuredWeeks} أسابيع' : '🚑 إصابة ${p.name} — ${p.injType}: غياب ${p.injuredWeeks} أسابيع');
      }
    }
    for (final p in user.squad) {
      if (p.injuredWeeks == 0 && p.load >= 75 && rng.nextDouble() < 0.25) {
        news.insert(0, '😮‍💨 ${p.name} يبدو مرهقاً من كثرة المباريات — فكّر في إراحته');
      }
    }

    final home = f.home == user.id;
    final mk = staff['marketing'] ?? 0;
    // إيراد المباراة: اشتراكات موسمية + تذاكر منفردة (تتأثر بالسعر) + ضيافة VIP
    final oppRep = (() {
      try {
        return team(home ? f.away : f.home).reputation;
      } catch (_) {
        return 3;
      }
    })();
    final gp = gateParts(oppRep: oppRep);
    final er = econRevenue(country); // أفريقيا ليست أوروبا: إيرادات الدوري تتبع غناه
    final gate = home ? gp.season + gp.single + gp.vip : 0.0;
    if (home) {
      attHist.add(ticketForecast(oppRep: oppRep).attendance);
      if (attHist.length > 12) attHist.removeAt(0);
    }
    if (home) fans = (fans + ((1 - priceIndex) * 1.6).clamp(-0.6, 0.5) + 0.05 * (user.fanZone - 1)).clamp(0, 100).toDouble();
    final broadcast = clubStature * (0.35 + 0.1 * user.reputation) * divFactor * (0.85 + 0.3 * (teams.length - position) / max(1, teams.length - 1)) * (0.92 + 0.16 * fans / 100) * er;
    final sponsor = clubStature * (0.25 + 0.1 * user.reputation + (position <= 3 ? 0.2 : 0.0)) * 0.5 * (0.8 + 0.4 * fans / 100) +
        dealsIncome * (0.9 + 0.2 * fans / 100) / max(0.001, er);
    // تسويق نجومك: قمصان وحقوق صورة تتناسب مع هالة الجوائز وشعبية النادي
    final merch = user.squad.fold<double>(0, (a, p) => a + p.awardBoost) * 0.5 * (0.5 + fans / 100);
    final sponsorX = (sponsor + merch) * (1 + 0.05 * mk) * (1 + 0.03 * (user.fanZone - 1)) * er;
    final maintenance = (0.03 * (user.stadium + user.trainingLvl) + 0.02 * (user.academy + user.medical + user.fanZone) + (projects.isEmpty ? 0.0 : 0.04 * projects.length)) * er;
    final interest = fin.debt * 0.004;
    // مصاريف التشغيل والإدارة (طاقم غير لاعبين، الأمن، السفر، التسويق...) نحو 22% من الإيرادات
    final ops = 0.22 * (gate + broadcast + sponsorX);
    fin.add('operations', ops);
    fin.add('tickets', gate);
    fin.add('broadcast', broadcast);
    fin.add('sponsor', sponsorX);
    fin.add('wages', weeklyWages);
    fin.add('staff', staffWages);
    fin.add('maintenance', maintenance);
    fin.add('interest', interest);
    user.budget += gate + broadcast + sponsorX - weeklyWages - staffWages - maintenance - interest - ops;
    _payInstalments();
    fin.record(user.budget);
    aiEconomy();

    if (week >= 4) {
      final expected = (teams.toList()..sort((a, b) => b.strength.compareTo(a.strength)))
              .indexOf(user) +
          1;
      confidence += (expected - position) * 0.5;
      // الأداء الفعلي: المتصدر والمنافس على اللقب يكسبان ثقة تدريجياً حتى لو تطابق ترتيبهما مع المتوقع
      if (position == 1) {
        confidence += 0.8;
      } else if (position <= 3) {
        confidence += 0.4;
      }
    }
    if (user.budget < -5) confidence -= 2;
    confidence = confidence.clamp(0, 100).toDouble();
    _checkSack();
    this._weeklyJobs();
    this._projectsTick();
    this._campaignsTick();
    _sponsorWeekly();
    _scoutNetWeekly();
    this._renewalTick(position);
    this._intlTick();
    this._awardsTick();
    this._worldTick();

    if (week == rounds.length ~/ 2 && ffpRatio > 0.85) {
      news.insert(0, '⚠️ تحذير اللعب المالي النظيف: الرواتب ${(ffpRatio * 100).round()}% من الإيرادات (الحد 85%)');
    }
    _transferTick();
    _boardTick();
    week++;
    dayCursor = 0;
    _scoutTick();
    if (week >= 4) transferBan = false;
    _enforceRegistration();
    if (week % 4 == 0) market = _scoutedMarket();
    if (week >= rounds.length) {
      seasonOver = true;
      this.ensureCeremony();
      this._seasonJobs(position);
    }
    _advanceCups();
    sim = null;
    unawaited(save());
    notifyListeners();
  }

  // ───────── مجلس الإدارة ─────────
  static const boardTitles = <int, (String, String, String, String)>{
    0: ('عرض من مجلس الإدارة', 'تُخصَّص 6M لتعزيز الفريق مقابل تعهّدك بإنهاء الدوري ضمن الثلاثة الأوائل.', 'أقبل التعهد', 'أرفض'),
    1: ('غضب الجماهير من الأسعار', 'الجماهير تطالب بخفض أسعار التذاكر. الخفض يرضيهم لكنه يكلّف النادي.', 'أخفّض الأسعار', 'أُبقيها'),
    2: ('ضغط مالي', 'الرئيس يطلب بيع أحد النجوم لتخفيف الأعباء المالية.', 'أسمح بعروض', 'أرفض'),
  };

  void _boardTick() {
    if (boardKind != null || seasonOver || week < 5 || week % 9 != 0) return;
    boardKind = rng.nextInt(3);
    news.insert(0, '🏛️ دعاك مجلس الإدارة إلى اجتماع: ${boardTitles[boardKind]!.$1}');
  }

  void answerBoard(bool yes) {
    final k = boardKind;
    if (k == null) return;
    switch (k) {
      case 0:
        if (yes) {
          user.budget += 6;
          fin.add('prize', 6, note: 'مكافأة الإدارة: الوفاء بتعهدك');
          boardPledge = true;
          news.insert(0, '🏛️ قبلت التعهد وحصلت على 6.0M');
        } else {
          confidence = max(0, confidence - 2);
          news.insert(0, '🏛️ رفضت عرض الإدارة');
        }
      case 1:
        if (yes) {
          fans = min(100, fans + 4);
          user.budget -= 1.5;
          fin.add('upgrades', 1.5);
          news.insert(0, '🏛️ خفّضت الأسعار: الجماهير سعيدة (تكلفة 1.5M)');
        } else {
          fans = max(0, fans - 3);
          user.budget += 1.5;
          fin.add('tickets', 1.5);
          news.insert(0, '🏛️ أبقيت الأسعار: +1.5M لكن الجماهير غاضبة');
        }
      default:
        if (yes) {
          final cand = user.squad.where((p) => !p.onLoan).toList()..sort((a, b) => b.value.compareTo(a.value));
          if (cand.isNotEmpty && windowOpen && !offers.any((o) => o.player == cand.first)) {
            final others = teams.where((t) => t != user).toList();
            offers.add(Offer(cand.first, others[rng.nextInt(others.length)].name, max(0.1, (cand.first.value * 1.2 * 10).round() / 10), 3));
            news.insert(0, '🏛️ وصل عرض مغرٍ لـ${cand.first.name}');
          } else {
            news.insert(0, '🏛️ لا يمكن بيع لاعب الآن (نافذة الانتقالات مغلقة)');
          }
        } else {
          confidence = max(0, confidence - 4);
          news.insert(0, '🏛️ رفضت طلب الرئيس، وثقته بك تراجعت');
        }
    }
    boardKind = null;
    unawaited(save());
    notifyListeners();
  }

  // ───────── التدريب الفردي: تركيز مهارة لكل لاعب مقابل إجهاد إضافي ─────────
  static const focusNames = {'atk': 'الهجوم والتسديد', 'pas': 'التمرير', 'def': 'الدفاع', 'gk': 'حراسة المرمى'};

  int get maxFocus => 3 + (staff['coach'] ?? 0);
  int get focusCount => user.squad.where((p) => p.focus != null).length;

  /// الخيارات الصالحة لمركز اللاعب
  List<String> focusOptions(Player p) => p.pos == Pos.gk ? ['gk'] : (p.pos == Pos.att ? ['atk', 'pas'] : (p.pos == Pos.mid ? ['atk', 'pas', 'def'] : ['def', 'pas']));

  String? setFocus(Player p, String? f) {
    if (f == null) {
      p.focus = null;
    } else {
      if (!focusOptions(p).contains(f)) return 'هذه المهارة لا تناسب مركز اللاعب';
      if (p.focus == null && focusCount >= maxFocus) return 'الحد الأقصى $maxFocus لاعبين في التدريب الفردي (يزيد بتطوير المدرب المساعد)';
      p.focus = f;
    }
    notifyListeners();
    return null;
  }

  void _train(Player p) {
    final f = p.focus;
    if (f != null && training != 'mental') {
      p.load = min(100, p.load + 2.5); // إجهاد التدريب الإضافي
    } else if (training == 'mental' || training == 'physical') {
      return;
    }
    if (p.overall >= p.potential) return;
    // سقف واقعي لما يكتسبه اللاعب بالتدريب في الموسم الواحد
    final cap = p.age <= 21 ? 5 : (p.age <= 24 ? 4 : (p.age <= 29 ? 2 : 1));
    if (p.trainGain >= cap) return;
    final base = p.age <= 24 ? 0.14 : (p.age <= 29 ? 0.06 : 0.02);
    final chance = base * (1 + 0.25 * (user.trainingLvl - 1)) * (1 + 0.1 * (staff['coach'] ?? 0)) * intensityGain[trainIntensity] * (indTrain && p.age <= 22 ? 1.25 : 1.0) * (f != null ? 1.35 : 1.0);
    if (rng.nextDouble() > chance) return;
    p.trainGain++;
    if (p.pos == Pos.gk) {
      p.gk = min(95, p.gk + 1);
      return;
    }
    if (f != null) {
      switch (f) {
        case 'atk':
          p.atk = min(95, p.atk + 1);
        case 'pas':
          p.pas = min(95, p.pas + 1);
        case 'def':
          p.def = min(95, p.def + 1);
      }
      return;
    }
    switch (training) {
      case 'technical':
        if (p.pos == Pos.def) {
          p.pas = min(95, p.pas + 1);
        } else {
          p.atk = min(95, p.atk + 1);
        }
      case 'tactical':
        if (p.pos == Pos.att) {
          p.pas = min(95, p.pas + 1);
        } else {
          p.def = min(95, p.def + 1);
        }
        user.cohesion = min(100, user.cohesion + 0.05);
    }
  }

  // ───────── الانتقالات والعقود ─────────
  double signingBonus(Player p) => max(0.1, (p.wage * 15 * 10).round() / 10);
  /// عوامل واقعية تغيّر سعر البائع: العقد، العمر، المصاب، أهمية اللاعب لناديه، وضائقة النادي المالية
  List<(String, double)> priceFactors(Player p) {
    if (p.free) return const [];
    final f = <(String, double)>[];
    if (p.contract <= 1) f.add(('عقده ينتهي قريباً', 0.78));
    if (p.contract >= 4) f.add(('عقد طويل يحصّن سعره', 1.06));
    if (p.age >= 32) f.add(('تقدّم العمر يخفض سعره', 0.85));
    if (p.age <= 21 && p.potential >= 80) f.add(('موهبة شابة عليها طلب', 1.15));
    if (p.overall >= 85) {
      f.add(('نجم عالمي: علاوة النجومية', 1.2));
    } else if (p.overall >= 80) {
      f.add(('نجم كبير: علاوة النجومية', 1.1));
    }
    if (p.injuredWeeks >= 6) f.add(('مصاب لفترة طويلة', 0.85));
    if (p.listed) f.add(('النادي يعرضه للبيع', 0.92));
    final owner = _ownerOf(p);
    if (owner != null) {
      final top = ([...owner.squad]..sort((a, b) => b.overall.compareTo(a.overall))).take(3).toList();
      if (notForSale(p)) f.add(('أساسي لا غنى عنه ولن يبيعه إلا بمبلغ استثنائي', 1.28));
      final same = owner.squad.where((x) => x.pos == p.pos && x.id != p.id && !x.filler).length;
      if (same <= (p.pos == Pos.gk ? 1 : 2) && !p.listed) f.add(('عمق مركزه ضعيف في ناديه', 1.15));
      if ((owner.strength - user.strength).abs() <= 3 && !p.listed) f.add(('نادٍ منافس لا يبيع لك بسهولة', 1.08));
      if (owner.budget < 4) f.add(('النادي في ضائقة مالية', 0.92));
    }
    return f;
  }

  double _priceFactor(Player p) => priceFactors(p).fold(1.0, (a, e) => a * e.$2).clamp(0.65, 1.7).toDouble();

  double buyPrice(Player p) => p.free ? signingBonus(p) : (p.value * 1.15 * _priceFactor(p) * (1 - 0.025 * user.perk('negot')) * 10).round() / 10;
  double sellPrice(Player p) => (p.value * 0.85 * 10).round() / 10;
  double renewCost(Player p) => max(0.1, (p.value * 0.08 * 10).round() / 10);
  double agentFee(double price) =>
      price <= 0 ? 0 : max(0.1, (price * 0.05 * (1 - 0.1 * (staff['director'] ?? 0)) * 10).round() / 10);

  /// عمولة الوكيل تتأثر بنجومية اللاعب: وكلاء النجوم أغلى (حتى 9%) ووكلاء الناشئين أرخص
  double agentRate(Player p) => p.overall >= 80 ? 0.09 : (p.overall >= 72 ? 0.07 : (p.overall < 62 ? 0.04 : 0.05));
  /// نمط العمولة: 0 مخفّضة (−30% لكن اللاعب يطلب أكثر)، 1 قياسية، 2 مرتفعة (+40% والوكيل يسهّل الشروط)
  static const agentFeeMul = [0.7, 1.0, 1.4];
  static const agentDemandMul = [1.06, 1.0, 0.96];
  double agentFeeFor(Player p, double price, {int mode = 1}) =>
      price <= 0 ? 0 : max(0.1, (price * agentRate(p) * agentFeeMul[mode] * (1 - 0.1 * (staff['director'] ?? 0)) * 10).round() / 10);

  /// القيمة الأسبوعية المتوقعة لمكافأة الأهداف التي يحسبها اللاعب مقابل الراتب
  double goalBonusWeekly(Player p, double bonus) => bonus * (p.pos == Pos.att ? 14 : (p.pos == Pos.mid ? 7 : (p.pos == Pos.def ? 2 : 0))) / 38;

  /// نظام الدفعات: الصفقة الكبيرة (≥ نصف ميزانيتك و5M فأكثر) تُسدَّد 40% فوراً والباقي على 4 أسابيع
  bool installmentDeal(double price) => price >= 5 && price >= user.budget * 0.5;

  void _payInstalments() {
    for (final i in [...instalments]) {
      final a = (i['a'] as num).toDouble();
      user.budget -= a;
      fin.add('purchases', a, note: 'دفعة صفقة ${i['n']}');
      i['w'] = (i['w'] as int) - 1;
      if ((i['w'] as int) <= 0) {
        instalments.remove(i);
        news.insert(0, '🧾 سدّدت آخر دفعة من صفقة ${i['n']}');
      }
    }
  }

  double loanFee(Player p) => max(0.1, (p.value * 0.12 * 10).round() / 10);
  double loanOutFee(Player p) => max(0.1, (p.value * 0.1 * 10).round() / 10);

  /// جولة تفاوض: يقبل البائع إذا بلغ عرضك حدّه الخفي، وإلا يعرض سعراً مضاداً (3 جولات)
  NegoResult evaluateOffer(Player p, double offer, int round) {
    final ask = buyPrice(p);
    final reserve = _reserve.putIfAbsent(p.id, () => ask * (notForSale(p) ? 0.99 : 0.92 + rng.nextDouble() * 0.08) * (1 - 0.02 * (staff['director'] ?? 0)));
    if (!p.free && offer < ask * 0.72 && offer < reserve) {
      // عرض مهين: يغضب النادي ولا يعود للتفاوض فترة
      if (p.club != null) clubAngerMap[p.club!] = _absWeek + 3;
      negoLockMap[p.id] = _absWeek + 4;
      _reserve.remove(p.id);
      return NegoResult('reject', null, 'اعتبر ${p.club ?? 'النادي'} عرضك مهيناً (أقل من 72% من السعر) وقطع المفاوضات. سيغضب منك ثلاثة أسابيع.');
    }
    if (offer >= ask - 0.0001) return const NegoResult('accept', null, 'وافق النادي البائع.');
    if (offer >= reserve) return const NegoResult('accept', null, 'وافق النادي على عرضك.');
    final rivals = p.free ? <Team>[] : (teams.where((t) => t != user && t.name != p.club && t.budget >= ask && t.squad.length < 30).toList()..sort((a, b) => b.budget.compareTo(a.budget)));
    final hot = p.overall >= 72 || (p.age <= 21 && p.potential >= 80);
    if (!priorityActive && round >= 2 && rivals.isNotEmpty && rng.nextDouble() < 0.1 + (p.overall >= 75 ? 0.08 : 0.0)) {
      final rival = rivals[rng.nextInt(min(4, rivals.length))];
      _reserve.remove(p.id);
      final from = teams.where((t) => t.name == p.club).firstOrNull;
      if (from != null) {
        _moveAi(p, from, rival, ask);
      } else {
        market.remove(p);
        rival.squad.add(p..contract = 2 + rng.nextInt(3));
        rival.budget -= ask;
        rival.autoPick();
        news.insert(0, '🏃 خطف ${rival.name} ${p.name} أثناء تفاوضك (${money1(ask)})');
      }
      return NegoResult('reject', null, 'تدخّل ${rival.name} بعرض أعلى وخطف اللاعب!');
    }
    // دخول منافس يرفع السعر مرة واحدة في كل تفاوض
    if (!priorityActive && round == 1 && hot && rivals.isNotEmpty && !_rivalHeat.contains(p.id) && rng.nextDouble() < 0.3) {
      _rivalHeat.add(p.id);
      final rival = rivals[rng.nextInt(min(4, rivals.length))];
      _reserve[p.id] = reserve * 1.1;
      return NegoResult('counter', min(ask, ((max(reserve * 1.1, offer + (ask - offer) * 0.5)) * 10).round() / 10), 'تلقّى النادي البائع اهتماماً من ${rival.name} باللاعب فرفع سعره');
    }
    if (round >= 3) {
      negoLockMap[p.id] = _absWeek + 5;
      return const NegoResult('reject', null, 'انسحب البائع من المفاوضات. لن يعود للتفاوض قبل خمسة أسابيع.');
    }
    final c = max(reserve, ask - (ask - offer) * (round == 1 ? 0.35 : 0.5));
    final counter = min(ask, (c * 10).round() / 10);
    return NegoResult('counter', counter, 'عرض مضاد من البائع: ${money1(counter)}');
  }

  final Set<int> _rivalHeat = {};
  void endNegotiation(Player p) {
    _reserve.remove(p.id);
    _rivalHeat.remove(p.id);
  }

  /// استعداد اللاعب للانضمام: 0 يرحّب، 1 متردد، 2 يرفض
  int joinOutlook(Player p) {
    final a = user.strength + user.reputation * 2 + (position <= 4 ? 2 : 0) + (p.age >= 30 ? 4 : 0) + (p.free ? 3 : 0);
    final gap = p.overall - a;
    if (gap <= 2) return 0;
    if (gap <= 6) return 1;
    return 2;
  }

  String? _refusal(Player p) {
    final o = interestLevel(p).$1 >= 3 ? 2 : 0;
    if (p.trait == 'طموح' && p.overall >= 70 && user.reputation < 3 && !p.free) {
      news.insert(0, '🙅 رفض ${p.name} الانضمام إلى ${user.name}');
      return 'رفض ${p.name} الانتقال: لاعب طموح لا يرى مشروعك كبيراً بما يكفي';
    }
    if (o == 2) {
      news.insert(0, '🙅 رفض ${p.name} الانضمام إلى ${user.name}');
      return 'رفض ${p.name} الانتقال: يرى ناديك أقل من طموحه الآن';
    }
    return null;
  }

  String? buy(Player p) => completeSigning(p, buyPrice(p));

  /// إتمام الصفقة: عمولة الوكيل + الفحص الطبي (قد يُلغي الصفقة أو يكشف إصابة)
  String? completeSigning(Player p, double price, {double? wage, int? years, double bonus = 0, double goalBonus = 0, int agentMode = 1}) {
    final werr = _incomingErr(p.free);
    if (werr != null) return werr;
    if (user.squad.length >= 30) return 'التشكيلة ممتلئة (30 لاعباً كحد أقصى)';
    final refused = _refusal(p);
    if (refused != null) return refused;
    final fee = agentFeeFor(p, price, mode: agentMode);
    final extra = bonus + agentFee(bonus);
    final inst = !p.free && installmentDeal(price);
    final upfront = inst ? price * 0.4 : price;
    if (upfront + fee + extra > user.budget) {
      return 'الميزانية غير كافية (السعر + العمولات ${money1(upfront + fee + extra)})';
    }
    // قاعدة تكلفة التشكيلة: لا تتجاوز الرواتب مجمل الإيرادات المتوقعة (حد اللعب المالي النظيف)
    if (week >= 6 && ffpRevenue > 0) {
      final weeklyRev = ffpRevenue / week;
      final proj = (weeklyWages + staffWages + (wage ?? p.wage)) / weeklyRev;
      if (proj > 1.0) {
        return 'اللعب المالي النظيف: الصفقة سترفع الرواتب إلى ${(proj * 100).round()}% من إيراداتك (الحد 100%)';
      }
    }
    // الفحص الطبي أصعب مع التقدم في العمر ومع إصابة قائمة
    final medFail = medicalFailChance(p);
    if (rng.nextDouble() < medFail) {
      market.remove(p);
      news.insert(0, '🩺 فشل ${p.name} في الفحص الطبي وانسحبت الصفقة');
      unawaited(save());
      notifyListeners();
      return 'فشل اللاعب في الفحص الطبي — أُلغيت الصفقة';
    }
    final fromClub = p.club;
    if (!p.free && p.club != null) {
      final owner = _ownerOf(p);
      if (owner == null) {
        market.remove(p);
        notifyListeners();
        return 'اللاعب لم يعد متاحاً — انتقل إلى نادٍ آخر';
      }
      owner.squad.removeWhere((x) => x.id == p.id);
      owner.budget += price;
      owner.repairLineup();
    }
    user.budget -= upfront + fee + extra;
    if (inst) {
      final each = (price - upfront) / 4;
      instalments.add({'n': p.name, 'a': each, 'w': 4});
      news.insert(0, '🧾 صفقة ${p.name} بالدفعات: ${money1(upfront)} الآن و4 دفعات أسبوعية بقيمة ${money1(each)}');
    }
    if (bonus > 0) fin.add('renewals', bonus, note: 'مكافأة توقيع ${p.name}');
    fin.add('purchases', upfront, note: 'شراء ${p.name}${p.club != null ? ' من ${p.club}' : ''}');
    fin.add('agents', fee, note: 'عمولة وكيل ${p.name}');
    var note = '';
    if (rng.nextDouble() < 0.1) {
      p.injuredWeeks = 1 + rng.nextInt(3);
      p.injType = 'كدمة قوية';
      note = ' (إصابة طفيفة اكتُشفت في الفحص الطبي)';
    }
    p.club = null;
    p.contract = years ?? 3;
    p.free = false;
    p.listed = false;
    p.onLoan = false;
    p.morale = 75;
    p.salary = wage;
    p.goalBonus = goalBonus;
    if (country.isNotEmpty) {
      p.ctry0 ??= p.ctry ?? country;
      p.ctry = country;
    }
    p.clause = p.overall >= 72 ? clauseFor(p) : null;
    // هيكل الرواتب: نجم براتب يفوق كبار المتقاضين يثير غيرة زملائه
    final oldTop = user.squad.where((x) => !x.filler).map((x) => x.wage).fold<double>(0, max);
    final newWage = wage ?? p.wage;
    final jealous = oldTop > 0 && newWage >= oldTop * 1.4;
    _startAdapt(p, user, notify: true);
    user.squad.add(p);
    if (jealous) {
      final top = ([...user.squad.where((x) => !x.filler && x.id != p.id)]..sort((a, b) => b.wage.compareTo(a.wage))).take(5);
      for (final x in top) {
        x.morale = max(0, x.morale - 6);
      }
      news.insert(0, '😒 راتب ${p.name} الضخم أثار غيرة كبار المتقاضين في غرفة الملابس');
    }
    _registerNew(p);
    market.remove(p);
    freeAgents.removeWhere((x) => x.id == p.id);
    lastDeal = {'id': p.id, 'price': price, 'paid': upfront, 'fee': fee, 'extra': extra, 'from': fromClub, 's': season, 'w': week};
    news.insert(0, '💼 تعاقدت مع ${p.name} مقابل ${money1(price)} + عمولة وكيل ${money1(fee)}$note');
    if (p.clause != null) news.insert(0, '📜 بند فسخ عقد ${p.name}: ${money1(p.clause!)} (أي نادٍ يدفعه يأخذه دون موافقتك)');
    logOp('تعاقد مع ${p.name} (-${money1(price + fee)})');
    unawaited(save());
    notifyListeners();
    return null;
  }

  /// إعارة بخيار شراء (إلزامية إن كان obligation) بقيمة محددة سلفاً
  String? loanInOption(Player p, {bool obligation = false}) {
    final werr = _incomingErr(false);
    if (werr != null) return werr;
    if (user.squad.length >= 30) return 'التشكيلة ممتلئة (30 لاعباً كحد أقصى)';
    final refused = _refusal(p);
    if (refused != null) return refused;
    final fee = max(0.1, (loanFee(p) * (obligation ? 0.6 : 0.85) * 10).round() / 10);
    if (fee > user.budget) return 'الميزانية غير كافية';
    user.budget -= fee;
    fin.add('loanin', fee, note: 'استعارة ${p.name}');
    p
      ..onLoan = true
      ..free = false
      ..listed = false
      ..contract = 1
      ..morale = 75
      ..optionFee = max(0.1, (buyPrice(p) * (obligation ? 1.0 : 1.05) * 10).round() / 10)
      ..obligation = obligation;
    user.squad.add(p);
    _registerNew(p);
    market.remove(p);
    news.insert(0, '🔄 استعرت ${p.name} ${obligation ? 'بإلزامية شراء' : 'بخيار شراء'} (${money1(p.optionFee!)}) مقابل ${money1(fee)}');
    unawaited(save());
    notifyListeners();
    return null;
  }

  String? exerciseOption(Player p) {
    final fee = p.optionFee;
    if (!p.onLoan || fee == null) return 'لا يوجد خيار شراء';
    if (fee > user.budget) return 'الميزانية غير كافية لتفعيل الخيار (${money1(fee)})';
    user.budget -= fee;
    fin.add('purchases', fee, note: 'تفعيل خيار شراء ${p.name}');
    p
      ..onLoan = false
      ..optionFee = null
      ..obligation = false
      ..contract = 3;
    news.insert(0, '✅ فعّلت خيار شراء ${p.name} مقابل ${money1(fee)}');
    unawaited(save());
    notifyListeners();
    return null;
  }

  String? loanIn(Player p) {
    final werr = _incomingErr(false);
    if (werr != null) return werr;
    if (user.squad.length >= 30) return 'التشكيلة ممتلئة (30 لاعباً كحد أقصى)';
    final fee = loanFee(p);
    if (fee > user.budget) return 'الميزانية غير كافية';
    user.budget -= fee;
    fin.add('loanin', fee, note: 'استعارة ${p.name}');
    p
      ..onLoan = true
      ..free = false
      ..listed = false
      ..contract = 1
      ..morale = 75;
    user.squad.add(p);
    _registerNew(p);
    market.remove(p);
    news.insert(0, '🔄 استعرت ${p.name} حتى نهاية الموسم مقابل ${money1(fee)}');
    unawaited(save());
    notifyListeners();
    return null;
  }

  String? _cannotLose(Player p) {
    if (user.squad.length <= 16) return 'يجب ألا يقل عدد اللاعبين عن 16';
    if (p.pos == Pos.gk && user.squad.where((x) => x.pos == Pos.gk).length <= 2) {
      return 'تحتاج إلى حارسين على الأقل';
    }
    return null;
  }

  String? loanOut(Player p, {LoanOption? opt}) {
    if (!windowOpen) return _closedMsg;
    final err = _cannotLose(p);
    if (err != null) return err;
    final o = opt ?? loanOptions(p).firstOrNull;
    final fee = loanOutFee(p);
    user.squad.remove(p);
    loanedOut.add(p);
    p.loanClub = o?.club.name;
    p.loanRole = o?.role ?? 1;
    p.loanApps = 0;
    p.loanMins = 0;
    p.loanGoals = 0;
    p.listed = false;
    user.budget += fee;
    fin.add('loanout', fee, note: 'إعارة ${p.name}');
    offers.removeWhere((o) => o.player == p);
    user.repairLineup();
    news.insert(0, o == null ? '📤 أعرت ${p.name} حتى نهاية الموسم مقابل ${money1(fee)}' : '📤 ${p.name} معار إلى ${o.club.name} حتى نهاية الموسم (${money1(fee)}) — الدور المتوقع: ${o.roleLabel}');
    unawaited(save());
    notifyListeners();
    return null;
  }

  void toggleListed(Player p) {
    p.listed = !p.listed;
    notifyListeners();
  }

  Team? _clubNamed(String n) {
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t.name == n) return t;
    }
    return null;
  }

  /// أقصى سعر يقبله النادي المشتري: يتأثر بقيمة اللاعب، رغبة النادي (مستواه مقابل اللاعب)،
  /// وجود شائعة، حاجته للمركز، وميزانيته الفعلية
  double offerCeiling(Offer o) {
    final p = o.player;
    final club = _clubNamed(o.club);
    final strength = club?.strength ?? p.overall.toDouble();
    var desire = 1.12 + ((p.overall - strength + 4) / 40).clamp(0.0, 0.35);
    if (rumors.any((r) => r.pid == p.id)) desire += 0.08;
    if (club != null && _needOf(club) == p.pos) desire += 0.06;
    if (p.age >= 31) desire -= 0.15;
    if (p.contract <= 1) desire -= 0.12;
    final cap = club == null ? double.infinity : club.budget * 0.85;
    return max(o.amount, min(p.value * desire, cap));
  }

  /// مساومة على عرض وارد: يقبل، أو يقدّم سعراً وسطاً، أو ينسحب إن بالغت أو تكررت المحاولات
  NegoResult counterIncoming(Offer o, double ask) {
    if (!windowOpen) return NegoResult('reject', null, _closedMsg);
    final ceil = offerCeiling(o);
    o.rounds++;
    if (ask <= o.amount + 0.05) {
      return NegoResult('accept', o.amount, 'قبل ${o.club} سعره الحالي');
    }
    if (ask <= ceil * 0.98) {
      o.amount = ask;
      o.weeksLeft = max(o.weeksLeft, 2);
      notifyListeners();
      return NegoResult('accept', ask, 'وافق ${o.club} على ${money1(ask)}');
    }
    if (ask > ceil * 1.25 || o.rounds >= 3) {
      offers.remove(o);
      news.insert(0, '🚪 انسحب ${o.club} من مفاوضات ${o.player.name} بعد تمسكك بسعر مرتفع');
      notifyListeners();
      return NegoResult('reject', null, '${o.club} انسحب من التفاوض');
    }
    final mid = ((o.amount + (min(ask, ceil) - o.amount) * 0.7) * 10).round() / 10;
    o.amount = max(o.amount, mid);
    notifyListeners();
    return NegoResult('counter', o.amount, '${o.club} يرفع عرضه إلى ${money1(o.amount)} (أقصى ما يستطيعه قريب منه)');
  }

  String? acceptOffer(Offer o) {
    if (!windowOpen) return _closedMsg;
    final err = _cannotLose(o.player);
    if (err != null) return err;
    user.squad.remove(o.player);
    user.budget += o.amount;
    fin.add('sales', o.amount, note: 'بيع ${o.player.name} إلى ${o.club}');
    if (o.player.overall >= 62 && o.player.age <= 28) sellOns['${o.player.id}'] = o.player.age <= 23 ? 0.15 : 0.10;
    offers.remove(o);
    user.repairLineup();
    placeSold(o.player, o.club);
    news.insert(0, '💰 بعت ${o.player.name} إلى ${o.club} مقابل ${money1(o.amount)}');
    logOp('بيع ${o.player.name} إلى ${o.club} (+${money1(o.amount)})');
    unawaited(save());
    notifyListeners();
    return null;
  }

  void rejectOffer(Offer o) {
    offers.remove(o);
    notifyListeners();
  }

  /// كل جولة: تنتهي العروض القديمة وقد تصل عروض جديدة، وقد تخطف الأندية لاعبين من السوق
  /// توقف دولي كل 8 مباريات: نجومك يُستدعون لمنتخباتهم ويعودون متحمسين أو مرهقين أو مصابين
  void intlBreakTick() {
    final n = user.played;
    if (n == 0 || n % 8 != 0 || intlDone == n) return;
    intlDone = n;
    final cands = user.squad.where((p) => !p.onLoan && p.injuredWeeks == 0 && p.overall >= 72).toList()
      ..sort((a, b) => b.overall.compareTo(a.overall));
    final called = cands.take(3).toList();
    if (called.isEmpty) return;
    final names = [for (final p in called) p.name].join('، ');
    news.insert(0, '🌍 التوقف الدولي: استُدعي $names لمنتخباتهم');
    for (final p in called) {
      final r = rng.nextDouble();
      if (r < 0.15) {
        p.injuredWeeks = 1 + rng.nextInt(3);
        p.injType = 'إصابة دولية';
        news.insert(0, '🚑 عاد ${p.name} من التوقف الدولي مصاباً: غياب ${p.injuredWeeks} أسابيع');
      } else if (r < 0.45) {
        p.fitness = max(40, p.fitness - 15);
        p.load = min(100, p.load + 12);
        news.insert(0, '😮‍💨 عاد ${p.name} من السفر مرهقاً');
      } else {
        p.morale = min(100, p.morale + 5);
        news.insert(0, '🌟 عاد ${p.name} من المنتخب بمعنويات عالية');
      }
    }
  }

  static const _investors = ['مجموعة الصقر', 'صندوق الأفق', 'مجموعة النخيل', 'شركة الواحة', 'تحالف الشمال'];

  /// موسمياً: فرصة أن يتقدم مستثمر بعرض استحواذ (لا أكثر من مرة كل 3 مواسم)
  void _takeoverTick() {
    if (takeoverPending != null) {
      // تجاهل العرض موسماً كاملاً = رفض ضمني
      takeoverPending = null;
      confidence = max(0, confidence - 4);
      return;
    }
    if (season - takeoverSeason < 3 || rng.nextDouble() > 0.15) return;
    takeoverPending = _investors[rng.nextInt(_investors.length)];
    news.insert(0, '💼 $takeoverPending يقدّم عرض استحواذ على ${user.name} — القرار لك');
  }

  /// قبول الاستحواذ: ضخ أموال فوري مقابل هدف إدارة أصعب؛ الرفض يغضب الإدارة قليلاً
  String? decideTakeover(bool accept) {
    final inv = takeoverPending;
    if (inv == null) return 'لا يوجد عرض استحواذ';
    takeoverPending = null;
    takeoverSeason = season;
    if (accept) {
      final inject = max(10.0, user.budget.abs() * 0.5 + 10);
      user.budget += inject;
      investor = inv;
      objective = max(1, objective - 2);
      confidence = min(100, confidence + 5);
      news.insert(0, '🤝 $inv يستحوذ على ${user.name} ويضخ ${money1(inject)} — الهدف الجديد: المركز $objective');
    } else {
      confidence = max(0, confidence - 6);
      news.insert(0, '🚫 رفضتَ عرض $inv — الإدارة غير راضية');
    }
    notifyListeners();
    return null;
  }

  /// الودية متاحة قبل أول مباراة رسمية فقط
  bool get friendlyOpen => friendliesLeft > 0 && user.played == 0 && !fired;

  /// ثلاثة منافسين للودية: أقرب الفرق قوة لفريقك
  List<Team> friendlyOpponents() {
    final l = teams.where((t) => t != user).toList()
      ..sort((a, b) => (a.strength - user.strength).abs().compareTo((b.strength - user.strength).abs()));
    return l.take(3).toList();
  }

  /// ودية تُحاكى فوراً: لا تُسجَّل في الترتيب ولا إحصاءات الموسم، لكنها ترفع التأقلم
  /// والانسجام وتمنح لاعبي الاحتياط إيقاعاً، مع بقاء خطر الإصابة وإجهاد المباراة
  ({int gf, int ga})? playFriendly(Team opp) {
    if (!friendlyOpen || opp == user) return null;
    final m = MatchSim(user, opp, userHome: true, random: rng)..simulateAll();
    friendliesLeft--;
    final gf = m.home.goals, ga = m.away.goals;
    user.familiarity = min(100, user.familiarity + 5);
    user.cohesion = min(100, user.cohesion + 2.5);
    for (final p in user.lineup) {
      p.morale = min(100, p.morale + (gf > ga ? 2 : 0));
    }
    news.insert(0, '🤝 ودية الإعداد: ${user.name} $gf-$ga ${opp.name}');
    notifyListeners();
    return (gf: gf, ga: ga);
  }

  /// شائعة نشطة حول لاعب
  ({int pid, String club, int weeks})? rumorOf(Player p) {
    for (final r in rumors) {
      if (r.pid == p.id) return r;
    }
    return null;
  }

  /// تجاهل/نفي الشائعة علناً: تنتهي وتشعر الجماهير واللاعب بتقديرك له
  String? denyRumor(Player p) {
    final r = rumorOf(p);
    if (r == null) return 'لا توجد شائعة حول هذا اللاعب';
    rumors.remove(r);
    p.morale = min(100, p.morale + 3);
    news.insert(0, '📰 نفى ناديك الشائعات حول ${p.name} وأكد أنه خارج دائرة البيع');
    notifyListeners();
    return null;
  }

  /// يولّد شائعات اهتمام بلاعبيك، وتتحول أحياناً إلى عروض فعلية، وتتلاشى بعد أسابيع
  void _rumorTick() {
    // عمر الشائعات
    final aged = [for (final r in rumors) (pid: r.pid, club: r.club, weeks: r.weeks - 1)];
    rumors
      ..clear()
      ..addAll(aged.where((r) => r.weeks > 0 && user.squad.any((p) => p.id == r.pid)));
    for (final r in aged.where((r) => r.weeks <= 0)) {
      final p = user.squad.where((x) => x.id == r.pid).firstOrNull;
      if (p != null) news.insert(0, '📰 تلاشت شائعة اهتمام ${r.club} بـ${p.name}');
    }
    if (rumors.length >= 3 || user.squad.length < 17) return;
    final stars = user.squad.where((p) => !p.onLoan && p.overall >= 66 && rumorOf(p) == null).toList()..shuffle(rng);
    for (final p in stars.take(4)) {
      final chance = (windowOpen ? 0.05 : 0.02) * (p.listed ? 2.0 : 1.0) * (p.contract <= 1 ? 1.8 : 1.0);
      if (rng.nextDouble() > chance) continue;
      final amount = p.value * 0.9;
      final pool = [
        ...teams.where((t) => t != user && t.budget >= amount * 0.7 && p.overall >= t.strength - 6),
        ...worldBuyers(p, amount),
      ];
      if (pool.isEmpty) continue;
      final club = pool[rng.nextInt(pool.length)];
      rumors.add((pid: p.id, club: club.name, weeks: 3 + rng.nextInt(3)));
      final restless = (p.trait == 'طموح' || p.trait == 'متقلب') && club.strength > user.strength;
      if (restless) p.morale = max(0, p.morale - 4);
      news.insert(0, '📰 تقارير: ${club.name} يراقب ${p.name} ويدرس التحرك لضمّه${restless ? ' والاعب يبدو متحمساً للفكرة' : ''}');
      break;
    }
  }

  void _transferTick() {
    loanTick();
    _rumorTick();
    for (final o in offers) {
      o.weeksLeft--;
    }
    offers.removeWhere((o) => o.weeksLeft <= 0 || !user.squad.contains(o.player));
    if (windowOpen && user.squad.length > 16 && offers.length < 3) {
      for (final r in [...rumors]) {
        final p = user.squad.where((x) => x.id == r.pid).firstOrNull;
        if (p == null || offers.any((o) => o.player == p) || rng.nextDouble() > 0.3) continue;
        final amount = _bidAmount(p, 0.95, 1.35);
        rumors.remove(r);
        offers.add(Offer(p, r.club, max(0.1, amount), 3));
        news.insert(0, '📨 تحوّلت الشائعة: عرض رسمي من ${r.club} لشراء ${p.name}: ${money1(amount)}');
        break;
      }
    }
    if (windowOpen && user.squad.length > 16 && offers.length < 3) {
      for (final p in user.squad.where((p) => p.overall >= 58 && !offers.any((o) => o.player == p))) {
        final chance = p.listed ? 0.22 : 0.025;
        if (rng.nextDouble() < chance) {
          final amount = _bidAmount(p, 0.85, 1.3);
          final others = teams.where((t) => t != user).toList();
          final fit = others.where((t) => t.budget >= amount && p.overall >= t.strength - 6 && _needOf(t) == p.pos).toList();
          final cands = fit.isNotEmpty ? fit : others.where((t) => t.budget >= amount).toList();
          final world = worldBuyers(p, amount);
          final useWorld = world.isNotEmpty && (cands.isEmpty || p.overall >= 72 || rng.nextDouble() < 0.4);
          final pool = useWorld ? world : cands;
          if (pool.isEmpty) continue;
          final club = pool[rng.nextInt(pool.length)];
          offers.add(Offer(p, club.name, max(0.1, amount), 3));
          news.insert(0, '📨 عرض من ${club.name} لشراء ${p.name}: ${money1(amount)}');
          break;
        }
      }
    }
    _preContractTick();
    // شخصيات اللاعبين ووكلاؤهم: طلب رحيل من الطموحين وتسريبات اهتمام قبل نهاية العقد
    if (windowOpen && user.squad.length > 17) {
      final tbl = table;
      final pos = tbl.indexOf(user) + 1;
      for (final p in user.squad.where((p) => !p.onLoan && !p.listed)) {
        if (p.trait == 'طموح' && p.overall >= 68 && pos > teams.length * 0.5 && rng.nextDouble() < 0.012) {
          p
            ..listed = true
            ..morale = max(0, p.morale - 8);
          news.insert(0, '😕 ${p.name} يطلب الرحيل: ناديك لا يلبّي طموحه ويبحث عن مشروع أكبر');
          break;
        }
        if (p.contract <= 1 && p.overall >= 70 && rng.nextDouble() < 0.02) {
          final c = teams.where((t) => t != user && t.reputation >= user.reputation).toList();
          if (c.isEmpty) continue;
          p.morale = max(0, p.morale - 4);
          news.insert(0, '🕵️ وكيل ${p.name} يسرّب اهتمام ${c[rng.nextInt(c.length)].name} بضمه مع اقتراب عقده من النهاية');
          break;
        }
      }
    }
    // شرط جزائي: ناقٍ غني يفعّل شرط نجم عندك فيصلك عرض بقيمته الكاملة
    if (windowOpen && offers.length < 3 && user.squad.length > 17) {
      for (final p in user.squad.where((p) => p.overall >= 72 && p.age <= 31 && !offers.any((o) => o.player == p))) {
        if (rng.nextDouble() > 0.03) continue;
        final clause = p.clause ?? ((p.value * 2.2) * 10).round() / 10;
        final rich = [
          ...teams.where((t) => t != user && t.budget >= clause && p.overall >= t.strength - 4),
          ...worldBuyers(p, clause).where((t) => p.overall >= t.strength - 4),
        ];
        if (rich.isEmpty) continue;
        final club = rich[rng.nextInt(rich.length)];
        offers.add(Offer(p, club.name, clause, 2));
        news.insert(0, '📨 ${club.name} يفعّل الشرط الجزائي في عقد ${p.name}: ${money1(clause)}');
        break;
      }
    }
    if (windowOpen) {
      _distressSales();
      _aiTransfers();
    }
    if (deadlineEve && _eveKey != season * 1000 + week) {
      _eveKey = season * 1000 + week;
      news.insert(0, '⏳ الجولة القادمة هي الأخيرة قبل إغلاق الميركاتو، أنجز صفقاتك الآن');
    }
    if (deadlineDay) _deadlineBlitz();
  }

  int _eveKey = -1;

  /// آخر جولة تكون فيها النافذة مفتوحة (صيفاً أو شتاءً)
  bool get deadlineDay {
    if (!windowOpen) return false;
    if (windowExtended) return week == windowExtUntil - 1;
    final h = rounds.length ~/ 2;
    return week == 3 || week == h + 2;
  }

  /// الجولة التي تسبق يوم الإغلاق
  bool get deadlineEve {
    if (!windowOpen || deadlineDay) return false;
    if (windowExtended) return week == windowExtUntil - 2;
    final h = rounds.length ~/ 2;
    return week == 2 || week == h + 1;
  }

  int _ddKey = -1; // يمنع تكرار حدث يوم الإغلاق في الجولة نفسها

  /// يوم إغلاق الميركاتو: عروض اللحظة الأخيرة (تنتهي بالإغلاق) وصفقات أكثر بين الأندية وعناوين خاصة
  void _deadlineBlitz() {
    final key = season * 1000 + week;
    if (_ddKey == key) return;
    _ddKey = key;
    news.insert(0, '⏰ يوم إغلاق الميركاتو! آخر فرصة للبيع والشراء، والعروض تنتهي بالإغلاق');
    var made = 0;
    final others = teams.where((t) => t != user).toList();
    if (others.isNotEmpty && user.squad.length > 16) {
      final pool = [...user.squad.where((p) => !p.onLoan && p.overall >= 62 && !offers.any((o) => o.player == p))]..shuffle(rng);
      for (final p in pool) {
        if (made >= 2 || offers.length >= 4) break;
        if (rng.nextDouble() > (p.listed ? 0.5 : 0.07)) continue;
        final amount = ((p.value * (1.0 + rng.nextDouble() * 0.35)) * 10).round() / 10;
        final buyers = [
          ...others.where((t) => t.budget >= amount && p.overall >= t.strength - 6),
          ...worldBuyers(p, amount),
        ];
        if (buyers.isEmpty) continue;
        final club = buyers[rng.nextInt(buyers.length)];
        offers.add(Offer(p, club.name, max(0.1, amount), 1));
        news.insert(0, '⚡ عرض اللحظة الأخيرة من ${club.name} لشراء ${p.name}: ${money1(amount)} (ينتهي بإغلاق السوق)');
        made++;
      }
    }
    // الأندية الأخرى تكثّف صفقاتها
    _aiTransfers();
    _aiTransfers();
    news.insert(0, '📰 صفقات اللحظة الأخيرة تتوالى بين الأندية');
  }

  /// أندية مفلسة تبيع نجومها لتغطية العجز (تصل لأغنى الأندية)
  void _distressSales() {
    final pool = teams.where((t) => t != user).toList();
    if (pool.length < 6 || rng.nextDouble() > 0.35) return;
    final poor = pool.where((t) => t.budget < 3 && t.squad.length > 20).toList();
    if (poor.isEmpty) return;
    final from = poor[rng.nextInt(poor.length)];
    final c = from.squad.where((p) => !p.onLoan && !p.filler && p.value >= 4).toList()..sort((a, b) => b.value.compareTo(a.value));
    if (c.isEmpty) return;
    final p = c.first;
    final buyers = pool.where((t) => t != from && t.budget >= p.value * 1.1 && t.squad.length < 28).toList()..sort((a, b) => b.budget.compareTo(a.budget));
    if (buyers.isEmpty) return;
    final to = buyers[rng.nextInt(min(3, buyers.length))];
    _moveAi(p, from, to, ((p.value * (0.8 + rng.nextDouble() * 0.2)) * 10).round() / 10, distress: true);
  }

  /// تنفيذ انتقال بين ناديين غير المستخدم، مع نسبة البيع اللاحق لنادي المستخدم إن وُجدت
  /// دولة دوري الفريق (لسلّم الأجور وأثر الانتقال بين الدوريات)
  String? countryOfTeam(Team t) {
    if (t == user || teams.contains(t) || upper.contains(t) || lower.contains(t)) return country.isEmpty ? null : country;
    for (final e in wTeams.entries) {
      if (e.value.containsValue(t)) {
        for (final l in wLeagues) {
          if (l.id == e.key) return l.country;
        }
      }
    }
    return null;
  }

  void _moveAi(Player p, Team from, Team to, double fee, {bool distress = false}) {
    from.squad.remove(p);
    final nc = countryOfTeam(to);
    if (nc != null && nc.isNotEmpty) {
      p.ctry0 ??= p.ctry ?? nc;
      p.ctry = nc;
    }
    _startAdapt(p, to);
    to.squad.add(p..contract = 2 + rng.nextInt(3));
    from.budget += fee;
    to.budget -= fee;
    from.repairLineup();
    to.autoPick();
    final inMarket = market.any((x) => x.id == p.id);
    market.removeWhere((x) => x.id == p.id);
    final so = sellOns.remove('${p.id}');
    if (so != null && fee > 0) {
      final cut = max(0.1, (fee * so * 10).round() / 10);
      user.budget += cut;
      fin.add('sales', cut, note: 'نسبة بيع لاحق: ${p.name} إلى ${to.name}');
      news.insert(0, '💸 استلمت ${money1(cut)} نسبة بيع لاحق من انتقال ${p.name} إلى ${to.name}');
    }
    news.insert(0, distress
        ? '🆘 ${from.name} يبيع ${p.name} إلى ${to.name} (${money1(fee)}) لتغطية العجز'
        : inMarket
            ? '🏃 سبقك ${to.name} إلى ضم ${p.name} من ${from.name} (${money1(fee)})'
            : '🔁 ${p.name} ينتقل من ${from.name} إلى ${to.name} (${money1(fee)})');
  }

  /// لاعبون أحرار في بداية اللعبة: من اللاعبين الحقيقيين الذين لا يضمنون مكاناً أساسياً
  void _seedFreeAgents() {
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user || t.squad.length < 22 || rng.nextDouble() > 0.35) continue;
      final sorted = [...t.squad]..sort((a, b) => b.overall.compareTo(a.overall));
      final c = sorted.skip(8).where((p) => p.age >= 27 && p.overall >= 58 && !p.filler && !p.onLoan).toList();
      if (c.isEmpty) continue;
      final p = c[rng.nextInt(c.length)];
      t.squad.remove(p);
      _release(p);
      if (freeAgents.length >= 60) break;
    }
  }

  /// المركز الذي يحتاجه النادي أكثر (نقص عددي ثم أضعف خط)
  Pos? _needOf(Team t) {
    const minimum = {Pos.gk: 2, Pos.def: 6, Pos.mid: 6, Pos.att: 4};
    for (final e in minimum.entries) {
      if (t.squad.where((p) => p.pos == e.key && !p.onLoan).length < e.value) return e.key;
    }
    Pos? worst;
    var gap = 0.0;
    for (final pos in Pos.values) {
      final xs = t.squad.where((p) => p.pos == pos).map((p) => p.overall).toList()..sort((a, b) => b.compareTo(a));
      if (xs.isEmpty) continue;
      final k = switch (pos) { Pos.gk => 1, Pos.def => 4, Pos.mid => 3, Pos.att => 3 };
      final avg = xs.take(k).reduce((a, b) => a + b) / min(k, xs.length);
      final g = t.strength - avg;
      if (g > gap) {
        gap = g;
        worst = pos;
      }
    }
    return gap >= 3 ? worst : null;
  }

  /// ذكاء الأندية: كل ناقل يبحث عن حاجته الفعلية، ويشتري من يناسب ميزانيته ومستواه، أو يوقّع حراً
  void _aiTransfers() {
    final pool = teams.where((t) => t != user).toList();
    if (pool.length < 4) return;
    final n = rng.nextDouble() < 0.5 ? 3 : 2;
    final byStr = [...pool]..sort((a, b) => b.strength.compareTo(a.strength));
    for (var i = 0; i < n; i++) {
      // الأغنى أكثر نشاطاً في الشراء
      final w = [...pool]..sort((a, b) => b.budget.compareTo(a.budget));
      final to = rng.nextDouble() < 0.5 ? w[rng.nextInt(max(1, w.length ~/ 3))] : pool[rng.nextInt(pool.length)];
      if (to.squad.length >= 28) continue;
      final need = _needOf(to);
      if (need == null) continue;
      final ambitious = byStr.indexOf(to) < 5;
      // أولاً: لاعب حر مناسب (بلا مقابل)
      final fa = freeAgents.where((p) => p.pos == need && p.overall >= to.strength - 6).toList()
        ..sort((a, b) => b.overall.compareTo(a.overall));
      if (fa.isNotEmpty && rng.nextDouble() < 0.6) {
        final p = fa.first;
        freeAgents.remove(p);
        market.removeWhere((x) => x.id == p.id);
        p
          ..free = false
          ..contract = 1 + rng.nextInt(3);
        to.squad.add(p);
        if (p.overall >= 66) news.insert(0, '✍️ ${to.name} يوقّع مع ${p.name} حراً');
        to.autoPick();
        continue;
      }
      // ثانياً: شراء من نادٍ آخر
      final sellers = [...pool, if (ambitious) ...foreign.values, if (ambitious) ...upper]..shuffle(rng);
      Player? best;
      Team? from;
      for (final f in sellers.take(ambitious ? 10 : 6)) {
        if (f == to || f.squad.length <= 19) continue;
        final cnt = f.squad.where((p) => p.pos == need).length;
        for (final p in f.squad) {
          if (p.pos != need || p.onLoan || p.filler && p.overall < 60) continue;
          if (cnt <= (need == Pos.gk ? 2 : 4)) continue;
          if (p.overall < to.strength - 4 || p.overall > to.strength + (ambitious ? 12 : 7)) continue;
          if (p.value * 1.1 > to.budget * (ambitious ? 0.85 : 0.6)) continue;
          if (best == null || p.overall > best.overall) {
            best = p;
            from = f;
          }
        }
      }
      if (best == null || from == null) continue;
      final fee = (best.value * (0.9 + rng.nextDouble() * 0.4) * 10).round() / 10;
      _moveAi(best, from, to, fee);
    }
    if (news.length > 150) news.removeRange(150, news.length);
  }

  String? sell(Player p) {
    if (p.onLoan) return 'لا يمكن بيع لاعب معار';
    if (!windowOpen) return _closedMsg;
    if (user.squad.length <= 16) return 'يجب ألا يقل عدد اللاعبين عن 16';
    if (p.pos == Pos.gk && user.squad.where((x) => x.pos == Pos.gk).length <= 2) {
      return 'تحتاج إلى حارسين على الأقل';
    }
    final price = sellPrice(p);
    user.squad.remove(p);
    user.repairLineup();
    user.budget += price;
    fin.add('sales', price, note: 'بيع ${p.name}');
    news.insert(0, '💰 بعت ${p.name} مقابل ${price.toStringAsFixed(1)}M');
    logOp('بيع ${p.name} (+${money1(price)})');
    unawaited(save());
    notifyListeners();
    return null;
  }

  String? renew(Player p) {
    final cost = renewCost(p);
    if (cost > user.budget) return 'الميزانية غير كافية';
    user.budget -= cost;
    fin.add('renewals', cost, note: 'تجديد عقد ${p.name}');
    p.contract = 3;
    p.preClub = null;
    news.insert(0, '✍️ جدّدت عقد ${p.name} لـ 3 سنوات');
    logOp('تجديد عقد ${p.name} 3 سنوات (-${money1(cost)})');
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── المنشآت (مشاريع الإنشاء في facilities_logic.dart) ─────────
  double upgradeCost(int level) => 6.0 + 6.0 * level;

  String money1(double v) => '${v.toStringAsFixed(1)}M';

  // ───────── الديون والعقود ─────────
  static const maxDebt = 30.0;

  double get squadValue => user.squad.fold(0.0, (a, p) => a + p.value);

  String? takeLoan(double amount) {
    if (fin.debt + amount > maxDebt) return 'سقف الديون ${maxDebt.toStringAsFixed(0)}M';
    user.budget += amount;
    fin.debt += amount;
    news.insert(0, '🏦 اقترضت ${money1(amount)} (فائدة أسبوعية 0.4%)');
    unawaited(save());
    notifyListeners();
    return null;
  }

  String? repay(double amount) {
    final a = min(amount, fin.debt);
    if (a <= 0) return 'لا توجد ديون';
    if (a > user.budget) return 'الميزانية غير كافية';
    user.budget -= a;
    fin.debt -= a;
    if (fin.debt < 0.05) fin.debt = 0;
    news.insert(0, '✅ سدّدت ${money1(a)} من الديون');
    unawaited(save());
    notifyListeners();
    return null;
  }

  double releaseCost(Player p) => max(0.1, (p.wage * 10 * p.contract * 10).round() / 10);

  String? release(Player p) {
    if (user.squad.length <= 16) return 'يجب ألا يقل عدد اللاعبين عن 16';
    if (p.pos == Pos.gk && user.squad.where((x) => x.pos == Pos.gk).length <= 2) {
      return 'تحتاج إلى حارسين على الأقل';
    }
    final cost = releaseCost(p);
    if (cost > user.budget) return 'الميزانية غير كافية للتعويض';
    user.budget -= cost;
    fin.add('severance', cost, note: 'إنهاء عقد ${p.name}');
    user.squad.remove(p);
    user.repairLineup();
    news.insert(0, '📄 أنهيت عقد ${p.name} (تعويض ${money1(cost)})');
    logOp('إنهاء عقد ${p.name} (-${money1(cost)})');
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── نهاية الموسم ─────────
  /// تطور اللاعب الموسمي: منحنى عمري حسب المركز + عامل نمو فردي خفي + الأداء والتدريب
  // ───────── أرضية الملعب ─────────
  int _pitchCd = 0; // أسابيع حتى تتاح الصيانة مجدداً
  static const pitchMaintCost = 0.2;

  String get pitchLabel => user.pitch >= 85 ? 'ممتازة' : (user.pitch >= 70 ? 'جيدة' : (user.pitch >= 50 ? 'متهالكة' : 'سيئة جداً'));
  int get pitchCooldown => _pitchCd;

  /// ترميم أسبوعي: يتحسن العشب مع مستوى المنشآت (الملعب) ويتراجع بالمباريات (في _record)
  void _pitchTick() {
    user.pitch = min(100, user.pitch + 2.0 + 1.2 * max(0, user.stadium - 1)).toDouble();
    if (_pitchCd > 0) _pitchCd--;
  }

  /// صيانة العشب: ترفع الجودة 25 نقطة بتكلفة، مرة كل 4 أسابيع
  String? maintainPitch() {
    if (_pitchCd > 0) return 'الصيانة متاحة بعد $_pitchCd أسابيع';
    if (user.pitch >= 95) return 'الأرضية في حالة ممتازة أصلاً';
    if (user.budget < pitchMaintCost) return 'الميزانية لا تكفي للصيانة';
    user.budget -= pitchMaintCost;
    user.pitch = min(100, user.pitch + 25).toDouble();
    _pitchCd = 4;
    news.insert(0, '🌱 أجرى فريق الصيانة ترميماً لعشب الملعب (-${pitchMaintCost.toStringAsFixed(1)}M)');
    notifyListeners();
    return null;
  }

  // ───────── رخصة المدرب: خبرة ونقاط تُصرف على مزايا ─────────
  int mgrXp = 0;
  static const xpLevels = [0, 100, 280, 560, 950, 1500, 2200, 3100, 4300, 5800];
  static const maxPerkRank = 3;
  static const perkDefs = <String, (String, String)>{
    'sp': ('خبير الكرات الثابتة', 'يرفع فرصة تسجيل ركلات الجزاء والحرة'),
    'youth': ('مطوّر المواهب', 'يسرّع نمو اللاعبين حتى 23 سنة'),
    'negot': ('مفاوض بارع', 'يخفض سعر شراء اللاعبين'),
    'motiv': ('محفّز اللاعبين', 'يرفع معنويات الفريق أسبوعياً'),
    'fit': ('خبير اللياقة', 'يسرّع تعافي اللاعبين'),
    'tact': ('عقل تكتيكي', 'يرفع الألفة التكتيكية أسرع مع الاستقرار'),
  };

  int get mgrLevel {
    var l = 1;
    for (var i = 1; i < xpLevels.length; i++) {
      if (mgrXp >= xpLevels[i]) l = i + 1;
    }
    return l;
  }

  /// (خبرة المستوى الحالي، المطلوب للتالي) أو null في المستوى الأقصى
  (int, int)? get mgrNext {
    final l = mgrLevel;
    if (l >= xpLevels.length) return null;
    return (mgrXp - xpLevels[l - 1], xpLevels[l] - xpLevels[l - 1]);
  }

  int get perkPointsSpent => user.perks.values.fold(0, (a, b) => a + b);
  int get perkPoints => max(0, mgrLevel - 1 - perkPointsSpent);

  String? spendPerk(String k) {
    if (!perkDefs.containsKey(k)) return 'ميزة غير معروفة';
    if (user.perk(k) >= maxPerkRank) return 'وصلت الميزة إلى أقصى رتبة';
    if (perkPoints <= 0) return 'لا توجد نقاط متاحة: ارفع مستواك بالفوز والإنجازات';
    user.perks[k] = user.perk(k) + 1;
    notifyListeners();
    return null;
  }

  void _gainXp(int x) {
    final before = mgrLevel;
    mgrXp += x;
    if (mgrLevel > before) news.insert(0, '🎖️ ارتقيت إلى مستوى المدرب $mgrLevel! لديك نقطة جديدة لتطوير مزاياك');
  }

  /// خبرة نهاية الموسم بحسب الترتيب
  void _managerSeasonXp(int pos, int n) {
    final x = pos == 1 ? 160 : (pos <= 3 ? 80 : (pos <= n / 2 ? 35 : 10));
    _gainXp(x);
  }

  // ───────── الإرشاد: لاعب قديم يوجّه موهبة شابة ─────────
  static const maxMentorships = 3;

  /// مرشد اللاعب إن وُجد وكان ما زال في الفريق
  Player? mentorOf(Player p) {
    final id = user.mentors[p.id];
    if (id == null) return null;
    for (final x in user.squad) {
      if (x.id == id) return x;
    }
    return null;
  }

  /// الشاب الذي يرشده هذا اللاعب
  Player? menteeOf(Player p) {
    for (final e in user.mentors.entries) {
      if (e.value == p.id) {
        for (final x in user.squad) {
          if (x.id == e.key) return x;
        }
      }
    }
    return null;
  }

  /// يصلح المرشد لشابّ: عمره 29+ وتقييمه 62+ وليس مرشداً لغيره ولا مُرشَداً
  bool canMentor(Player mentor, Player mentee) =>
      mentor.id != mentee.id &&
      mentor.age >= 29 &&
      mentor.overall >= 62 &&
      !mentor.onLoan &&
      menteeOf(mentor) == null &&
      !user.mentors.containsKey(mentor.id) &&
      mentor.pos == mentee.pos;

  String? assignMentor(Player mentee, Player mentor) {
    if (mentee.age > 21) return 'الإرشاد للاعبين حتى عمر 21';
    if (user.mentors.length >= maxMentorships && !user.mentors.containsKey(mentee.id)) return 'الحد الأقصى $maxMentorships علاقات إرشاد';
    if (!canMentor(mentor, mentee)) return 'هذا اللاعب لا يصلح مرشداً (29+ عاماً وفي المركز نفسه وتقييم 62+)';
    user.mentors[mentee.id] = mentor.id;
    notifyListeners();
    return null;
  }

  void removeMentor(Player mentee) {
    user.mentors.remove(mentee.id);
    notifyListeners();
  }

  /// معامل نمو الشاب بوجود مرشد: 1.12 عادي، 1.2 إن كان المرشد قائداً أو محترفاً
  double mentorFactor(Player p) {
    final yf = p.age <= 23 ? 1 + 0.06 * user.perk('youth') : 1.0;
    final m = mentorOf(p);
    if (m == null) return yf;
    return yf * (m.trait == 'قائد' || m.trait == 'محترف' ? 1.2 : 1.12);
  }

  /// نهاية الموسم: ينتهي الإرشاد إن كبر الشاب أو رحل المرشد، وقد يتأثر طبع المتقلب بمرشد قدوة
  void _mentorSeasonEnd() {
    for (final id in [...user.mentors.keys]) {
      final mentee = user.squad.where((x) => x.id == id).firstOrNull;
      final mentor = mentee == null ? null : mentorOf(mentee);
      if (mentee == null) {
        user.mentors.remove(id);
        continue;
      }
      if (mentor == null) {
        user.mentors.remove(id);
        news.insert(0, '🎓 انتهى إرشاد ${mentee.name} لرحيل مرشده');
        continue;
      }
      if (mentee.trait == 'متقلب' && (mentor.trait == 'قائد' || mentor.trait == 'محترف') && rng.nextDouble() < 0.35) {
        mentee.traitOverride = 'محترف';
        news.insert(0, '🎓 تأثر ${mentee.name} بمرشده ${mentor.name} وصار لاعباً محترفاً');
      }
      if (mentee.age >= 22) {
        user.mentors.remove(id);
        news.insert(0, '🎓 أنهى ${mentee.name} فترة الإرشاد مع ${mentor.name} وقد نضج');
      }
    }
  }

  void _develop(Player p, int form, int train, [double mentor = 1.0]) {
    final gf = 0.7 + ((p.id * 2654435761) & 0xFF) / 255 * 0.8; // 0.7 – 1.5
    final peak = switch (p.pos) { Pos.gk => 30, Pos.def => 28, Pos.mid => 27, Pos.att => 26 };
    final playing = p.apps >= 18 ? 1 : (p.apps < 5 ? -1 : 0);
    if (p.age <= peak - 2) {
      final gap = p.potential - p.overall;
      if (gap > 0) {
        final rate = p.age <= 21 ? 0.32 : (p.age <= 24 ? 0.24 : 0.14);
        final tf = p.trait == 'محترف' ? 1.15 : p.trait == 'متقلب' ? 0.92 : 1.0;
        final g = (gap * rate * gf * tf * mentor + playing * 0.8 + form * 0.7 + train * 0.6 + rng.nextDouble() * 1.6 - 0.4).round();
        _grow(p, max(0, min(g, gap)));
      }
      if (p.age <= 23) {
        if (form > 0 && p.apps >= 15 && rng.nextDouble() < 0.35 * gf) p.potential = min(95, p.potential + 1);
        if ((form < 0 || p.apps < 3) && rng.nextDouble() < 0.3) p.potential = max(p.overall, p.potential - 1);
      }
    } else if (p.age <= peak + 2) {
      if (form > 0 && p.overall < p.potential + 2 && rng.nextDouble() < 0.5) _grow(p, 1);
      if (form < 0 && rng.nextDouble() < 0.5) _grow(p, -1);
    } else {
      final yrs = p.age - (peak + 2);
      final d = ((0.8 + yrs * 0.5) * (2.0 - gf) + rng.nextDouble() * 1.4 - 0.5 - (form > 0 ? 1 : 0)).round();
      _grow(p, -max(0, d));
      p.potential = max(p.overall, p.potential - 1);
    }
    if (p.potential < p.overall) p.potential = p.overall;
  }

  bool _retires(Player p) {
    final start = p.pos == Pos.gk ? 36 : 33;
    if (p.age < start) return false;
    if (p.age >= 40) return true;
    var pr = (p.age - start + 1) * 0.13 + (p.overall < 58 ? 0.15 : 0);
    if (p.overall >= 78) pr -= 0.1;
    return rng.nextDouble() < pr;
  }

  /// يُطلق لاعب حقيقي إلى سوق الأحرار
  void _release(Player p) {
    p
      ..free = true
      ..club = null
      ..listed = false
      ..contract = 0
      ..onLoan = false;
    freeAgents.add(p);
  }

  /// الأحرار القدامى يكبرون ويتطورون ويعتزلون مثل غيرهم
  void _ageFreeAgents() {
    for (final p in [...freeAgents]) {
      p.age++;
      p.apps = 0;
      p.rated = 0;
      p.ratingSum = 0;
      _develop(p, 0, 0);
      if (_retires(p)) {
        if (p.overall >= 55) {
          rebirth(rng, p);
          p..free = true..contract = 0;
        } else {
          freeAgents.remove(p);
        }
      } else if (p.age >= 31 && p.overall < 60) {
        freeAgents.remove(p);
      }
    }
  }

  /// نُبقي أفضل 90 حراً فقط
  void _trimFreeAgents() {
    freeAgents.sort((a, b) => (b.overall + b.potential * 0.3).compareTo(a.overall + a.potential * 0.3));
    if (freeAgents.length > 90) freeAgents.removeRange(90, freeAgents.length);
  }

  void _grow(Player p, int d) {
    int c(int v) => (v + d).clamp(20, 95).toInt();
    switch (p.pos) {
      case Pos.gk:
        p.gk = c(p.gk);
      case Pos.def:
        p.def = c(p.def);
        p.pas = c(p.pas);
      case Pos.mid:
        p.pas = c(p.pas);
        p.atk = c(p.atk);
        p.def = c(p.def);
      case Pos.att:
        p.atk = c(p.atk);
        p.pas = c(p.pas);
    }
  }

  void _topUp(Team t) => topUpSquad(t, rng);

  /// أكاديمية النادي: تُخرّج مواهب شابة كل موسم بحسب مستواها
  /// فئة الأكاديمية حسب المستوى
  static String academyTier(int lvl) => const ['', 'برونزية', 'فضية', 'ذهبية', 'بلاتينية', 'نخبة'][lvl.clamp(1, 5)];

  /// احتمال ظهور موهبة نادرة (جوهرة) في كل دفعة
  static double wonderChance(int lvl) => 0.02 + 0.03 * lvl;

  void academyIntakeForTest() => _academyIntake();

  void _academyIntake() {
    final lvl = user.academy.clamp(1, 5);
    final n = (rng.nextDouble() < 0.5 + 0.1 * lvl ? 1 : 0) + (lvl >= 3 && rng.nextDouble() < 0.5 ? 1 : 0) + (lvl >= 5 ? 1 : 0);
    for (var i = 0; i < n && user.squad.length < 30; i++) {
      final pos = Pos.values[rng.nextInt(Pos.values.length)];
      final age = 16 + rng.nextInt(3);
      final wonder = rng.nextDouble() < wonderChance(lvl);
      final ov = 40 + lvl * 2 + rng.nextInt(7) + (wonder ? 8 : 0);
      final p = makePlayer(rng, pos, ov, age, preferNat: dominantNat(user.squad.map((q) => q.nat)));
      p
        ..potential = wonder ? 90 + rng.nextInt(7) : min(92, ov + 14 + lvl * 4 + rng.nextInt(12))
        ..contract = 3
        ..club = user.name;
      user.squad.add(p);
      news.insert(0, wonder
          ? '💎 جوهرة نادرة من أكاديمية ${academyTier(lvl)}: ${p.name} (${p.age} سنة) — إمكانات ${p.potential}!'
          : '🎓 تخرّج من أكاديميتك ${p.name} (${p.age} سنة) — موهبة بإمكانات ${p.potential}');
    }
  }

  void startNewSeason() {
    friendliesLeft = 3;
    intlDone = 0;
    clubRkBase.clear();
    fanHist.add(fans);
    if (fanHist.length > 12) fanHist.removeAt(0);
    final pos = position;
    final finalTable = table;
    // معامل الدول يُحدَّث بنتائج هذا الموسم القارية، ثم تُعاد مقاعد الموسم القادم (دولتا الأداء الأوروبي تكسبان مقعداً)
    final slotsBefore = realWorld && div == 1 ? [userSlots, userSlotsEl, userSlotsCo] : null;
    coefBook.closeSeason();
    if (slotsBefore != null && country.isNotEmpty) {
      userSlots = max(1, continentalSlots(country));
      userSlotsEl = europaSlots(country);
      userSlotsCo = conferenceSlots(country);
      if (userSlots != slotsBefore[0] || userSlotsEl != slotsBefore[1] || userSlotsCo != slotsBefore[2]) {
        news.insert(0, '🌍 معامل الاتحاد القاري تغيّر: مقاعد دولتك الآن $userSlots في ${confedOf(country).cl}');
      }
    }
    _managerSeasonXp(pos, finalTable.length);
    // الدوريات اللاتينية: البطل يُحسم بتصفيات نهائية بعد الموسم العادي
    final spec = realWorld && div == 1 ? kPlayoffSpecs[country] : null;
    Team? ligT;
    String ligNote = '';
    if (spec != null && finalTable.length >= 10) {
      final r = runPlayoff([for (var i = 0; i < finalTable.length; i++) i], spec, (i) => finalTable[i].strength, (i) => finalTable[i].name, rng);
      ligT = finalTable[r.champion];
      ligNote = '${ligT.name} (${finalTable[r.runnerUp].name})';
      final myIdx = finalTable.indexOf(user);
      if (myIdx >= 0 && myIdx < 10) {
        news.insert(0, r.field.contains(myIdx) ? '⚔️ ${spec.name}: تأهلت إلى الأدوار الإقصائية — البطل ${ligT.name}' : '⚔️ ${spec.name}: ودّعت في الملحق — البطل ${ligT.name}');
      } else {
        news.insert(0, '🏆 بطل ${spec.name}: ${ligT.name}');
      }
      for (final l in r.log) {
        ligLog.add(l);
      }
      if (ligLog.length > 40) ligLog.removeRange(0, ligLog.length - 40);
    }
    final champT = ligT ?? finalTable.first;
    final runnerT = finalTable.length > 1 ? finalTable[1] : finalTable.first;
    final cupWinner = domestic?.champion;
    final cupT = cupWinner == null ? null : team(cupWinner);
    final qualT = realWorld ? _qualifiers(finalTable, cupT) : finalTable.take(3).toList();
    final aw = _seasonAwards(pos);
    _recordSeason(pos, aw, champ: ligT, ligNote: ligNote);
    _worldSeasonEnd();
    this._worldLeaguesSeasonEnd();
    _ffpReview();
    fin.season.clear();
    compStats.clear();
    compNames.clear();
    for (final p in user.squad.where((p) => p.onLoan).toList()) {
      if (p.obligation && p.optionFee != null) {
        user.budget -= p.optionFee!;
        fin.add('purchases', p.optionFee!, note: 'إلزامية شراء ${p.name}');
        news.insert(0, '📝 فُعّلت إلزامية شراء ${p.name} (${money1(p.optionFee!)})');
        p
          ..onLoan = false
          ..optionFee = null
          ..obligation = false
          ..contract = 3;
        continue;
      }
      p.optionFee = null;
      user.squad.remove(p);
      news.insert(0, '↩️ عاد المعار ${p.name} إلى ناديه');
    }
    if (loanedOut.isNotEmpty) {
      for (final p in loanedOut) {
        // الشاب المعار ينمو بحسب دقائقه الفعلية مع ناديه
        settleLoan(p);
        user.squad.add(p);
        news.insert(0, '↩️ عاد ${p.name} من الإعارة');
      }
      loanedOut.clear();
    }
    _academyIntake();
    offers.clear();
    if (boardPledge) {
      if (pos <= 3) {
        confidence = min(100, confidence + 10);
        news.insert(0, '🤝 وفيت بتعهدك للإدارة بإنهاء الدوري ضمن الثلاثة الأوائل');
      } else {
        confidence = max(0, confidence - 10);
        news.insert(0, '😠 أخلفت تعهدك للإدارة، وثقتهم بك تراجعت');
      }
      boardPledge = false;
    }
    if (pos == 1) {
      // بطل الدوري: ثقة كبيرة ولا تقل عن مستوى مريح
      confidence = max(min(100, confidence + 15), 72);
      news.insert(0, '🏛️ الإدارة تشيد ببطولتك للدوري وترفع ثقتها بك');
    }
    if (pos <= objective) {
      confidence = min(100, confidence + 12);
      user.budget += 2;
      fin.add('prize', 2, note: 'مكافأة تحقيق هدف الإدارة (المركز $pos)');
      news.insert(0, '🎯 حققت هدف الإدارة (المركز $pos)! مكافأة 2.0M');
    } else {
      confidence = max(0, confidence - (pos > objective + 2 ? 15 : 10));
      news.insert(0, '😕 لم تحقق هدف الإدارة (المركز $pos بدل $objective)');
    }
    evaluateBoardGoals();
    // جوائز الدوري الواقعية: مبلغ ثابت لكل مركز (الاستحقاق الرياضي) يكبر مع مستوى الدوري ودرجته
    final prize = max(0.0, (teams.length - pos + 1) * 2.4 * 20 / teams.length) * leagueMoneyF * divFactor;
    user.budget += prize;
    fin.add('prize', prize, note: '$leagueName — جائزة المركز $pos');
    news.insert(0, '🏆 أنهيت الموسم $season في المركز $pos — جائزة ${prize.toStringAsFixed(1)}M');

    _ageFreeAgents();
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      for (final p in [...t.squad]) {
        if (t == user) {
          p
            ..sOv = p.overall
            ..sVal = p.value;
        }
        p.age++;
        p.contract--;
        if (p.contract > 0) p.preClub = null;
        p.trainGain = 0;
        p.awardBoost *= 0.6;
        final played = p.apps >= 15;
        final form = p.rated == 0 ? 0 : (p.avgRating >= 7.2 ? 1 : (p.avgRating <= 6.3 && played ? -1 : 0));
        final o0 = p.overall;
        _develop(p, form, t == user && user.trainingLvl >= 3 ? 1 : 0, t == user ? mentorFactor(p) : 1.0);
        if (p.apps > 0) {
          p.career.add({
            's': season,
            'o': o0,
            't': t.name,
            'a': p.apps,
            'g': p.goals,
            'as': p.assists,
            'r': double.parse(p.avgRating.toStringAsFixed(2)),
          });
          if (p.career.length > 12) p.career.removeAt(0);
        }
        p.ratingSum = 0;
        p.rated = 0;
        p.fitness = 100;
        p.morale = 70;
        p.load = 0;
        p.injuredWeeks = max(0, p.injuredWeeks - 12);
        p.suspendedMatches = 0;
        if (t == user && p.goalBonus > 0 && p.goals + p.assists > 0) {
          final pay = p.goalBonus * (p.goals + p.assists);
          user.budget -= pay;
          fin.add('renewals', pay, note: 'مكافأة أهداف ${p.name}');
          news.insert(0, '💵 دفعت ${money1(pay)} مكافأة أهداف لـ${p.name} (${p.goals + p.assists} مساهمة)');
        }
        p.goals = 0;
        p.assists = 0;
        p.apps = 0;
        p.yellows = 0;
        if (_retires(p)) {
          t.squad.remove(p);
          if (t == user) news.insert(0, '👋 اعتزل ${p.name}');
          if (!p.filler && p.overall >= 55) {
            rebirth(rng, p);
            if (t != user && t.squad.length < 27) {
              t.squad.add(p);
            } else {
              p..free = true..contract = 0;
              freeAgents.add(p);
            }
          }
        } else if (p.contract <= 0) {
          if (t == user) {
            t.squad.remove(p);
            final dest = p.preClub == null ? null : clubNamed(p.preClub!);
            if (dest != null && dest.id != -1 && !p.filler && !p.onLoan) {
              p
                ..free = false
                ..onLoan = false
                ..preClub = null
                ..contract = 2 + rng.nextInt(3);
              dest.squad.add(p);
              news.insert(0, '📤 انتهى عقد ${p.name} وانضم مجاناً إلى ${dest.name} (اتفاق ما قبل العقد)');
            } else {
              news.insert(0, '📤 انتهى عقد ${p.name} ورحل عن النادي');
              if (!p.filler && !p.onLoan) _release(p);
            }
          } else if (p.filler || p.age <= 28 || rng.nextDouble() < 0.7) {
            p.contract = 1 + rng.nextInt(4);
          } else {
            t.squad.remove(p);
            if (!p.filler && p.overall >= 55) _release(p);
          }
        }
      }
      _topUp(t);
      t.played = 0;
      t.form = [];
      t.won = 0;
      t.drawn = 0;
      t.lost = 0;
      t.gf = 0;
      t.ga = 0;
      t.penalty = 0;
      if (t == user) {
        t.repairLineup();
      } else {
        t.autoPick();
      }
    }

    _trimFreeAgents();
    rivalSeasonBoost();
    final divBefore = div;
    _movePyramid(finalTable, pos);
    sponsorSeasonEnd(pos, divBefore);
    this._contractExpiry();
    this._applyPendingJob();
    jobOffers.clear();
    season++;
    week = 0;
    dayCursor = 0;
    missions.clear();
    if (pointsPenaltyNext > 0) {
      user.penalty = pointsPenaltyNext;
      news.insert(0, '⛔ خصم $pointsPenaltyNext نقاط من رصيدك بسبب مخالفة اللعب المالي النظيف');
      pointsPenaltyNext = 0;
    }
    _genSponsorOffers();
    _mentorSeasonEnd();
    _enforceRegistration();
    seasonOver = false;
    roundResults.clear();
    publishAllValues('بداية الموسم الجديد');
    valUpdPlayed = 0;
    _buildFixtures();
    final qualIds = qualT.every(teams.contains) ? [for (final t in qualT) t.id] : null;
    _setupCups(qualIds);
    if (div == 1 && teams.contains(champT) && teams.contains(runnerT) && (cupT == null || teams.contains(cupT))) {
      _setupSuper(champT.id, cupT?.id, runnerT.id);
    } else {
      superCup = null;
    }
    _setupWorldCups();
    this.worldClubTable();
    market = _scoutedMarket();
    ceremony = null;
    _setObjective();
    _takeoverTick();
    _checkSack();
    _advanceCups();
    snapBoardGoals();
    news.insert(0, '📋 هدف الإدارة للموسم $season: المركز $objective أو أفضل، ومالي: الرواتب ≤ 85% من الإيرادات، وشباب: $youthNeed لاعبين ≤21 سنة يلعبون $youthMinApps مباريات');
    unawaited(save());
    notifyListeners();
  }

  // ───────── الصعود والهبوط بين الدرجات ─────────
  int _pois(double l) {
    final lim = exp(-l);
    var k = 0;
    var p = 1.0;
    do {
      k++;
      p *= rng.nextDouble();
    } while (p > lim);
    return k - 1;
  }

  /// محاكاة سريعة لموسم دوري لا يلعبه المستخدم، وإرجاع ترتيبه النهائي
  List<Team> _quickRank(List<Team> ts) {
    final pts = <Team, int>{for (final t in ts) t: 0};
    final gd = <Team, int>{for (final t in ts) t: 0};
    for (final h in ts) {
      for (final a in ts) {
        if (identical(h, a)) continue;
        final r = (h.strength / a.strength).clamp(0.6, 1.6).toDouble();
        final hg = _pois((1.45 * pow(r, 2.2) * 1.08).clamp(0.3, 4.0).toDouble());
        final ag = _pois((1.2 * pow(1 / r, 2.2) / 1.08).clamp(0.3, 4.0).toDouble());
        gd[h] = gd[h]! + hg - ag;
        gd[a] = gd[a]! + ag - hg;
        if (hg > ag) {
          pts[h] = pts[h]! + 3;
        } else if (hg < ag) {
          pts[a] = pts[a]! + 3;
        } else {
          pts[h] = pts[h]! + 1;
          pts[a] = pts[a]! + 1;
        }
      }
    }
    return [...ts]..sort((x, y) {
        final c = pts[y]!.compareTo(pts[x]!);
        if (c != 0) return c;
        final g = gd[y]!.compareTo(gd[x]!);
        return g != 0 ? g : y.strength.compareTo(x.strength);
      });
  }

  /// نهاية الموسم: يصعد أول الفرق من الدرجة الأدنى ويهبط آخر الفرق من الأعلى (وفي الاتجاه المعاكس)
  void _movePyramid(List<Team> finalTable, int pos) {
    final k = max(1, min(3, teams.length ~/ 6));
    final hasLow = lower.length >= k * 2;
    final hasUp = upper.length >= k * 2;
    if (!hasLow && !hasUp) return;
    final down = hasLow ? finalTable.sublist(finalTable.length - k) : <Team>[];
    final up = hasLow ? _quickRank(lower).take(k).toList() : <Team>[];
    final goUp = hasUp ? finalTable.take(k).toList() : <Team>[];
    final fall = hasUp ? _quickRank(upper).reversed.take(k).toList() : <Team>[];
    final mid = [...teams.where((t) => !down.contains(t) && !goUp.contains(t)), ...up, ...fall];
    final newUpper = [...upper.where((t) => !fall.contains(t)), ...goUp];
    final newLower = [...lower.where((t) => !up.contains(t)), ...down];
    final oldName = leagueName;
    if (goUp.contains(user)) {
      news.insert(0, '🔼 صعدت إلى $upperName! أنهيت الموسم في المركز $pos');
      confidence = min(100, confidence + 20);
      user.budget += 4;
      fin.add('prize', 4, note: 'مكافأة الصعود إلى الدرجة الأعلى');
      teams = newUpper;
      leagueName = upperName;
      lower = mid;
      lowerName = oldName;
      upper = [];
      upperName = '';
      div = max(1, div - 1);
    } else if (down.contains(user)) {
      news.insert(0, '🔽 هبطت إلى $lowerName بعد إنهاء الموسم في المركز $pos');
      confidence = max(0, confidence - 25);
      teams = newLower;
      leagueName = lowerName;
      upper = mid;
      upperName = oldName;
      lower = [];
      lowerName = '';
      div++;
    } else {
      teams = mid;
      upper = newUpper;
      lower = newLower;
      if (up.isNotEmpty || fall.isNotEmpty) {
        news.insert(0, '🔁 صعد ${up.map((t) => t.name).join('، ')} وهبط ${down.map((t) => t.name).join('، ')} في ${hasLow ? lowerName : upperName}');
      }
    }
    for (final l in [teams, upper, lower]) {
      for (var i = 0; i < l.length; i++) {
        l[i].id = i;
        l[i]
          ..played = 0
          ..won = 0
          ..drawn = 0
          ..lost = 0
          ..gf = 0
          ..ga = 0
          ..penalty = 0
          ..form = [];
      }
    }
    for (final t in teams) {
      if (t != user) t.autoPick(rotate: true);
    }
    _setObjective();
  }

  /// عند نزول ثقة الإدارة إلى الصفر يُقال المدرب
  void _checkSack() {
    if (confidence > 0) return;
    fired = true;
  }

  /// للاختبار فقط
  void checkSackForTest() => _checkSack();

  // ───────── البطولات (كأس محلي + بطولة قارية) ─────────
  /// المتأهلون قارياً من ترتيب الدوري: مراكز الأبطال ثم مقاعد الأوروبي/الثانية، وبطل الكأس المحلي يأخذ مقعده
  List<Team> _qualifiers(List<Team> tbl, Team? cupT, {int? eOver, int? cOver}) {
    final u = userSlots, e = eOver ?? userSlotsEl, c = cOver ?? userSlotsCo;
    final ucl = tbl.take(u).toList();
    final pool = tbl.skip(u).toList();
    final uel = <Team>[], uecl = <Team>[];
    final swiss = confedOf(country).swiss;
    if (swiss && e > 0 && cupT != null && pool.contains(cupT)) {
      uel.add(cupT);
      pool.remove(cupT);
    }
    while (uel.length < e && pool.isNotEmpty) {
      uel.add(pool.removeAt(0));
    }
    if (!swiss && c > 0 && cupT != null && pool.contains(cupT)) {
      uecl.add(cupT);
      pool.remove(cupT);
    }
    while (uecl.length < c && pool.isNotEmpty) {
      uecl.add(pool.removeAt(0));
    }
    return [...ucl, ...uel, ...uecl];
  }

  /// منطقة التأهل القاري لكل نادٍ في جدول الدوري: 0 أبطال، 1 أوروبي/ثانية، 2 مؤتمر (قبل حسم الكأس يبقى مقعده محجوزاً)
  Map<int, int> qualZones() {
    if (div != 1) return {};
    final tbl = table;
    final out = <int, int>{};
    if (!realWorld) {
      for (var i = 0; i < min(3, tbl.length); i++) {
        out[tbl[i].id] = 0;
      }
      return out;
    }
    final swiss = confedOf(country).swiss;
    final cw = domestic?.champion;
    final cupT = cw != null && cw < 1000 ? team(cw) : null;
    final pending = domestic != null && !domestic!.done;
    final q = _qualifiers(tbl, cupT, eOver: pending && swiss && userSlotsEl > 0 ? userSlotsEl - 1 : null, cOver: pending && !swiss && userSlotsCo > 0 ? userSlotsCo - 1 : null);
    for (var i = 0; i < q.length; i++) {
      out[q[i].id] = i < userSlots ? 0 : (i < userSlots + userSlotsEl - (pending && swiss && userSlotsEl > 0 ? 1 : 0) ? 1 : 2);
    }
    return out;
  }

  static int _pow2(int n) {
    var p = 1;
    while (p < n) {
      p *= 2;
    }
    return p;
  }

  void _setupCups(List<int>? qual) {
    final w = rounds.length;
    // أسابيع الأدوار: موزعة كالواقع على الموسم؛ كل بطولة قارية تلعب في الأسابيع نفسها (بأيام مختلفة)
    List<int> schedFrac(List<double> fr) {
      final out = <int>[];
      for (final f in fr) {
        var v = min(w - 2, (f * w).round());
        if (out.isNotEmpty && v <= out.last) v = out.last + 1;
        out.add(v);
      }
      return out;
    }

    List<int> sched(int r, int off) {
      final out = <int>[];
      for (var i = 0; i < r; i++) {
        var v = min(w - 2, ((i + 1) * w / (r + 1)).round() + off);
        if (out.isNotEmpty && v <= out.last) v = out.last + 1;
        out.add(v);
      }
      return out;
    }

    int log2c(int n) {
      var r = 0, p = 1;
      while (p < n) {
        p *= 2;
        r++;
      }
      return r;
    }

    domestic = Cup(
      key: 'dom',
      name: 'كأس الدوري',
      continental: false,
      schedule: sched(log2c(teams.length), 0),
      size: 2,
      alive: [for (final t in teams) t.id],
    );
    _draw(domestic!);

    if (!realWorld) {
      foreign.clear();
      const extraNames = ['سبارتا الشمال', 'فيورينتينا الهضاب', 'أنتويرب الميناء'];
      final extra = div > 1 ? extraNames.length : 0;
      for (var i = 0; i < foreignClubNames.length + extra; i++) {
        final nm = i < foreignClubNames.length ? foreignClubNames[i] : extraNames[i - foreignClubNames.length];
        foreign[1000 + i] = createTeam(rng, 1000 + i, nm, 3 + rng.nextInt(3));
      }
    }
    final take = realWorld ? userSlots + userSlotsEl + userSlotsCo : 3;
    final order = div > 1
        ? <int>[]
        : qual ?? [for (final t in ([...teams]..sort((a, b) => b.strength.compareTo(a.strength))).take(take)) t.id];
    final nU = realWorld ? userSlots : 3;
    final qU = order.take(nU).toList();
    final qE = realWorld ? order.skip(nU).take(userSlotsEl).toList() : <int>[];
    final qC = realWorld ? order.skip(nU + userSlotsEl).take(userSlotsCo).toList() : <int>[];

    var extraId = 1500;
    List<int> fill(List<int> uq, int lo, int n) {
      final alive = [...uq, ...foreign.keys.where((k) => k >= lo && k < lo + 100)];
      // ضمان العدد المطلوب بالضبط (قد ينقص الحقيقي أو يزيد)
      while (alive.length < n) {
        foreign[extraId] = createTeam(rng, extraId, 'نادٍ ضيف ${extraId - 1499}', 3);
        alive.add(extraId++);
      }
      if (alive.length > n) {
        final keep = alive.where(uq.contains).toList();
        final rest = alive.where((x) => !uq.contains(x)).toList()..sort((a, b) => team(b).strength.compareTo(team(a).strength));
        return [...keep, ...rest].take(n).toList();
      }
      return alive;
    }

    // مرحلة دوري (36 فريقاً، 8 أو 6 مباريات) ← ملحق ← دور الـ16 ← النهائي
    Cup swissCup(String key, String name, List<int> uq, int lo, int matches, List<double> fr) {
      final ids = fill(uq, lo, 36);
      final sorted = [...ids]..sort((a, b) => team(b).strength.compareTo(team(a).strength));
      final c = Cup(key: key, name: name, continental: true, schedule: schedFrac(fr), size: 36, alive: ids)
        ..kind = 2
        ..lpRounds = matches
        ..groups = [sorted];
      c.lpFx = swissFixtures(sorted, matches, rng);
      _draw(c);
      return c;
    }

    const grp7 = [0.10, 0.19, 0.28, 0.37, 0.46, 0.55, 0.66, 0.76, 0.86, 0.96]; // 6 جولات + دور الـ16 + ربع + نصف + نهائي
    // مجموعات من 4 فرق (16 أو 24 أو 32 مشاركاً حسب الاتحاد) ثم الإقصاء: أول وثاني كل مجموعة
    Cup groupCup(String key, String name, List<int> uq, int lo, int rounds, List<double> fr, {int n = 16}) {
      final ids = fill(uq, lo, n);
      final ng = n ~/ 4;
      final sorted = [...ids]..sort((a, b) => team(b).strength.compareTo(team(a).strength));
      final pots = [for (var k = 0; k < 4; k++) (sorted.sublist(k * ng, k * ng + ng)..shuffle(rng))];
      final c = Cup(key: key, name: name, continental: true, schedule: schedFrac(n > 16 ? grp7 : fr), size: n, alive: ids)
        ..kind = 1
        ..lpRounds = rounds
        ..groups = [
          for (var gI = 0; gI < ng; gI++) [for (final pot in pots) pot[gI]]
        ];
      _draw(c);
      return c;
    }

    const swiss8 = [0.10, 0.17, 0.24, 0.31, 0.38, 0.45, 0.52, 0.58, 0.66, 0.74, 0.82, 0.90, 0.96];
    const swiss6 = [0.12, 0.20, 0.28, 0.36, 0.44, 0.52, 0.66, 0.74, 0.82, 0.90, 0.96];
    const grp6 = [0.12, 0.22, 0.32, 0.42, 0.52, 0.62, 0.76, 0.88, 0.96];
    const grp3 = [0.14, 0.27, 0.40, 0.60, 0.76, 0.94];

    if (realWorld && confedOf(country).swiss) {
      continental = swissCup('con', 'دوري أبطال أوروبا', qU, 1000, 8, swiss8);
      europa = swissCup('uel', 'الدوري الأوروبي', qE, 1100, 8, swiss8);
      conference = swissCup('uecl', 'دوري المؤتمر الأوروبي', qC, 1200, 6, swiss6);
    } else if (realWorld) {
      final cf = confedOf(country);
      continental = groupCup('con', cf.cl, qU, 1000, 6, grp6, n: cf.sizeOf(0));
      europa = null;
      conference = groupCup('uecl', cf.second, qC, 1200, 6, grp6, n: cf.sizeOf(1));
    } else {
      continental = groupCup('con', 'دوري أبطال أوروبا', qU, 1000, 3, grp3);
      europa = null;
      conference = null;
    }
  }

  void _draw(Cup c) {
    if (c.inGroups) {
      c.byes = [];
      if (c.kind == 2) {
        c.ties = [for (final p in c.lpFx[c.round]) Tie(p[0], p[1])];
        return;
      }
      const pat = [
        [(0, 1), (2, 3)],
        [(0, 2), (3, 1)],
        [(3, 0), (1, 2)],
        [(1, 0), (3, 2)],
        [(2, 0), (1, 3)],
        [(0, 3), (2, 1)],
      ];
      c.ties = [
        for (final g in c.groups)
          for (final pr in pat[c.round]) Tie(g[pr.$1], g[pr.$2])
      ];
      return;
    }
    final ids = [...c.alive];
    c.size = _pow2(ids.length);
    final nb = c.size - ids.length;
    if (c.seeded) {
      // الملحق: الترتيب محفوظ؛ الأفضل يستضيف الأضعف
      c.byes = ids.take(nb).toList();
      final rest = ids.skip(nb).toList();
      c.ties = [for (var i = 0; i < rest.length ~/ 2; i++) Tie(rest[i], rest[rest.length - 1 - i])];
      return;
    }
    ids.sort((a, b) => team(b).strength.compareTo(team(a).strength));
    c.byes = ids.take(nb).toList();
    final rest = ids.skip(nb).toList()..shuffle(rng);
    c.ties = [for (var i = 0; i + 1 < rest.length; i += 2) Tie(rest[i], rest[i + 1])];
  }

  void _setTie(Tie t, int hg, int ag, {bool pens = true, double w = 1.0}) {
    t.hg = hg;
    t.ag = ag;
    _eloUpdate(team(t.home), team(t.away), hg, ag);
    _award(team(t.home).name, team(t.away).name, hg, ag, w);
    if (hg == ag && pens) {
      final pHome = (0.5 + (team(t.home).strength - team(t.away).strength) * 0.01).clamp(0.35, 0.65).toDouble();
      final homeWins = rng.nextDouble() < pHome;
      final w = 3 + rng.nextInt(3);
      final l = max(0, w - 1 - rng.nextInt(2));
      t.ph = homeWins ? w : l;
      t.pa = homeWins ? l : w;
    }
  }

  void _playAiTie(Tie t, String key, {bool pens = true, double w = 1.0}) {
    final m = _newSim(team(t.home), team(t.away), key)..simulateAll();
    _setTie(t, m.home.goals, m.away.goals, pens: pens, w: w);
  }

  /// دولة النادي لحساب معامل الدول: دوري المستخدم/العالم، وإلا أغلب جنسيات دوري لاعبيه المستوردة
  String? _coefCountry(Team t) {
    final k = countryOfTeam(t);
    if (k != null) return k;
    final cnt = <String, int>{};
    for (final p in t.squad) {
      final c = p.ctry;
      if (c != null && c.isNotEmpty) cnt[c] = (cnt[c] ?? 0) + 1;
    }
    String? best;
    cnt.forEach((c, n) {
      if (best == null || n > cnt[best]!) best = c;
    });
    return best;
  }

  /// نقاط معامل الدول من مباريات جولة قارية: فوز 2، تعادل 1 (وفي الإقصاء الفائز بركلات الترجيح 1.5)
  void _coefTies(Cup c) {
    for (final t in c.ties) {
      if (!t.played) continue;
      final h = team(t.home), a = team(t.away);
      double ph, pa;
      if (t.hg! > t.ag!) {
        ph = 2;
        pa = 0;
      } else if (t.hg! < t.ag!) {
        ph = 0;
        pa = 2;
      } else if (c.inGroups || t.ph == null) {
        ph = pa = 1;
      } else {
        ph = t.ph! > t.pa! ? 1.5 : 0.5;
        pa = 2 - ph;
      }
      final ch = _coefCountry(h), ca = _coefCountry(a);
      if (ch != null) coefBook.add(ch, h.name, ph);
      if (ca != null) coefBook.add(ca, a.name, pa);
    }
  }

  void _closeRoundIfDone(Cup c) {
    if (c.ties.any((t) => !t.played)) return;
    if (c.continental) _coefTies(c);
    if (c.inGroups) {
      c.gdone.addAll(c.ties);
      for (final t in c.ties) {
        c.log.add('${c.roundName}|${t.text((i) => team(i).name)}');
      }
      c.round++;
      if (c.round < c.lpRounds) {
        _draw(c);
        return;
      }
      if (c.kind == 2) {
        _finishLeaguePhase(c);
        return;
      }
      final q = <int>[];
      for (final grp in c.groups) {
        final tb = groupTable(c, grp);
        q..add(tb[0].id)..add(tb[1].id);
      }
      final userWas = c.alive.contains(user.id);
      c.alive = q;
      if (userWas) {
        if (q.contains(user.id)) {
          final grpRows = groupTable(c, c.groups.firstWhere((x) => x.contains(user.id)));
          final me = grpRows.firstWhere((r) => r.id == user.id);
          final gp = prizeScale(c) * (15.6 + 2.8 * me.w + 0.9 * me.d + 11.0);
          user.budget += gp;
          fin.add('prize', gp, note: '${c.name} — مكافأة دور المجموعات');
          news.insert(0, '🏅 تأهلت من دور المجموعات في ${c.name} — مكافأة ${money1(gp)}');
        } else {
          news.insert(0, '👋 ودّعت ${c.name} من دور المجموعات');
        }
      }
      _draw(c);
      return;
    }
    final winners = [...c.byes, for (final t in c.ties) t.winner];
    for (final wn in winners) {
      clubPts[team(wn).name] = (clubPts[team(wn).name] ?? 0) + 2.0 * _cupW(c);
    }
    for (final t in c.ties) {
      c.log.add('${c.roundName}|${t.text((i) => team(i).name)}');
    }
    final idx = c.round;
    final userWas = c.alive.contains(user.id) && !c.byes.contains(user.id);
    if (userWas) {
      if (winners.contains(user.id)) {
        final prize = c.continental ? koPrize(c, c.size) : 0.5 * (idx + 1) * leagueMoneyF;
        user.budget += prize;
        fin.add('prize', prize, note: '${c.name} — ${c.roundName}');
        news.insert(0, '🏅 تأهلت في ${c.name} (${c.roundName}) — مكافأة ${money1(prize)}');
      } else {
        news.insert(0, '👋 ودّعت ${c.name} من ${c.roundName}');
      }
    }
    c.alive = winners;
    c.round++;
    c.seeded = false;
    if (winners.length == 1) {
      c.done = true;
      c.champion = winners.first;
      clubPts[team(winners.first).name] = (clubPts[team(winners.first).name] ?? 0) + 4.0 * _cupW(c);
      final fin0 = c.ties.isEmpty ? null : c.ties.first;
      cupHist.add({
        's': season,
        'k': c.key,
        'n': team(winners.first).name,
        'r': fin0 == null ? '' : team(fin0.home == winners.first ? fin0.away : fin0.home).name,
      });
      for (final pl in team(winners.first).squad) {
        pl.awards.add({'s': season, 'c': c.name, 'k': 'cup'});
      }
      clubTitle(team(winners.first).name, c.name);
      if (winners.first == user.id) {
        final bonus = c.continental ? koPrize(c, 2) : (c.key == 'sup' ? 2.0 : (c.key == 'esup' ? 4.0 : 3.0));
        user.budget += bonus;
        fin.add('prize', bonus, note: '${c.name} — مكافأة التتويج بالبطولة');
        // الألقاب تكسب ثقة الإدارة بقدر قيمتها: قارية أكثر من محلية، والسوبر أقل
        confidence = min(100, confidence + (c.continental ? 22 : (c.key == 'sup' ? 4 : (c.key == 'esup' ? 8 : 13))));
        honours.add('🏆 ${c.name} — الموسم $season');
        this._snapCeleb(c.name);
        celebration = c.name;
        news.insert(0, '🏆🏆 بطل ${c.name}! مكافأة ${money1(bonus)}');
      } else {
        news.insert(0, '🏆 ${team(winners.first).name} بطل ${c.name}');
      }
    } else {
      _draw(c);
    }
  }

  /// نهاية مرحلة الدوري (36 فريقاً): 1-8 إلى دور الـ16، 9-24 إلى الملحق، والباقي يودّع
  void _finishLeaguePhase(Cup c) {
    final tb = groupTable(c, c.groups[0]);
    final ids = [for (final r in tb) r.id];
    final rank = ids.indexOf(user.id);
    c.alive = ids.take(24).toList();
    c.seeded = true;
    if (rank >= 0) {
      final me = tb.firstWhere((r) => r.id == user.id);
      final sc = prizeScale(c);
      final basePrize = sc * (18.6 + 2.1 * me.w + 0.7 * me.d + (36 - rank - 1) / 35 * 2.0);
      if (rank < 8) {
        final pr = basePrize + sc * 11.0;
        user.budget += pr;
        fin.add('prize', pr, note: '${c.name} — مرحلة الدوري، المركز ${rank + 1} (تأهل مباشر)');
        news.insert(0, '🏅 ${c.name}: المركز ${rank + 1} في مرحلة الدوري — تأهل مباشر إلى دور الـ16 (+${money1(pr)})');
      } else if (rank < 24) {
        final pr = basePrize + sc * 1.0;
        user.budget += pr;
        fin.add('prize', pr, note: '${c.name} — مرحلة الدوري، المركز ${rank + 1} (ملحق)');
        news.insert(0, '🏅 ${c.name}: المركز ${rank + 1} — ستلعب الملحق على التأهل لدور الـ16 (+${money1(pr)})');
      } else {
        user.budget += basePrize;
        fin.add('prize', basePrize, note: '${c.name} — جائزة المشاركة (المركز ${rank + 1})');
        news.insert(0, '👋 ودّعت ${c.name} من مرحلة الدوري (المركز ${rank + 1}) — جائزة المشاركة ${money1(basePrize)}');
      }
    }
    _draw(c);
  }

  void _advanceCups() {
    for (final c in allCups) {
      while (!c.done && c.dueWeek != null && c.dueWeek! <= week) {
        if (c.userTie(user.id) != null) break;
        for (final t in c.ties.where((t) => !t.played)) {
          _playAiTie(t, c.key, pens: !c.inGroups, w: _cupW(c));
        }
        _closeRoundIfDone(c);
      }
    }
  }

  /// بطولة تنتظر مباراتك الآن (تُلعب قبل مباراة الدوري)
  Cup? get pendingCup {
    if (seasonOver || fired) return null;
    Cup? best;
    var bestDay = 99;
    for (final c in allCups) {
      if (!c.done && c.dueWeek != null && c.dueWeek! <= week) {
        final t = c.userTie(user.id);
        if (t == null) continue;
        final d = GameCalendar.cup(c.key, c.round, t.home, t.away).day;
        if (d < bestDay) {
          bestDay = d;
          best = c;
        }
      }
    }
    return best;
  }

  /// قبل كل مباراة: مستوى المحلل + تحديث الانسجام حسب استقرار التشكيلة
  void _prepMatch() {
    user.analystLvl = staff['analyst'] ?? 0;
    final ids = [for (final p in user.lineup) p.id];
    if (lastXI.isNotEmpty && ids.length == 11) {
      final changes = 11 - ids.where(lastXI.contains).length;
      user.cohesion = (user.cohesion + (changes <= 2 ? 1.5 : -1.2 * (changes - 2))).clamp(30, 100).toDouble();
    }
    if (ids.length == 11) lastXI = ids;
  }

  /// التأقلم: اللاعب الأجنبي عن بلد النادي يحتاج أسابيع ليبلغ مستواه (لغة، أسلوب، دوري)
  void _startAdapt(Player p, Team to, {bool notify = false}) {
    final home = dominantNat(to.squad.map((q) => q.nat));
    if (p.nat == null || home == null || p.nat == home) {
      p.adapt = 0;
      return;
    }
    var w = 6 - (p.trait == 'محترف' ? 2 : 0) - (p.nat2 == home ? 3 : 0) - (p.age <= 21 ? 1 : 0);
    w = w.clamp(0, 6);
    p.adapt = w;
    if (notify && w >= 3) news.insert(0, '🧳 ${p.name} يحتاج وقتاً للتأقلم مع الدوري الجديد (نحو $w أسابيع)');
  }

  /// وعود المشاركة: عدد الوعود النشطة وحدّها
  static const maxPromises = 3;
  static const promiseGames = 8;
  int get activePromises => user.squad.where((p) => p.promise != 0).length;

  /// وعد لاعب بالمشاركة بانتظام: يرفع معنوياته الآن ويُحاسَب عليه بعد [promiseGames] مباريات
  String? promisePlaying(Player p) {
    if (p.promise != 0) return 'وعدتَ هذا اللاعب بالفعل';
    if (activePromises >= maxPromises) return 'لا يمكن أكثر من $maxPromises وعود في الوقت نفسه';
    p
      ..promise = 1
      ..promBase = user.played
      ..promStarts = 0
      ..morale = min(100, p.morale + 6);
    notifyListeners();
    return null;
  }

  /// تقدّم الوعد: (مرات الأساسية، المباريات المنقضية)
  (int, int) promiseProgress(Player p) => (p.promStarts, max(0, user.played - p.promBase));

  void _promisesTick() {
    for (final p in user.squad) {
      if (p.promise == 0) continue;
      final (st, gm) = promiseProgress(p);
      if (gm < promiseGames) continue;
      final ok = st >= gm * 0.55;
      p.promise = 0;
      if (ok) {
        p.morale = min(100, p.morale + 10);
        news.insert(0, '🤝 وفيتَ بوعدك لـ${p.name} (لعب أساسياً $st من $gm) وارتفعت ثقته بك');
      } else {
        p.morale = max(0, p.morale - 18);
        user.cohesion = max(30, user.cohesion - 2).toDouble();
        news.insert(0, '😠 أخلفتَ وعدك لـ${p.name}: لعب أساسياً $st من $gm فقط وتراجعت معنوياته');
        if ((p.trait == 'طموح' || st * 4 < gm) && !p.listed && !p.onLoan) {
          p.listed = true;
          news.insert(0, '📣 ${p.name} يطلب الرحيل بعد أن أخلفتَ وعدك');
        }
      }
    }
  }

  /// غرفة الملابس: شكاوى المشاركة، خلافات المتقلبين، وتأثير القادة
  void _lockerRoom() {
    final xi = user.lineup.toSet();
    final vols = <Player>[];
    for (final p in user.squad) {
      if (p.injuredWeeks > 0 || p.onLoan) continue;
      if (p.trait == 'قائد' && p.age >= 26 && p.morale >= 60) {
        for (final y in user.squad) {
          if (y.age <= 21 && y != p) y.morale = min(100, y.morale + 0.4);
        }
      }
      if ((p.trait == 'طموح' || p.trait == 'متقلب') && !xi.contains(p) && p.overall >= user.strength - 4 && p.morale < 50 && rng.nextDouble() < 0.12) {
        p.morale = max(0, p.morale - 4);
        news.insert(0, '😤 ${p.name} يشتكي من قلة المشاركة وتتراجع معنوياته');
      }
      if (p.trait == 'متقلب' && p.morale < 48) vols.add(p);
    }
    if (vols.length >= 2 && rng.nextDouble() < 0.06) {
      final a = vols[rng.nextInt(vols.length)];
      final b = vols.where((x) => x != a).toList()[rng.nextInt(vols.length - 1)];
      a.morale = max(0, a.morale - 3);
      b.morale = max(0, b.morale - 3);
      user.cohesion = max(30, user.cohesion - 3).toDouble();
      news.insert(0, '⚔️ خلاف بين ${a.name} و${b.name} في غرفة الملابس يضر بانسجام الفريق');
    }
  }

  /// إصابات التدريب (للاعبي فريقك): تزيد مع شدة الحصص والإرهاق التراكمي
  void _trainingInjury(Player p) {
    final base = const [0.0008, 0.0025, 0.0065][trainIntensity];
    final ch = base * (1 + p.load / 45) * (p.age >= 31 ? 1.4 : p.age >= 28 ? 1.15 : 1.0) * (1 - 0.06 * (user.medical - 1) - 0.04 * (staff['doctor'] ?? 0)) * p.fragilityFactor;
    if (rng.nextDouble() >= ch) return;
    p.injType = rng.nextDouble() < 0.7 ? 'شد عضلي' : 'التواء الكاحل';
    p.injuredWeeks = 1 + rng.nextInt(3);
    p.injuryCount++;
    p.logInjury(season);
    news.insert(0, '🚑 ${p.name} أُصيب في التدريب (${p.injType}) لمدة ${p.injuredWeeks} أسابيع');
  }

  void startCupMatch(Cup c) {
    final t = c.userTie(user.id);
    if (t == null) return;
    _suspBefore = {...user.squad.where((p) => p.suspendedMatches > 0)};
    _injBefore = {...user.squad.where((p) => p.injuredWeeks > 0)};
    final h = team(t.home), a = team(t.away);
    activeCup = c;
    _prepMatch();
    sim = _newSim(h, a, c.key, userHome: h == user, userAway: a == user);
    notifyListeners();
  }

  /// زر «متابعة» بعد المباراة: دوري أو كأس
  void finishCurrent() {
    if (natLiveCur != null) {
      finishNatLive();
      return;
    }
    final c = activeCup;
    if (c == null) {
      finishMatchday();
      return;
    }
    final s = sim;
    final t = c.userTie(user.id);
    if (s == null || t == null) {
      activeCup = null;
      return;
    }
    s.simulateAll();
    _record(s, c.name, week + 1, t.home == user.id ? t.away : t.home, c.roundName);
    dayCursor = GameCalendar.cup(c.key, c.round, t.home, t.away).day;
    final grp = c.inGroups;
    _setTie(t, s.home.goals, s.away.goals, pens: !grp, w: _cupW(c));
    final mine = t.home == user.id ? s.home.goals - s.away.goals : s.away.goals - s.home.goals;
    final won = grp ? mine > 0 : t.winner == user.id;
    final lost = grp ? mine < 0 : t.winner != user.id;
    news.insert(0, '🏆 ${c.name} (${c.roundName}): ${t.text((i) => team(i).name)}');
    if (t.home == user.id) {
      final gate = clubStature * (0.3 + 0.12 * user.reputation) * (0.7 + 0.15 * user.stadium) * (c.continental ? 1.5 : 1.0);
      user.budget += gate;
      fin.add('tickets', gate, note: 'تذاكر ${c.name} (${c.roundName})');
    }
    for (final p in user.squad) {
      if (_suspBefore.contains(p) && p.suspendedMatches > 0) p.suspendedMatches--;
      if (_injBefore.contains(p) && p.injuredWeeks > 0) p.injuredWeeks--;
      p.fitness = min(100, p.fitness + 8);
      if (p.injuredWeeks > 0 && !_injBefore.contains(p)) {
        p.logInjury(season);
        news.insert(0, p.injType == null ? '🚑 أُصيب ${p.name} لمدة ${p.injuredWeeks} أسابيع' : '🚑 إصابة ${p.name} — ${p.injType}: غياب ${p.injuredWeeks} أسابيع');
      }
    }
    if (won) {
      confidence = min(100, confidence + 2);
    } else if (lost) {
      confidence = max(0, confidence - 2);
      _checkSack();
    }
    _morale(user, won ? 3 : (lost ? -3 : 0));
    for (final o in c.ties.where((x) => !x.played)) {
      _playAiTie(o, c.key, pens: !grp, w: _cupW(c));
    }
    _closeRoundIfDone(c);
    _advanceCups();
    fin.record(user.budget);
    activeCup = null;
    sim = null;
    unawaited(save());
    notifyListeners();
  }

  // ───────── الطاقم والإعلام والتاريخ ─────────
  static const staffRoles = <String, (String, String)>{
    'coach': ('المدرب المساعد', 'يسرّع تطور اللاعبين (+10% لكل مستوى)'),
    'scout': ('الكشّاف', 'يضيف مواهب أفضل إلى سوق الانتقالات'),
    'doctor': ('الطبيب', 'يقلل مدة الإصابات ويسرّع التعافي'),
    'analyst': ('المحلل', 'يرفع كفاءة الفريق في المباريات (+0.8% لكل مستوى)'),
    'marketing': ('مدير التسويق', 'يزيد دخل الرعاة (+5%) والتذاكر (+4%) لكل مستوى'),
    'director': ('المدير الرياضي', 'يخفض عمولات الوكلاء ويسهّل التفاوض على الأسعار'),
  };

  double get staffWages => staff.values.fold(0.0, (a, v) => a + v * 0.04) * econRevenue(country);
  /// إنشاء لاعب جديد مقابل كوينز
  String? createPlayer(Player p) {
    if (user.squad.length >= 30) return 'التشكيلة ممتلئة (30 لاعباً كحد أقصى)';
    if (coins < createPlayerCost) return 'الكوينز غير كافية ($createPlayerCost مطلوبة)';
    coins -= createPlayerCost;
    p.club = user.name;
    user.squad.add(p);
    news.insert(0, '🌟 أنشأت لاعباً جديداً: ${p.name} (${p.overall})');
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── نظام الكشافة: إرسال كشّاف إلى بلد ─────────
  int get scoutSlots => 1 + (staff['scout'] ?? 0) ~/ 2;
  static const scoutDurations = [2, 4, 6];
  double missionCost(int weeks) => 0.3 * weeks;

  List<MapEntry<String, int>> get scoutCountries {
    final by = <String, int>{};
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user) continue;
      for (final p in t.squad) {
        final n = p.nat;
        if (n != null && n.isNotEmpty && p.age <= 23) by[n] = (by[n] ?? 0) + 1;
      }
    }
    final l = by.entries.where((e) => e.value >= 3).toList()..sort((a, b) => b.value.compareTo(a.value));
    return l;
  }

  String? startMission(String country, int weeks) {
    if (missions.length >= scoutSlots) return 'لا يوجد كشّاف متاح (الحد $scoutSlots)';
    if (missions.any((m) => m['c'] == country)) return 'يوجد كشّاف في هذا البلد بالفعل';
    final cost = missionCost(weeks);
    if (cost > user.budget) return 'الميزانية غير كافية (${money1(cost)})';
    user.budget -= cost;
    fin.add('scouting', cost);
    missions.add({'c': country, 'e': week + weeks, 'w': weeks});
    news.insert(0, '🔭 أرسلت كشّافاً إلى $country لمدة $weeks أسابيع');
    unawaited(save());
    notifyListeners();
    return null;
  }

  String? cancelMission(Map<String, dynamic> m) {
    missions.remove(m);
    unawaited(save());
    notifyListeners();
    return null;
  }

  void _scoutTick() {
    final done = missions.where((m) => (m['e'] as int) <= week).toList();
    for (final m in done) {
      missions.remove(m);
      final country = m['c'] as String;
      final lvl = staff['scout'] ?? 0;
      final pool = <Player>[];
      for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
        if (t == user) continue;
        for (final p in t.squad) {
          if (p.nat == country && p.age <= 23 && !p.onLoan && !scoutFound.contains(p.id)) {
            p.club = t.name;
            pool.add(p);
          }
        }
      }
      pool.sort((a, b) => (b.potential + rng.nextInt(10)).compareTo(a.potential + rng.nextInt(10)));
      final n = 2 + (m['w'] as int) ~/ 2 + lvl ~/ 2;
      final found = pool.take(n).toList();
      for (final p in found) {
        scoutFound.add(p.id);
        if (!market.any((x) => x.id == p.id)) market.add(Player.fromJson(p.toJson())..club = p.club);
      }
      while (scoutFound.length > 24) {
        scoutFound.removeAt(0);
      }
      if (found.isEmpty) {
        scoutLog.insert(0, '$country: لم يجد الكشّاف أحداً');
        news.insert(0, '🔭 عاد الكشّاف من $country دون اكتشافات');
      } else {
        scoutLog.insert(0, '$country: ${found.map((p) => '${p.name} (${p.overall}/${p.potential})').join('، ')}');
        news.insert(0, '🔭 عاد الكشّاف من $country: اكتشف ${found.length} لاعبين جدداً في السوق');
      }
      if (scoutLog.length > 20) scoutLog.removeLast();
    }
  }

  double staffCost(String role) => 4.0 * ((staff[role] ?? 0) + 1);

  String? upgradeStaff(String role) {
    final lvl = staff[role] ?? 0;
    if (lvl >= 5) return 'أقصى مستوى';
    final cost = staffCost(role);
    if (cost > user.budget) return 'الميزانية غير كافية';
    user.budget -= cost;
    fin.add('upgrades', cost);
    staff[role] = lvl + 1;
    news.insert(0, '🧑\u200d🏫 ${staffRoles[role]!.$1} أصبح بالمستوى ${lvl + 1}');
    unawaited(save());
    notifyListeners();
    return null;
  }

  /// سوق حقيقي: لاعبون من أندية الدوريات الأخرى (بالنادي والقيمة الحقيقية) + أحرار
  List<Player> _scoutedMarket() {
    dedupePlayers();
    if (!_identityDeduped) {
      _identityDeduped = true;
      dedupeByIdentity();
    }
    if (!_valuesPublished) publishAllValues('بداية الموسم');
    final mine = {for (final p in user.squad) p.id};
    final m = <Player>[for (final p in freeAgents) if (!mine.contains(p.id)) Player.fromJson(p.toJson())..free = true..club = null];
    final pool = <Player>[];
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user) continue;
      for (final p in t.squad) {
        if (p.overall >= 58 && !p.onLoan && !p.filler && p.injuredWeeks == 0) {
          p.club = t.name;
          pool.add(p);
        }
      }
    }
    pool.shuffle(rng);
    // الأفضلية للأقوى لكن بتنوع: نأخذ 45 عشوائياً ونرتّبهم
    for (final p in pool.take(45)) {
      m.add(Player.fromJson(p.toJson())..club = p.club);
    }
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user) continue;
      for (final p in t.squad) {
        if (scoutFound.contains(p.id) && !m.any((x) => x.id == p.id)) m.add(Player.fromJson(p.toJson())..club = t.name);
      }
    }
    final lvl = staff['scout'] ?? 0;
    if (lvl > 0) {
      final top = pool.where((p) => p.age <= 23 && p.potential >= 78).take(lvl * 3);
      for (final p in top) {
        if (!m.any((x) => x.id == p.id)) m.add(Player.fromJson(p.toJson())..club = p.club);
      }
    }
    return m;
  }

  Team? _ownerOf(Player p) {
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t != user && t.squad.any((x) => x.id == p.id)) return t;
    }
    for (final ts in wTeams.values) {
      for (final t in ts.values) {
        if (t.squad.any((x) => x.id == p.id)) return t;
      }
    }
    return null;
  }

  void _pressHeadline(String opp, int my, int op) {
    final d = my - op;
    final h = d >= 3
        ? '📰 الصحافة: اكتساح مدوٍّ لـ${user.name} أمام $opp'
        : d > 0
            ? '📰 الصحافة: ${user.name} يواصل الانتصارات'
            : d == 0
                ? '📰 الصحافة: تعادل بطعم باهت أمام $opp'
                : d <= -3
                    ? '📰 الصحافة: كارثة! والجماهير غاضبة على المدرب'
                    : '📰 الصحافة: خسارة موجعة أمام $opp';
    news.insert(0, h);
  }

  /// مؤتمر صحفي واحد في كل أسبوع
  String? pressConference(int choice) {
    if (pressWeek == week) return 'عقدت مؤتمراً صحفياً هذا الأسبوع بالفعل';
    pressWeek = week;
    switch (choice) {
      case 0:
        confidence = min(100, confidence + 1);
        _morale(user, 2);
        fans = min(100, fans + 0.5);
        news.insert(0, '🎤 صرّحت بثقتك الكبيرة في الفريق');
      case 1:
        fans = min(100, fans + 1.5);
        if (rng.nextDouble() < 0.4) {
          confidence = max(0, confidence - 2);
          news.insert(0, '🎤 انتقدت الحكام فغضبت الإدارة');
        } else {
          news.insert(0, '🎤 هجومك على الحكام أشعل حماس الجماهير');
        }
      case 2:
        _morale(user, 4);
        news.insert(0, '🎤 أشدت بلاعبيك فارتفعت معنوياتهم');
      default:
        confidence = min(100, confidence + 2);
        fans = min(100, fans + 0.2);
        news.insert(0, '🎤 تحدثت بتواضع واحترمت المنافسين');
    }
    unawaited(save());
    notifyListeners();
    return null;
  }

  String _cupResult(Cup c) {
    if (c.champion == user.id) return 'بطل 🏆';
    String? last;
    for (final l in c.log) {
      if (l.contains(user.name)) last = l.substring(0, l.indexOf('|'));
    }
    if (last != null) return 'خرج في ${last.contains('مرحلة الدوري') ? 'مرحلة الدوري' : (last.contains('مجموعات') ? 'دور المجموعات' : last)}';
    return c.continental ? 'لم يتأهل' : 'لم يلعب';
  }

  void _recordSeason(int pos, List<String> awards, {Team? champ, String ligNote = ''}) {
    final top = [...user.squad]..sort((a, b) => b.goals.compareTo(a.goals));
    history.add({
      's': season,
      'pos': pos,
      'pts': user.points,
      'w': user.won,
      'd': user.drawn,
      'l': user.lost,
      'gf': user.gf,
      'ga': user.ga,
      'cup': domestic == null ? '-' : _cupResult(domestic!),
      'con': continental == null ? '-' : _cupResult(continental!),
      'eur': europa == null ? '-' : _cupResult(europa!),
      'uecl': conference == null ? '-' : _cupResult(conference!),
      'scorer': top.isEmpty || top.first.goals == 0 ? '-' : '${top.first.name} (${top.first.goals})',
      'awards': awards,
      if (ligNote.isNotEmpty) 'lig': ligNote,
    });
    final cT = champ ?? table.first;
    clubTitle(cT.name, leagueName);
    for (final pl in cT.squad) {
      pl.awards.add({'s': season, 'c': leagueName, 'k': 'league'});
    }
    if (champ != null && pos == 1 && champ != user) {
      honours.add('🏅 صدارة الموسم العادي — الموسم $season');
      news.insert(0, '🏅 تصدّرت الموسم العادي لكن اللقب ذهب إلى ${champ.name} في التصفيات');
    }
    if (champ == null ? pos == 1 : champ == user) {
      honours.add('🏆 الدوري — الموسم $season');
      this._snapCeleb('الدوري');
      celebration = 'الدوري';
      news.insert(0, '🏆🏆 بطل الدوري!');
      fans = min(100, fans + 6);
    }
  }

  // ───────── نوافذ الانتقالات والتسجيل ─────────
  bool get windowOpen {
    final h = rounds.length ~/ 2;
    return week < 4 || (week >= h - 1 && week < h + 3) || windowExtended;
  }

  String get windowLabel {
    final h = rounds.length ~/ 2;
    if (deadlineDay) return 'آخر يوم في الميركاتو! تُغلق النافذة بعد هذه الجولة';
    if (windowExtended) return 'النافذة ممدَّدة — تُغلق بعد ${windowExtUntil - week} جولات';
    if (week < 4) return 'نافذة الصيف مفتوحة — تُغلق بعد ${4 - week} جولات';
    if (week >= h - 1 && week < h + 3) return 'نافذة الشتاء مفتوحة — تُغلق بعد ${h + 3 - week} جولات';
    if (week < h - 1) return 'النافذة مغلقة — تفتح الشتوية بعد ${h - 1 - week} جولات';
    return 'النافذة مغلقة — تفتح الصيفية مع الموسم القادم';
  }

  static const _closedMsg = 'نافذة الانتقالات مغلقة حالياً';

  String? _incomingErr(bool free) {
    if (transferBan) return 'عليك حظر انتقالات بسبب مخالفة اللعب المالي النظيف';
    if (!free && !windowOpen) return _closedMsg;
    return null;
  }

  static const regLimit = 25;
  int get registeredCount => user.squad.where((p) => p.registered && p.age > 21).length;

  /// بيانات الدوريات قد تضم اللاعب نفسه (نفس الرقم) في أكثر من نادٍ: نُبقي نسخة فريقك فقط
  void purgeElsewhere(Player p) {
    if (p.filler) return;
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user) continue;
      t.squad.removeWhere((x) => x.id == p.id && !identical(x, p));
    }
    freeAgents.removeWhere((x) => x.id == p.id && !identical(x, p));
    market.removeWhere((x) => x.id == p.id && !identical(x, p));
  }

  /// تنظيف شامل: لاعبو فريقك لا يظهرون في أي مكان آخر، ولا تكرار بين الأندية الأخرى
  /// لقطة أساس التطور للاعبي فريقك (تُعاد كل موسم)
  void snapProgress({bool force = false}) {
    for (final p in user.squad) {
      if (force || p.sOv == null) {
        p.sOv = p.overall;
        p.sVal = p.value;
      }
    }
  }

  bool _valuesPublished = false;
  /// آخر تحديث للقيمة السوقية (عدد مبارياتك الرسمية عنده) ولماذا
  int valUpdPlayed = 0;
  String valUpdLabel = 'بداية الموسم';

  /// يعلن القيم الجديدة لكل لاعبي العالم دفعة واحدة، كما يحدّث Transfermarkt قيمه
  void publishAllValues(String label) {
    // أول نشر (بداية اللعبة) يشمل الجميع كقيمة أساسية؛ بعده يتحدث دوريك فقط (لاعبو الدوريات الأخرى تبقى قيمهم ثابتة)
    final first = !_valuesPublished;
    final mine = <int>{for (final t in teams) for (final p in t.squad) p.id};
    if (first) {
      for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
        for (final p in t.squad) {
          p.publishValue();
        }
      }
      for (final p in [...freeAgents, ...market]) {
        p.publishValue();
      }
    } else {
      for (final t in teams) {
        for (final p in t.squad) {
          p.publishValue();
        }
      }
      for (final p in [...freeAgents, ...market]) {
        if (mine.contains(p.id) || p.club == null) p.publishValue();
      }
    }
    valUpdPlayed = user.played;
    valUpdLabel = label;
    _valuesPublished = true;
    snapProgress(force: false);
  }

  /// نوافذ التحديث خلال الموسم: قبل الشتاء (~42% من المباريات) وبعد نافذة يناير (~65%)، ثم بداية الموسم الجديد
  List<(int, String)> get valueWindows {
    final total = (teams.length - 1) * 2;
    return [(max(1, (total * 0.42).round()), 'قبل فترة الشتاء'), (max(2, (total * 0.65).round()), 'بعد نافذة يناير')];
  }

  /// المباريات المتبقية على التحديث القادم (null = عند نهاية الموسم)
  int? get matchesToValueUpdate {
    for (final w in valueWindows) {
      if (user.played < w.$1) return w.$1 - user.played;
    }
    return null;
  }

  void _valueWindowTick() {
    for (final w in valueWindows) {
      if (user.played == w.$1 && valUpdPlayed != w.$1) {
        publishAllValues(w.$2);
        news.insert(0, '📈 تحديث القيم السوقية (${w.$2}) — راجع قيم لاعبيك');
      }
    }
  }

  void dedupePlayers() {
    snapProgress();
    for (final p in user.squad) {
      purgeElsewhere(p);
    }
    // الرقم نفسه في ناديين: نُبقي نسخة الدوري الأحدث جلباً (النادي الحالي الحقيقي) ونحذف القديمة
    final best = <int, (Player, Team?)>{};
    for (final p in user.squad) {
      if (!p.filler) best[p.id] = (p, user);
    }
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      if (t == user) continue;
      for (final p in [...t.squad]) {
        if (p.filler) continue;
        final cur = best[p.id];
        if (cur == null) {
          best[p.id] = (p, t);
        } else if (cur.$2 != user && t.dataAt > (cur.$2?.dataAt ?? 0)) {
          cur.$2?.squad.remove(cur.$1);
          best[p.id] = (p, t);
        } else {
          t.squad.remove(p);
        }
      }
    }
    freeAgents.removeWhere((x) => !x.filler && best.containsKey(x.id));
  }

  void _registerNew(Player p) {
    purgeElsewhere(p);
    p
      ..sOv = p.overall
      ..sVal = p.value;
    p.registered = true;
    if (p.age > 21 && registeredCount > regLimit) {
      p.registered = false;
      news.insert(0, '📝 ${p.name} غير مسجّل: قائمة الـ$regLimit ممتلئة (يمكنك تبديل التسجيل)');
    }
  }

  void _enforceRegistration() {
    var changed = false;
    while (registeredCount > regLimit) {
      final cands = user.squad.where((p) => p.registered && p.age > 21).toList()
        ..sort((a, b) => a.overall.compareTo(b.overall));
      cands.first.registered = false;
      changed = true;
    }
    if (changed) user.repairLineup();
  }

  String? toggleRegistration(Player p) {
    if (!windowOpen) return 'تغيير التسجيل ممكن فقط خلال نافذة الانتقالات';
    if (p.registered) {
      p.registered = false;
      user.repairLineup();
    } else {
      if (p.age > 21 && registeredCount >= regLimit) return 'قائمة التسجيل ممتلئة ($regLimit لاعباً فوق 21 سنة)';
      p.registered = true;
    }
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── اللعب المالي النظيف ─────────
  double get ffpRevenue =>
      (fin.season['tickets'] ?? 0) + (fin.season['broadcast'] ?? 0) + (fin.season['sponsor'] ?? 0) + (fin.season['prize'] ?? 0);
  double get ffpWages => (fin.season['wages'] ?? 0) + (fin.season['staff'] ?? 0);
  double get ffpRatio => ffpRevenue <= 0 ? 0 : ffpWages / ffpRevenue;

  void _ffpReview() {
    final r = ffpRatio;
    if (ffpRevenue <= 0) return;
    if (r > 0.85) {
      ffpBreaches++;
      final fine = 2.0 * ffpBreaches;
      user.budget -= fine;
      fin.add('upgrades', fine);
      news.insert(0, '⚖️ مخالفة اللعب المالي النظيف (الرواتب ${(r * 100).round()}% من الإيرادات): غرامة ${money1(fine)}');
      if (ffpBreaches >= 2) {
        transferBan = true;
        news.insert(0, '⛔ حظر انتقالات في الصيف القادم');
      }
      if (r > 1.0 || ffpBreaches >= 3) pointsPenaltyNext = 6;
    } else {
      ffpBreaches = max(0, ffpBreaches - 1);
    }
  }

  // ───────── الرعاة ─────────
  double get dealsIncome => deals.fold(0.0, (a, d) => a + d.weekly);

  void _genSponsorOffers() {
    sponsorOffers = {};
    for (final type in sponsorTypes.keys) {
      if (deals.any((d) => d.type == type)) continue;
      _genOffersFor(type, renewBrand: _renewBrand[type]);
    }
    _renewBrand.clear();
  }

  /// عروض نوع واحد: العلامات إقليمية حسب دولة الدوري، والسعر يتبع المكانة والمركز والملعب وغنى الدوري
  void _genOffersFor(String type, {String? renewBrand, int limit = 3}) {
    final er = econRevenue(country);
    final standing = (0.55 * (user.reputation / 5.0) + 0.45 * (fans / 100.0)).clamp(0.05, 1.0);
    final myRank = 1 + teams.where((t) => t.strength > user.strength).length;
    final perfF = myRank <= 3 ? 1.1 : (myRank > teams.length * 0.75 ? 0.9 : 1.0);
    final statF = 0.85 + 0.15 * clubStature;
    final all = sponsorBrandsFor(type, country);
    var pool = all.where((b) => tierFans[b.$2]! <= fans && (b.$2 > 1 || standing >= 0.7) && (b.$2 > 2 || standing >= 0.4)).toList()..shuffle(rng);
    if (pool.length < 2) pool = all.where((b) => b.$2 == 3).toList()..shuffle(rng);
    if (pool.isEmpty) pool = [...all]..shuffle(rng);
    final rounds = this.rounds.isEmpty ? 38 : this.rounds.length;
    SponsorOffer build((String, int) b, int years, {bool renewal = false}) {
      final tierF = b.$2 == 1 ? 1.25 : (b.$2 == 2 ? 1.0 : 0.8);
      var base = (0.1 + 1.2 * pow(standing, 2.2)) * typeMult[type]! * tierF * (0.92 + 0.16 * rng.nextDouble()) * (1 + 0.05 * (4 - years)) * perfF * statF * er;
      if (renewal) base *= 1.04;
      var target = 0;
      var endBonus = 0.0;
      if (rng.nextDouble() < 0.5) {
        target = (myRank - 2).clamp(1, max(1, teams.length ~/ 2)).toInt();
        base *= 0.94; // يقبل منك أقل أسبوعياً مقابل فرصة مكافأة النتائج
        endBonus = (base * rounds * 0.3 * 10).round() / 10;
      }
      final weekly = (base * 1000).round() / 1000;
      final relCut = years >= 2 && b.$2 <= 2;
      final esc = years >= 3 ? 0.03 + 0.01 * rng.nextInt(4) : 0.0;
      final bonus = years >= 3 ? (weekly * 4 * 10).round() / 10 : 0.0;
      return SponsorOffer(SponsorDeal(type, b.$1, weekly, years, target: target, endBonus: endBonus, relCut: relCut, esc: esc), bonus, renewal: renewal);
    }

    final offers = <SponsorOffer>[];
    if (renewBrand != null) {
      final rb = all.where((b) => b.$1 == renewBrand).firstOrNull;
      if (rb != null) offers.add(build(rb, 2 + rng.nextInt(2), renewal: true));
    }
    for (final b in pool.where((b) => b.$1 != renewBrand)) {
      if (offers.length >= limit) break;
      offers.add(build(b, 1 + rng.nextInt(4)));
    }
    sponsorOffers[type] = offers;
  }

  /// أسبوعياً: تنتهي مهلة العروض، وقد يصلك عرض مفاجئ لموقع شاغر عندما تكون مكانتك جيدة
  void _sponsorWeekly() {
    for (final e in sponsorOffers.entries.toList()) {
      final nl = <SponsorOffer>[];
      for (final o in e.value) {
        if (o.ttl <= 1) {
          news.insert(0, '⌛ انتهت مهلة عرض ${o.deal.brand} (${sponsorTypes[o.deal.type]})');
        } else {
          nl.add(o.copy(ttl: o.ttl - 1));
        }
      }
      sponsorOffers[e.key] = nl;
    }
    if (rng.nextDouble() < 0.035 + (fans > 70 ? 0.02 : 0.0)) {
      final vacant = [for (final t in sponsorTypes.keys) if (deals.every((d) => d.type != t) && (sponsorOffers[t] ?? const []).isEmpty) t];
      if (vacant.isNotEmpty) {
        final t = vacant[rng.nextInt(vacant.length)];
        _genOffersFor(t, limit: 1);
        final o = sponsorOffers[t]?.firstOrNull;
        if (o != null) news.insert(0, '📨 عرض رعاية مفاجئ من ${o.deal.brand} (${sponsorTypes[t]})');
      }
    }
  }

  /// نهاية الموسم: مكافآت الأداء، تخفيض الهبوط، الزيادة السنوية، وتجديد الراعي الراضي
  void sponsorSeasonEnd(int pos, int divBefore) {
    final relegated = div > divBefore;
    for (final d in deals) {
      if (d.endBonus > 0 && d.target > 0 && pos <= d.target) {
        user.budget += d.endBonus;
        fin.add('sponsor', d.endBonus, note: 'مكافأة أداء من ${d.brand}');
        news.insert(0, '🏅 ${d.brand} دفع مكافأة ${money1(d.endBonus)} لإنهائك الدوري ضمن المركز ${d.target}');
      } else if (d.endBonus > 0 && d.target > 0) {
        news.insert(0, '📉 لم تبلغ المركز ${d.target} فلم تُصرف مكافأة ${d.brand}');
      }
      if (relegated && d.relCut) {
        d.weekly = (d.weekly * 0.65 * 1000).round() / 1000;
        news.insert(0, '⬇️ فعّل ${d.brand} بند الهبوط: خُفّض دخل العقد 35%');
      }
      if (d.esc > 0 && d.years > 1) d.weekly = (d.weekly * (1 + d.esc) * 1000).round() / 1000;
    }
    for (final d in deals) {
      d.years--;
    }
    for (final d in deals.where((d) => d.years <= 0)) {
      news.insert(0, '📄 انتهى عقد الرعاية مع ${d.brand}');
      if (!relegated && pos <= max(3, (teams.length * 0.6).round())) _renewBrand[d.type] = d.brand;
    }
    deals.removeWhere((d) => d.years <= 0);
  }

  String? signSponsor(SponsorOffer o) {
    if (deals.any((d) => d.type == o.deal.type)) return 'لديك صفقة سارية من هذا النوع';
    final d = o.deal;
    deals.add(SponsorDeal(d.type, d.brand, d.weekly, d.years, target: d.target, endBonus: d.endBonus, relCut: d.relCut, esc: d.esc));
    sponsorOffers.remove(o.deal.type);
    if (o.bonus > 0) {
      user.budget += o.bonus;
      fin.add('sponsor', o.bonus, note: 'مكافأة توقيع الراعي ${o.deal.brand}');
    }
    news.insert(0, '🤝 وقّعت مع ${o.deal.brand} (${sponsorTypes[o.deal.type]}) لمدة ${o.deal.years} سنوات');
    unawaited(save());
    notifyListeners();
    return null;
  }

  double cancelCost(SponsorDeal d) => (d.weekly * 8 * 10).round() / 10 + 0.1;

  String? cancelSponsor(SponsorDeal d) {
    final c = cancelCost(d);
    if (c > user.budget) return 'الميزانية لا تكفي للغرامة';
    user.budget -= c;
    fin.add('upgrades', c);
    deals.remove(d);
    fans = max(0, fans - 1);
    news.insert(0, '✂️ أنهيت عقد ${d.brand} بغرامة ${money1(c)}');
    _genSponsorOffers();
    unawaited(save());
    notifyListeners();
    return null;
  }

  // ───────── تجديد العقود بالتفاوض ─────────
  double renewDemand(Player p) {
    var m = 1.1;
    if (p.age <= 27) m += 0.2;
    if (p.morale < 50) m += 0.2;
    if (p.overall >= 72) m += 0.15;
    if (p.contract <= 1) m += 0.08; // آخر سنة: وكيله يملك ورقة ضغط (سيرحل مجاناً)
    if (p.formAvg >= 7.3) m += 0.1; // في أفضل حالاته فيطلب أكثر
    if (p.formAvg > 0 && p.formAvg < 6.0) m -= 0.06;
    if (p.age >= 32) m -= 0.1; // العقود الطويلة للمخضرمين أقل قيمة
    if (p.promise > 0) m += 0.05;
    return max(p.wage, p.baseWage) * m.clamp(0.95, 1.8);
  }

  /// بند فسخ واقعي للنجوم: مضاعف القيمة السوقية (أعلى للشباب)
  double clauseFor(Player p) => (p.value * (p.age <= 24 ? 3.6 : (p.age <= 29 ? 3.0 : 2.2)) * 10).round() / 10;

  /// نادٍ كبير يفعّل بند فسخ أحد لاعبيك دون موافقتك (فقط أثناء الميركاتو)
  void _clauseBuyouts() {
    for (final p in [...user.squad]) {
      final c = p.clause;
      if (c == null || p.onLoan || p.filler) continue;
      final buyers = teams.where((t) => t != user && t.budget >= c && t.squad.length < 30).toList();
      if (buyers.isEmpty) continue;
      final chance = 0.035 * (p.morale < 50 ? 2.0 : 1.0) * (p.contract <= 1 ? 1.5 : 1.0);
      if (rng.nextDouble() >= chance) continue;
      buyers.sort((a, b) => b.budget.compareTo(a.budget));
      final to = buyers[rng.nextInt(min(3, buyers.length))];
      p.clause = null;
      _moveAi(p, user, to, c);
      fin.add('sales', c, note: 'تفعيل بند فسخ ${p.name} (${to.name})');
      news.insert(0, '📜 ${to.name} فعّل بند فسخ ${p.name} ودفع ${money1(c)} دون موافقتك');
    }
  }

  /// المرحلة الثانية من الصفقة: شروط اللاعب الشخصية (راتب ومدة)
  double signDemand(Player p) {
    var m = 1.15;
    if (user.reputation < 3) m += 0.15;
    if (p.age <= 25) m += 0.1;
    if (p.overall >= 78) m += 0.15;
    final avg = user.squad.isEmpty ? 60.0 : user.squad.fold<double>(0, (a, x) => a + x.overall) / user.squad.length;
    if (p.overall < avg - 4) m -= 0.1; // يرضى بأقل لأنه سيحصل على دقائق لعب أقل
    m *= const [0.95, 1.0, 1.25, 1.6][interestLevel(p).$1];
    // اللاعب القادم من دوري أفقر يطلب على الأقل 75% من سلّم أجور دورينا
    return max(p.wage, max(p.baseWage, p.baseWageIn(country) * 0.75)) * m;
  }

  NegoResult playerSignOffer(Player p, double wage, int years, int tries, {double goalBonus = 0, int agentMode = 1}) {
    final dem = signDemand(p) * agentDemandMul[agentMode];
    var score = (wage + goalBonusWeekly(p, goalBonus)) / dem;
    if (p.age <= 24 && years >= 4) score += 0.04; // الشاب يحب الأمان
    if (p.age >= 31 && years >= 4) score -= 0.04;
    if (score >= 1.0) return const NegoResult('accept', null, 'وافق اللاعب على الشروط الشخصية');
    if (score >= 0.8 && tries < 2) {
      return NegoResult('counter', (dem * 0.98 * 1000).round() / 1000, 'اللاعب يطلب راتباً أعلى: ${(dem * 980).round()}K أسبوعياً.');
    }
    return const NegoResult('reject', null, 'رفض اللاعب الشروط الشخصية وانسحب من الصفقة.');
  }

  double renewBonus(double wage) => (wage * 10 * 100).round() / 100;

  NegoResult renewOffer(Player p, double wage, int years) {
    final dem = renewDemand(p);
    final res = _renewRes.putIfAbsent(p.id, () => dem * (0.92 + rng.nextDouble() * 0.08));
    final bonus = renewBonus(wage);
    final fee = agentFee(bonus);
    if (bonus + fee > user.budget) {
      return NegoResult('reject', null, 'الميزانية لا تكفي لمكافأة التوقيع (${(bonus + fee).toStringAsFixed(2)}M)');
    }
    if (wage >= res) {
      user.budget -= bonus + fee;
      fin.add('renewals', bonus, note: 'مكافأة تجديد ${p.name}');
      fin.add('agents', fee, note: 'عمولة وكيل ${p.name}');
      p.salary = wage;
      p.contract = years;
      p.preClub = null;
      if (p.overall >= 72) {
        p.clause = max(p.clause ?? 0, clauseFor(p));
        news.insert(0, '📜 بند فسخ عقد ${p.name} بعد التجديد: ${money1(p.clause!)}');
      }
      p.morale = min(100, p.morale + 6);
      _renewRes.remove(p.id);
      news.insert(0, '✍️ جدّدت عقد ${p.name} لـ$years سنوات براتب ${(wage * 1000).round()}K أسبوعياً');
      unawaited(save());
      notifyListeners();
      return const NegoResult('accept', null, 'وافق اللاعب على التجديد');
    }
    final counter = (dem * 1000).ceil() / 1000;
    return NegoResult('counter', counter, 'اللاعب يطلب راتباً لا يقل عن ${(counter * 1000).round()}K أسبوعياً');
  }

  // ───────── العالم: أبطال الاتحادات، إنتركونتيننتال، كأس العالم للأندية، المنتخبات ─────────
  final NatState nat = NatState();
  final Map<String, String> contChamps = {}; // موسم|اتحاد ← اسم البطل
  final List<Map<String, dynamic>> cupHist = []; // {s, k, n, r}
  Map<String, List<(Player, Team)>>? _natIdx;
  final Map<String, double> _adjCache = {};

  void ensureNat() {
    if (nat.conf.isNotEmpty && nat.pts.isNotEmpty) return;
    nat.init([for (final c in kAllCountries) (c.name, c.region)], rng);
  }

  bool _identityDeduped = false;

  static String _foldName(String s) {
    const from = 'áàäâãåéèëêíìïîóòöôõúùüûçñšžćčłøÁÀÄÂÃÅÉÈËÊÍÌÏÎÓÒÖÔÕÚÙÜÛÇÑŠŽĆČŁØ';
    const to = 'aaaaaaeeeeiiiiooooouuuucnszcclo' 'aaaaaaeeeeiiiiooooouuuucnszcclo';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final c = String.fromCharCode(r);
      final i = from.indexOf(c);
      b.write(i >= 0 ? to[i] : c);
    }
    return b.toString().replaceAll(RegExp(r'[^a-z ]'), '').trim();
  }

  /// الاسم الأول مختصر («I.») أو كامل؟
  static bool _fullFirst(String folded) => folded.split(' ').first.length > 2;

  /// هل الاسمان لشخص واحد؟ اللقب نفسه، والاسم الأول متطابق أو أحدهما اختصار الآخر (بشرط أن يكون أحدهما كاملاً)
  static bool _sameName(String a, String b) {
    final pa = a.split(RegExp(r'\s+')), pb = b.split(RegExp(r'\s+'));
    if (pa.length < 2 || pb.length < 2 || pa.last != pb.last) return false;
    if (pa.first == pb.first) return pa.first.length > 2;
    final fa = pa.first.length > 2, fb = pb.first.length > 2;
    if (fa == fb) return false;
    return pa.first[0] == pb.first[0];
  }

  /// اللاعب نفسه قد يصل من مصدرين (قديم: «I. Saibari» في ناديه القديم / حديث: «Ismael Saibari» في ناديه الجديد):
  /// نجمعهم بالهوية (اللقب + الاسم الأول + الجنسية + العمر ±1، دون المركز لأنه يختلف بين المصادر)
  /// وتبقى النسخة الأحدث جلباً؛ ولاعب فريقك يفوز دائماً
  void dedupeByIdentity() {
    final all = <(Player, Team?)>[];
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      for (final p in t.squad) {
        all.add((p, t));
      }
    }
    for (final p in freeAgents) {
      all.add((p, null));
    }
    final by = <String, List<(Player, Team?)>>{};
    for (final e in all) {
      final p = e.$1;
      final nat = p.natRep ?? p.nat ?? '';
      if (p.filler || nat.isEmpty) continue;
      final f = _foldName(p.name);
      final parts = f.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
      if (parts.length < 2) continue;
      by.putIfAbsent('${parts.last}|${parts.first[0]}|$nat', () => []).add(e);
    }
    int rank((Player, Team?) e) => e.$2 == user ? 1 << 60 : (e.$2?.dataAt ?? 0);
    for (final l in by.values) {
      if (l.length < 2) continue;
      final keep = <(Player, Team?)>[];
      for (final e in l) {
        final twin = keep.where((k) => (k.$1.age - e.$1.age).abs() <= 1 && _sameName(_foldName(k.$1.name), _foldName(e.$1.name))).firstOrNull;
        if (twin == null) {
          keep.add(e);
          continue;
        }
        final re = rank(e), rt = rank(twin);
        final eWins = re != rt ? re > rt : (_fullFirst(_foldName(e.$1.name)) && !_fullFirst(_foldName(twin.$1.name)));
        final loser = eWins ? twin : e;
        if (eWins) keep[keep.indexOf(twin)] = e;
        final lp = loser.$1;
        if (loser.$2 == null) {
          freeAgents.remove(lp);
        } else if (loser.$2 != user) {
          loser.$2!.squad.remove(lp);
        }
      }
    }
  }

  void _buildNatIdx() {
    if (!_identityDeduped) {
      _identityDeduped = true;
      dedupeByIdentity();
    }
    final m = <String, List<(Player, Team)>>{};
    for (final t in [...teams, ...upper, ...lower, ...foreign.values]) {
      for (final p in t.squad) {
        final n = p.natRep;
        if (n == null || n.isEmpty) continue;
        m.putIfAbsent(n, () => []).add((p, t));
      }
    }
    _natIdx = m;
    _adjCache.clear();
  }

  /// فرق مستوى لاعبي المنتخب في اللعبة عن المتوسط (يُضاف إلى نقاط فيفا عند المحاكاة)
  double _natAdj(String n) => _adjCache.putIfAbsent(n, () {
        final l = _natIdx?[n];
        if (l == null || l.length < 11) return 0.0;
        final top = [for (final e in l) e.$1.overall]..sort((a, b) => b.compareTo(a));
        final avg = top.take(11).fold<int>(0, (a, b) => a + b) / 11;
        return ((avg - 72) * 7).clamp(-100, 100).toDouble();
      });

  List<(String, String, double)> _natPool(String n) {
    final l = _natIdx?[n] ?? const <(Player, Team)>[];
    final c = <(String, String, double)>[];
    for (final e in l) {
      final k = switch (e.$1.pos) { Pos.att => 1.0, Pos.mid => 0.35, Pos.def => 0.08, Pos.gk => 0.0 };
      final x = max(1, e.$1.overall - 40).toDouble();
      if (k > 0) c.add((e.$1.name, e.$2.name, k * x * x));
    }
    c.sort((a, b) => b.$3.compareTo(a.$3));
    return c.take(14).toList();
  }

  List<(String, double)> _confClubs(String conf) {
    if (conf == confedOf(country).id) {
      return [for (final t in [...teams, ...foreign.values.where((x) => x.id < 3000)]) (t.name, eloOf(t))];
    }
    return [for (final c in kWorldClubs) if (c.conf == conf) (c.name, elo[c.name] ?? c.elo.toDouble())];
  }

  /// بطولة قارية لاتحاد غير اتحادك: أدوار إقصائية تُحاكى بنتائج أهداف حقيقية (بواسون من فارق القوة)
  /// وتُمنح نقاطها للأندية بنفس قاعدة التصنيف؛ القوة الابتدائية داخلية فقط ولا تُعرض كنقاط
  String _ghostChampion(String conf) {
    final l = _confClubs(conf)..sort((a, b) => b.$2.compareTo(a.$2));
    final e = {for (final x in l) x.$1: x.$2};
    var cur = [for (final x in l.take(conf == 'ofc' ? 4 : 16)) x.$1]..shuffle(rng);
    while (cur.length > 1) {
      final nx = <String>[];
      for (var i = 0; i + 1 < cur.length; i += 2) {
        final a = cur[i], b = cur[i + 1];
        final g = NatState.goals(rng, e[a]!, e[b]!);
        _award(a, b, g.$1, g.$2, 1.5);
        String w;
        if (g.$1 != g.$2) {
          w = g.$1 > g.$2 ? a : b;
        } else {
          w = rng.nextDouble() < 1 / (1 + pow(10, (e[b]! - e[a]!) / 1200)) ? a : b;
        }
        clubPts[w] = (clubPts[w] ?? 0) + 3.0;
        nx.add(w);
      }
      if (cur.length.isOdd) nx.add(cur.last);
      cur = nx;
    }
    final w = cur.first;
    clubPts[w] = (clubPts[w] ?? 0) + 6.0;
    elo[w] = e[w]! + 12;
    return w;
  }

  /// نهاية الموسم: أبطال الاتحادات القارية + نافذة المنتخبات + البطولات الكبرى
  /// دفعة المواهب السنوية في أندية المحرك: يُرقّى شاب من الحشو إلى موهبة حقيقية قابلة للاستدعاء والتجنيس
  void _youthProspects() {
    for (final t in [...teams, ...upper]) {
      if (t == user || rng.nextDouble() > 0.3) continue;
      final c = t.squad.where((p) => p.filler && p.age <= 19 && p.overall >= 56).toList();
      if (c.isEmpty) continue;
      final p = c[rng.nextInt(c.length)];
      p
        ..filler = false
        ..potential = (p.overall + ((24 - p.age) * 2.2).round() + rng.nextInt(7)).clamp(p.overall + 4, 88).toInt()
        ..contract = 3
        ..club = t.name;
    }
    _natIdx = null;
  }

  void _worldSeasonEnd() {
    _youthProspects();
    if (!realWorld) return;
    final cf = confedOf(country);
    final cc = continental?.champion;
    if (cf.id == 'uefa' && europa?.champion != null) contChamps[champKey(season, 'uel')] = team(europa!.champion!).name;
    if (cc != null) {
      contChamps[champKey(season, cf.id)] = team(cc).name;
    } else {
      final l = _confClubs(cf.id)..sort((a, b) => b.$2.compareTo(a.$2));
      if (l.isNotEmpty) {
        contChamps[champKey(season, cf.id)] = l.first.$1;
        clubTitle(l.first.$1, 'بطولة ${kConfNames[cf.id] ?? cf.id} للأندية');
      }
    }
    for (final c in kConfNames.keys) {
      if (c != cf.id) {
        final gc = _ghostChampion(c);
        contChamps[champKey(season, c)] = gc;
        clubTitle(gc, 'بطولة ${kConfNames[c] ?? c} للأندية');
      }
    }
    ensureNat();
    nat.start
      ..clear()
      ..addAll({for (final n in nat.pts.keys) n: nat.rating(n)});
    nat.rollSeason();
    _buildNatIdx();
    this._finishWindows();
    for (final d in kNatTours) {
      if (season % d.cycle == d.offset) _playNatTour(d);
    }
    nat.startSeason();
    this._publishRanking();
    _natIdx = null;
    _adjCache.clear();
  }

  List<String> _natQualify(NatTourDef d, List<String> hosts) {
    final res = <String>[...hosts];
    void add(Iterable<String> l) {
      for (final x in l) {
        if (!res.contains(x)) res.add(x);
      }
    }

    int inConf(String c) => res.where((x) => nat.conf[x] == c).length;
    switch (d.key) {
      case 'wc':
        const slots = {'uefa': 16, 'caf': 9, 'afc': 8, 'conmebol': 6, 'concacaf': 6, 'ofc': 1};
        slots.forEach((c, n) => add(nat.qualifiers([c], n + 4, exclude: {...res}).take(max(0, n - inConf(c)))));
        // ملحقان قاريان: الأفضل تصنيفاً بين أول المتخلفين عن التأهل في كل اتحاد
        final next = <String>[
          for (final c in ['caf', 'afc', 'conmebol', 'concacaf', 'ofc'])
            ...nat.qualifiers([c], 1, exclude: {...res})
        ]..sort((a, b) => nat.pts[b]!.compareTo(nat.pts[a]!));
        add(next.take(2));
      case 'euro':
        add(nat.qualifiers(['uefa'], d.teams, exclude: {...res}).take(d.teams - res.length));
      case 'afcon':
        add(nat.qualifiers(['caf'], d.teams, exclude: {...res}).take(d.teams - res.length));
      case 'asia':
        add(nat.qualifiers(['afc'], d.teams, exclude: {...res}).take(d.teams - res.length));
      case 'copa':
        add(nat.qualifiers(['conmebol'], 10, exclude: {...res}));
        add(nat.qualifiers(['concacaf'], d.teams, exclude: {...res}).take(max(0, d.teams - res.length)));
      case 'gold':
        final guests = nat.ranking.where((x) => nat.conf[x] == 'afc' || nat.conf[x] == 'conmebol').take(2).toList();
        add(nat.qualifiers(['concacaf'], d.teams, exclude: {...res}).take(max(0, d.teams - 2 - res.length)));
        add(guests);
    }
    if (res.length < d.teams) add(nat.ranking.where((x) => !res.contains(x)).take(d.teams - res.length));
    while (res.length > d.teams) {
      final i = res.lastIndexWhere((x) => !hosts.contains(x));
      if (i < 0) break;
      res.removeAt(i);
    }
    return res;
  }

  /// جوائز بطولة المنتخبات: الهدّاف، أفضل لاعب، أفضل حارس، أفضل لاعب شاب
  void _natAwards(NatTour t, List<String> teams) {
    String f((Player, Team) e, String nat) => '${e.$1.name}|$nat|${e.$2.name}';
    if (t.scorers.isNotEmpty) t.awards['boot'] = t.scorers.keys.first;
    List<(Player, Team)> of(String? n) => n == null ? const [] : (_natIdx?[n] ?? const <(Player, Team)>[]);
    final ch = of(t.champion).where((e) => e.$1.pos != Pos.gk).toList()..sort((a, b) => b.$1.overall.compareTo(a.$1.overall));
    final ru = of(t.runnerUp).where((e) => e.$1.pos != Pos.gk).toList()..sort((a, b) => b.$1.overall.compareTo(a.$1.overall));
    if (ch.isNotEmpty) {
      // أفضل لاعب: من البطل غالباً، ومن الوصيف أحياناً
      final pick = (ru.isNotEmpty && rng.nextDouble() < 0.22 ? ru : ch);
      t.awards['ball'] = f(pick.first, pick == ru ? t.runnerUp! : t.champion!);
    }
    final gks = of(t.champion).where((e) => e.$1.pos == Pos.gk).toList()..sort((a, b) => b.$1.gk.compareTo(a.$1.gk));
    if (gks.isNotEmpty) t.awards['glove'] = f(gks.first, t.champion!);
    (Player, Team)? yb;
    String? yn;
    for (final n in teams) {
      for (final e in of(n)) {
        if (e.$1.age <= 21 && (yb == null || e.$1.overall > yb.$1.overall)) {
          yb = e;
          yn = n;
        }
      }
    }
    if (yb != null) t.awards['young'] = f(yb, yn!);
    for (final e in t.awards.entries) {
      final p = e.value.split('|');
      if (p.length == 3 && p[2] == user.name) {
        final title = switch (e.key) { 'boot' => 'هدّاف', 'ball' => 'أفضل لاعب في', 'glove' => 'أفضل حارس في', _ => 'أفضل لاعب شاب في' };
        news.insert(0, '🏅 لاعبك ${p[0]} — $title ${t.name}');
        user.squad.where((x) => x.name == p[0]).firstOrNull?.awards.add({'s': season, 'c': '${t.name}: ${switch (e.key) { 'boot' => 'الهدّاف', 'ball' => 'أفضل لاعب', 'glove' => 'أفضل حارس', _ => 'أفضل شاب' }}', 'k': 'indiv'});
      }
    }
  }

  void _playNatTour(NatTourDef d) {
    final hl = kNatHosts[d.key]!;
    final hosts = [for (final h in hl[(season ~/ d.cycle) % hl.length]) if (nat.pts.containsKey(h)) h];
    final teams = _natQualify(d, hosts);
    final t = nat.play(d, season, teams, hosts, rng, _natAdj, _natPool);
    _natAwards(t, teams);
    nat.history.add(t);
    final same = nat.history.where((x) => x.key == d.key).toList();
    while (same.length > 3) {
      nat.history.remove(same.removeAt(0));
    }
    news.insert(0, '🌍 ${d.name}: ${t.champion} بطلاً على ${t.runnerUp}');
    final mine = [for (final p in user.squad) if (p.natRep != null && teams.contains(p.natRep)) p];
    if (mine.isNotEmpty) {
      news.insert(0, '🌍 شارك ${mine.length} من لاعبيك مع منتخباتهم في ${d.name}');
      for (final p in mine) {
        p.morale = min(100, p.morale + (p.natRep == t.champion ? 8 : 2));
        if (p.natRep == t.champion) p.awards.add({'s': season, 'c': d.name, 'k': 'cup'});
      }
    }
    for (final e in t.scorers.entries) {
      final f = e.key.split('|');
      if (f.length == 3 && f[2] == user.name && e.value >= 3) {
        news.insert(0, '⚽ لاعبك ${f[0]} سجّل ${e.value} أهداف في ${d.name}');
        fans = min(100, fans + 1);
      }
    }
  }

  int _clubIdByName(String name) {
    for (final e in foreign.entries) {
      if (e.value.name == name) return e.key;
    }
    for (final t in teams) {
      if (t.name == name) return t.id;
    }
    final i = kWorldClubs.indexWhere((c) => c.name == name);
    if (i < 0) return -1; // نادٍ لم يعد في الدوري (هبط) ولا في سجل العالم
    final reg = kWorldClubs[i];
    final id = 3000 + i;
    final e0 = elo[name] ?? reg.elo.toDouble();
    final s = 65 + (e0 - 1500) / 18;
    final nt = createTeam(rng, id, name, ((s - 55) / 3).round().clamp(1, 10));
    this._applyRealSquad(nt, s);
    foreign[id] = nt;
    elo[name] = e0;
    return id;
  }

  /// يستبدل التشكيلة المولَّدة بتشكيلة حقيقية من بيانات الدوريات المضمّنة إن وُجد النادي
  void _applyRealSquad(Team t, double strength) {
    final en = kClubAlias[t.name];
    final src = en == null ? null : Bundled.teamByName(en);
    if (src == null) return;
    final squad = [for (final ap in src.players) playerFromApi(ap, strength.round().clamp(55, 90))]..sort((a, b) => b.overall.compareTo(a.overall));
    if (squad.length > 28) squad.removeRange(28, squad.length);
    t.squad
      ..clear()
      ..addAll(squad);
    topUpSquad(t, rng);
    t.venue = (src.venue != null && src.venue!.isNotEmpty) ? src.venue : stadiumFor(en!);
    if (hasRealCoach(en!)) t.coach = coachFor(en);
    t.autoPick();
  }

  /// هل تشكيلة هذا النادي حقيقية (وليست مولَّدة)؟
  bool hasRealSquad(Team t) => t.id < 3000 || kClubAlias.containsKey(t.name);

  List<int> _weeksAt(List<double> fr) {
    final w = rounds.length;
    final out = <int>[];
    for (final f in fr) {
      var v = min(w - 2, (f * w).round());
      if (out.isNotEmpty && v <= out.last) v = out.last + 1;
      out.add(v);
    }
    return out;
  }

  /// كأس إنتركونتيننتال كل موسم + كأس العالم للأندية كل 4 مواسم (الموسم 3، 7 ...)
  void _setupWorldCups() {
    ic = null;
    cwc = null;
    euroSuper = null;
    if (!realWorld) return;
    this._setupEuroSuper();
    final userConf = confedOf(country).id;
    // إنتركونتيننتال: أبطال الاتحادات الستة، الأفضل تصنيفاً يتجاوز الدور الأول
    final names = <String>[];
    for (final conf in kConfNames.keys) {
      var n = contChamps[champKey(season - 1, conf)];
      if (n == null) {
        final l = _confClubs(conf)..sort((a, b) => b.$2.compareTo(a.$2));
        n = conf == userConf ? l.first.$1 : _ghostChampion(conf);
        contChamps[champKey(season - 1, conf)] = n;
      }
      names.add(n);
    }
    final ids = [for (final n in names) _clubIdByName(n)].where((i) => i >= 0).toList()..sort((a, b) => eloOf(team(b)).compareTo(eloOf(team(a))));
    ic = Cup(key: 'ic', name: 'كأس إنتركونتيننتال', continental: true, schedule: _weeksAt(const [0.36, 0.42, 0.48]), size: 8, alive: ids)..seeded = true;
    _draw(ic!);
    news.insert(0, '🌍 كأس إنتركونتيننتال: ${names.map((n) => n).join(' • ')}');
    if (season % 4 != 3) return;
    const slots = {'uefa': 12, 'conmebol': 6, 'caf': 4, 'afc': 4, 'concacaf': 5, 'ofc': 1};
    final all = <String>[];
    slots.forEach((conf, n) {
      final got = <String>[];
      for (var s = season - 1; s >= season - 4 && got.length < n; s--) {
        final c = contChamps[champKey(s, conf)];
        if (c != null && !got.contains(c)) got.add(c);
      }
      final cand = _confClubs(conf)..sort((a, b) => b.$2.compareTo(a.$2));
      for (final c in cand) {
        if (got.length >= n) break;
        if (!got.contains(c.$1)) got.add(c.$1);
      }
      all.addAll(got);
    });
    if (all.length != 32) return;
    final cid = [for (final n in all) _clubIdByName(n)].where((i) => i >= 0).toList()..sort((a, b) => eloOf(team(b)).compareTo(eloOf(team(a))));
    if (cid.length != 32) return;
    final pots = [for (var k = 0; k < 4; k++) (cid.sublist(k * 8, k * 8 + 8)..shuffle(rng))];
    final c = Cup(key: 'cwc', name: 'كأس العالم للأندية', continental: true, schedule: _weeksAt(const [0.50, 0.56, 0.62, 0.70, 0.78, 0.86, 0.94]), size: 32, alive: cid)
      ..kind = 1
      ..lpRounds = 3
      ..groups = [
        for (var g = 0; g < 8; g++) [for (final pot in pots) pot[g]]
      ];
    _draw(c);
    cwc = c;
    news.insert(0, '🏆 انطلقت نسخة كأس العالم للأندية هذا الموسم بمشاركة 32 نادياً');
  }

  /// ترتيب شامل للأندية (بما فيها أندية العالم غير الممثَّلة في اللعبة)
  List<(String, String, double, Team?)> worldClubTable() {
    final uc = confedOf(country).id;
    String confOf(Team t) {
      if (t.id >= 3000) {
        final i = kWorldClubs.indexWhere((c) => c.name == t.name);
        return i < 0 ? uc : kWorldClubs[i].conf;
      }
      return uc;
    }

    final out = <(String, String, double, Team?)>[for (final t in worldRanking) (t.name, confOf(t), eloOf(t), t)];
    final have = {for (final e in out) e.$1};
    if (realWorld) {
      for (final c in kWorldClubs) {
        if (c.conf == uc || have.contains(c.name)) continue;
        out.add((c.name, c.conf, elo[c.name] ?? c.elo.toDouble(), null));
      }
    }
    // أندية الدوريات العالمية المحاكاة (تصنيفها من قوتها ثم من نتائجها)
    for (final l in wLeagues) {
      final cf = confedOf(l.country).id;
      for (var i = 0; i < l.names.length; i++) {
        final n = l.names[i];
        if (have.add(n)) out.add((n, cf, elo[n] ?? this._seedElo(n, l.str[i]), null));
      }
    }
    out.sort((a, b) => b.$3.compareTo(a.$3));
    if (clubRkBase.isEmpty) {
      for (var i = 0; i < out.length; i++) {
        clubRkBase[out[i].$1] = i + 1;
      }
    }
    return out;
  }

  // ───────── كأس السوبر والجوائز الفردية ─────────
  void _setupSuper(int champ, int? cupWinner, int runner) {
    final other = (cupWinner == null || cupWinner == champ) ? runner : cupWinner;
    if (other == champ) {
      superCup = null;
      return;
    }
    superCup = Cup(
      key: 'sup',
      name: 'كأس السوبر',
      continental: false,
      schedule: [0],
      size: 2,
      alive: [champ, other],
    );
    _draw(superCup!);
    news.insert(0, '🏟️ كأس السوبر: ${team(champ).name} × ${team(other).name}');
  }

  List<String> _seasonAwards(int pos) {
    this.ensureCeremony();
    return this._applyCeremony();
  }
}
