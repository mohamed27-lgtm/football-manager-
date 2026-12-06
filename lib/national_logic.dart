part of 'game_state.dart';

/// إدارة المنتخبات: إحصاءات حقيقية من سجل المباريات والبطولات، وتدريب منتخب بالمحرك الكامل نفسه
extension NationalLogic on GameState {
  /// لاعبو الأمة في عالم اللعبة (من كل الأندية الحقيقية)، الأفضل أولاً
  List<(Player, Team)> natPlayers(String nation) {
    if (_natIdx == null) _buildNatIdx();
    final l = [...?_natIdx?[nation]]..sort((a, b) => b.$1.overall.compareTo(a.$1.overall));
    return l;
  }

  /// صعوبات الاستدعاء الواقعية: يعيد سبب تعذّر استدعاء اللاعب (أو null إن كان متاحاً).
  /// الإصابة والإيقاف والإرهاق والتقاعد الدولي تسري دائماً؛ ورفض الأندية للإفراج عن نجومها في الودية فقط.
  String? natCallBlock(Player p, {bool friendly = false}) {
    if (p.injuredWeeks > 0) return 'مصاب (${p.injuredWeeks} أسابيع)';
    if (p.suspendedMatches > 0) return 'موقوف';
    if (!p.registered) return 'غير مسجّل في ناديه';
    if (p.age < 17) return 'صغير جداً على المنتخب الأول';
    if (p.age >= 35 || (p.age >= 33 && p.id.hashCode % 3 == 0)) return 'اعتزل اللعب الدولي';
    if (p.fitness < 50) return 'مرهق — ناديه يطلب إراحته';
    if (friendly && p.overall >= 80 && (p.id.hashCode ^ (season * 7919 + nat.winDone.length * 104729)).abs() % 100 < 22) {
      return 'ناديه رفض الإفراج عنه في الودية';
    }
    return null;
  }

  /// أفضل تشكيلة 4-3-3 + مقاعد: حارسان و8 مدافعين... حتى 23 لاعباً
  List<Player> natBestCall(String nation, {int size = 23, bool friendly = false, Set<int> skip = const {}}) {
    // اللاعبون المحترفون المعروفون أولاً، ولا تُكمَّل القائمة بالمواهب المحلية المولَّدة إلا عند النقص
    final all = natPlayers(nation).where((e) => natCallBlock(e.$1, friendly: friendly) == null && !skip.contains(e.$1.id)).map((e) => e.$1).toList()
      ..sort((a, b) => a.filler == b.filler ? 0 : (a.filler ? 1 : -1));
    final out = <Player>[];
    void take(Pos p, int n) => out.addAll(all.where((x) => x.pos == p && !out.contains(x)).take(n));
    take(Pos.gk, 3);
    take(Pos.def, 8);
    take(Pos.mid, 8);
    take(Pos.att, 5);
    for (final p in all) {
      if (out.length >= size) break;
      if (!out.contains(p)) out.add(p);
    }
    return out.take(size).toList();
  }

  /// سجل المنتخب: انتصارات/تعادلات/هزائم/أهداف من المباريات الدولية والبطولات المسجّلة
  ({int w, int d, int l, int gf, int ga, int titles}) natRecord(String n) {
    var w = 0, d = 0, l = 0, gf = 0, ga = 0, t = 0;
    void add(int f, int a) {
      gf += f;
      ga += a;
      if (f > a) {
        w++;
      } else if (f == a) {
        d++;
      } else {
        l++;
      }
    }

    for (final x in nat.log) {
      if (x[2] == n) add(x[4] as int, x[5] as int);
      if (x[3] == n) add(x[5] as int, x[4] as int);
    }
    for (final h in nat.history) {
      for (final m in h.matches) {
        if (m.a == n) add(m.ag, m.bg);
        if (m.b == n) add(m.bg, m.ag);
      }
      if (h.champion == n) t++;
    }
    return (w: w, d: d, l: l, gf: gf, ga: ga, titles: t);
  }

  /// هدّافو المنتخب في البطولات المسجّلة (لاعب ← أهداف)
  List<(String, int)> natScorers(String n) {
    final m = <String, int>{};
    for (final h in nat.history) {
      h.scorers.forEach((k, v) {
        final p = k.split('|');
        if (p.length >= 2 && p[1] == n) m[p[0]] = (m[p[0]] ?? 0) + v;
      });
    }
    final l = m.entries.map((e) => (e.key, e.value)).toList()..sort((a, b) => b.$2.compareTo(a.$2));
    return l;
  }

  /// فريق منتخب قابل للعب بالمحرك: من استدعاءات المدرب أو أفضل لاعبي الأمة
  Team _natTeam(String nation, {List<Player>? call}) {
    final squad = [...(call != null && call.length >= 14 ? call : natBestCall(nation))];
    final t = Team(id: 200000 + (nation.hashCode & 0xffff), name: nation, reputation: 4, squad: squad, budget: 0);
    if (squad.length < 14) {
      topUpSquad(t, rng);
    } else {
      // لا مراكز ناقصة: أكمل بلاعبين مساعدين إن غاب حارس أو فئة كاملة
      final hasGk = squad.any((p) => p.pos == Pos.gk);
      if (!hasGk) topUpSquad(t, rng);
    }
    t.autoPick();
    return t;
  }

  List<Player> get natCalled => natCalledFor(false);

  /// قائمتك الفعلية: من اخترتهم ممن لا مانع من استدعائهم الآن، وتُكمَّل تلقائياً إن نقصت عن 14
  List<Player> natCalledFor(bool friendly, {Set<int> skip = const {}}) {
    final job = natJob;
    if (job == null) return const [];
    final ids = natCall.toSet();
    final pool = [for (final e in natPlayers(job)) e.$1];
    final l = [for (final p in pool) if (ids.contains(p.id) && !skip.contains(p.id) && natCallBlock(p, friendly: friendly) == null) p];
    if (l.length >= 14) return l;
    final have = {for (final p in l) p.id};
    return [...l, ...natBestCall(job, friendly: friendly, skip: {...skip, ...have})].take(max(14, l.length)).toList();
  }

  /// عروض المنتخبات تأتي حسب حاجة المنتخب: نتائج متعثرة أو تصنيف يتراجع، وبما يناسب سمعتك
  void _natOffersTick() {
    natOffers.removeWhere((o) => --o.ttl <= 0);
    if (natJob != null || seasonOver || natOffers.length >= 2 || mgrRep < 55) return;
    if (rng.nextDouble() > 0.035 + (mgrRep - 55) / 900) return;
    ensureNat();
    final rank = nat.pubRanking;
    // مستوى المنتخبات المناسب لسمعتك: كلما زادت سمعتك طُرحت عليك منتخبات أقوى
    final top = (60 - (mgrRep - 55) * 1.1).clamp(5, 70).toInt();
    final cand = <(String, double)>[];
    for (var i = 0; i < min(rank.length, top + 40); i++) {
      final n = rank[i];
      if (natOffers.any((o) => o.club == n) || natPlayers(n).length < 14) continue;
      final r = natRecord(n);
      final games = r.w + r.d + r.l;
      final need = games == 0 ? 0.35 : (r.l + 0.5 * r.d) / games;
      final fit = 1 - ((i - top).abs() / 50).clamp(0.0, 1.0).toDouble();
      cand.add((n, 0.55 * need + 0.35 * fit + 0.1 * rng.nextDouble()));
    }
    if (cand.isEmpty) return;
    cand.sort((a, b) => b.$2.compareTo(a.$2));
    final n = cand.first.$1;
    final pos = rank.indexOf(n) + 1;
    final r = natRecord(n);
    final why = r.l > r.w
        ? 'يمرّ المنتخب بنتائج متعثرة ويبحث اتحاده عن مدرب يعيد إليه التوازن'
        : 'يريد اتحاد اللعبة مدرباً بسمعتك لقيادة مرحلة جديدة للمنتخب';
    natOffers.add(JobOffer(n, why, 2, max(1, pos - 6), 0, 0, 14));
    news.insert(0, '💼 اتحاد $n يعرض عليك تدريب المنتخب');
  }

  /// قبول منتخب = ترك النادي (لا تدريب نادٍ ومنتخب معاً). يواصل ناديك اللعب آلياً دون تدخلك.
  String? acceptNatOffer(JobOffer o) {
    if (natJob != null) return 'تدرّب منتخباً بالفعل';
    final n = natPlayers(o.club).length;
    if (n < 11) return 'لا يملك منتخب ${o.club} لاعبين كافيين في عالم اللعبة';
    final old = user.name;
    natJob = o.club;
    natObjective = o.objective;
    natCall = [for (final p in natBestCall(o.club)) p.id];
    natOffers.clear();
    jobOffers.clear();
    renewal = null;
    fired = true;
    resigned = true;
    jobsGen = true;
    news.insert(0, '🤝 تركت تدريب $old وأصبحت مدرباً لمنتخب ${o.club}');
    notifyListeners();
    unawaited(save());
    return null;
  }

  /// اختيار منتخب بنفسك لتدريبه (من قائمة كل المنتخبات): هدف الاتحاد يتناسب مع مرتبته
  String? chooseNatJob(String nation) {
    ensureNat();
    if (natJob != null) return 'تدرّب منتخباً بالفعل';
    if (natPlayers(nation).length < 14) return 'لا يملك منتخب $nation لاعبين كافيين في عالم اللعبة';
    final pos = nat.pubRanking.indexOf(nation) + 1;
    final obj = pos <= 8 ? max(1, pos) : max(1, pos - 6);
    return acceptNatOffer(JobOffer(nation, 'اخترت تدريب هذا المنتخب بنفسك', 3, obj, 0, 0, 1));
  }

  /// ترك المنتخب: تعود بلا نادٍ وتصلك عروض الأندية
  void leaveNatJob() {
    if (natJob == null) return;
    news.insert(0, '👋 غادرت تدريب منتخب $natJob');
    natJob = null;
    natLiveFix.clear();
    natLiveFr = false;
    natCall = [];
    jobsGen = false; // تُولَّد عروض الأندية عند فتح صفحة العروض
    notifyListeners();
    unawaited(save());
  }

  void toggleCall(Player p) {
    if (natJob == null) return;
    if (!natCall.remove(p.id)) {
      if (natCall.length >= 26 || natCallBlock(p) != null) return;
      natCall.add(p.id);
    }
    notifyListeners();
    unawaited(save());
  }

  void autoCall() {
    final j = natJob;
    if (j == null) return;
    natCall = [for (final p in natBestCall(j)) p.id];
    notifyListeners();
    unawaited(save());
  }

  /// مباراة ودية يطلبها المدرب أمام منتخب آخر (بالمحرك الكامل، وتؤثر في التصنيف بوزن الودية)
  String? natFriendly(String opp) {
    final job = natJob;
    if (job == null) return 'لا تدرّب منتخباً';
    if (opp == job) return 'اختر منتخباً آخر';
    ensureNat();
    if (natFriendlyWindow == null) {
      final w = natNextFriendlyWindow;
      return 'المباريات الودية تُلعب في نوافذ الفيفا فقط${w == null ? '' : ' — القادمة: ${GameCalendar.fmtShort(windowDate(w))} (${NatState.winNames[w]})'}';
    }
    if (natFriendlyDone) return 'لُعبت مباراة ودية في هذه النافذة — انتظر النافذة القادمة';
    if (natLiveCur != null || natLiveFix.isNotEmpty) return 'لديك مباراة دولية جاهزة — العبها أولاً';
    natLiveFix
      ..clear()
      ..add((job, opp, false));
    natLiveFr = true;
    notifyListeners();
    return null;
  }

  bool get natFriendlyDone => natFriendlyWeek == week;

  /// نافذة ودية (سبتمبر ونوفمبر ومارس ويونيو؛ أكتوبر للتصفيات فقط) حلّ موعدها هذا الأسبوع ولم تُلعب بعد
  int? get natFriendlyWindow {
    ensureNat();
    if (rounds.isEmpty) return null;
    final end = GameCalendar.weekStart(season, week.clamp(0, 60).toInt()).add(const Duration(days: 7));
    for (final w in const [0, 2, 3, 4]) {
      if (!nat.winDone.contains(w) && windowDate(w).isBefore(end)) return w;
    }
    return null;
  }

  /// أقرب نافذة ودية قادمة
  int? get natNextFriendlyWindow {
    ensureNat();
    for (final w in const [0, 2, 3, 4]) {
      if (!nat.winDone.contains(w)) return w;
    }
    return null;
  }

  /// اسم التظاهرة التي تؤهل إليها التصفيات: أقرب نسخة قادمة لبطولة اتحاد المنتخب أو لكأس العالم
  String natQualLabel(String nation) {
    const contTour = {'uefa': 'euro', 'caf': 'afcon', 'afc': 'asia', 'conmebol': 'copa', 'concacaf': 'gold'};
    final cont = contTour[nat.conf[nation]];
    NatTourDef? best;
    var bestS = 1 << 30;
    for (final t in kNatTours) {
      if (t.key != 'wc' && t.key != cont) continue;
      for (var s = season; s < season + t.cycle; s++) {
        if (s % t.cycle == t.offset) {
          if (s < bestS || (s == bestS && t.key == 'wc')) {
            best = t;
            bestS = s;
          }
          break;
        }
      }
    }
    return 'تصفيات ${best?.name ?? 'كأس العالم'}';
  }

  /// مباراة منتخبي بالمحرك الكامل: تُستدعى من نافذة دولية فتُعيد النتيجة (لطرف أ، لطرف ب)
  (int, int)? _natJobMatch(String a, String b, bool qual) {
    final job = natJob;
    if (job == null || (a != job && b != job)) return null;
    final live = natLiveRes.remove('$a|$b');
    if (live != null) return live;
    // انسحابات اللحظة الأخيرة: إصابة في التدريب أو ظرف طارئ، فيُستبدل اللاعب بالأفضل المتاح
    final out = <Player>[];
    for (final p in natCalledFor(!qual)) {
      if (rng.nextDouble() < 0.025 + (p.fitness < 70 ? 0.03 : 0)) out.add(p);
    }
    if (out.isNotEmpty) {
      news.insert(0, '⚠️ انسحب من قائمة منتخب $job قبل المباراة: ${out.take(3).map((p) => p.name).join('، ')}');
    }
    final mine = _natTeam(job, call: natCalledFor(!qual, skip: {for (final p in out) p.id}));
    final opp = _natTeam(a == job ? b : a);
    final backup = <Player, List<num>>{
      for (final p in [...mine.squad, ...opp.squad]) p: [p.apps, p.goals, p.assists, p.rated, p.ratingSum, p.yellows, p.suspendedMatches],
    };
    final home = a == job ? mine : opp, away = a == job ? opp : mine;
    try {
      final sim = MatchSim(home, away, random: rng);
      sim.simulateAll();
      final hg = sim.home.goals, ag = sim.away.goals;
      final gf = a == job ? hg : ag, ga = a == job ? ag : hg;
      final label = qual ? natQualLabel(job) : 'ودية';
      natJobLog.insert(0, [season, a == job ? b : a, gf, ga, qual ? 0 : 1, a == job ? 1 : 0, label]);
      if (natJobLog.length > 60) natJobLog.removeLast();
      news.insert(0, '🏅 منتخب $job: $gf-$ga أمام ${a == job ? b : a} ($label)');
      return (hg, ag);
    } catch (_) {
      return null;
    } finally {
      backup.forEach((p, v) {
        p.apps = v[0].toInt();
        p.goals = v[1].toInt();
        p.assists = v[2].toInt();
        p.rated = v[3].toInt();
        p.ratingSum = v[4].toDouble();
        p.yellows = v[5].toInt();
        p.suspendedMatches = v[6].toInt();
      });
    }
  }

  // ───────── مباراة المنتخب المباشرة (نفس شاشة مباراة النادي) ─────────

  /// مباريات منتخبك الرسمية في نافذة تصفيات (جولتان)
  List<(String, String, bool)> natWindowFixtures(int wid) {
    final job = natJob;
    if (job == null || wid > 2) return const [];
    ensureNat();
    if (nat.qg.isEmpty || nat.qSeason != season) nat.drawQualifiers(rng, season);
    final out = <(String, String, bool)>[];
    for (var k = 0; k < 2 && nat.qRound + k < NatState.qRounds; k++) {
      for (final groups in nat.qg.values) {
        for (final g in groups) {
          if (!g.contains(job)) continue;
          for (final m in NatState.groupRound(g, nat.qRound + k)) {
            if (m.$1 == job || m.$2 == job) out.add((m.$1, m.$2, true));
          }
        }
      }
    }
    return out;
  }

  /// يجهّز أول مباراة معلّقة بالمحرك الكامل (تشكيلتك المستدعاة) ويضعها في شاشة المباراة
  bool natBeginLive() {
    final job = natJob;
    if (job == null || natLiveFix.isEmpty || natLiveCur != null) return false;
    final f = natLiveFix.first;
    if (f.$1 != job && f.$2 != job) {
      natLiveFix.clear();
      natLiveFr = false;
      natLiveWin = -1;
      return false;
    }
    final qual = f.$3;
    final out = <Player>[];
    for (final p in natCalledFor(!qual)) {
      if (rng.nextDouble() < 0.025 + (p.fitness < 70 ? 0.03 : 0)) out.add(p);
    }
    if (out.isNotEmpty) {
      news.insert(0, '⚠️ انسحب من قائمة منتخب $job قبل المباراة: ${out.take(3).map((p) => p.name).join('، ')}');
    }
    final mine = _natTeam(job, call: natCalledFor(!qual, skip: {for (final p in out) p.id}));
    final opp = _natTeam(f.$1 == job ? f.$2 : f.$1);
    natLiveBackup = {
      for (final p in [...mine.squad, ...opp.squad]) p: [p.apps, p.goals, p.assists, p.rated, p.ratingSum, p.yellows, p.suspendedMatches],
    };
    final home = f.$1 == job ? mine : opp, away = f.$1 == job ? opp : mine;
    natLiveCur = f;
    sim = _newSim(home, away, 'nat', userHome: f.$1 == job, userAway: f.$2 == job);
    notifyListeners();
    return true;
  }

  void _natRestore() {
    natLiveBackup?.forEach((p, v) {
      p.apps = v[0].toInt();
      p.goals = v[1].toInt();
      p.assists = v[2].toInt();
      p.rated = v[3].toInt();
      p.ratingSum = v[4].toDouble();
      p.yellows = v[5].toInt();
      p.suspendedMatches = v[6].toInt();
    });
    natLiveBackup = null;
  }

  /// نهاية مباراة المنتخب المباشرة: تُسجَّل النتيجة، وعند انتهاء مباريات النافذة تُكمَل بقية المنتخبات
  void finishNatLive() {
    final f = natLiveCur, s = sim, job = natJob;
    natLiveCur = null;
    sim = null;
    if (f == null || s == null || job == null) {
      _natRestore();
      notifyListeners();
      return;
    }
    s.simulateAll();
    _natRestore();
    final a = f.$1, b = f.$2, qual = f.$3;
    final hg = s.home.goals, ag = s.away.goals;
    final gf = a == job ? hg : ag, ga = a == job ? ag : hg;
    final label = qual ? natQualLabel(job) : 'ودية';
    natJobLog.insert(0, [season, a == job ? b : a, gf, ga, qual ? 0 : 1, a == job ? 1 : 0, label]);
    if (natJobLog.length > 60) natJobLog.removeLast();
    news.insert(0, '🏅 منتخب $job: $gf-$ga أمام ${a == job ? b : a} ($label)');
    if (natLiveFr) {
      natLiveFr = false;
      natLiveFix.clear();
      nat.apply(a, b, hg, ag, 10, fifa: 1.0);
      nat.log.add([season, 9, a, b, hg, ag, 1]);
      natFriendlyWeek = week;
    } else {
      natLiveRes['$a|$b'] = (hg, ag);
      if (natLiveFix.isNotEmpty) natLiveFix.removeAt(0);
      if (natLiveFix.isEmpty) {
        final w = natLiveWin;
        natLiveWin = -1;
        if (w >= 0) this._playIntl(w);
        natLiveRes.clear();
      }
    }
    unawaited(save());
    notifyListeners();
  }
}
