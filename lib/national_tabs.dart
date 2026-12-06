import 'package:flutter/material.dart' hide Text;
import 'dual_screen.dart';
import 'game_state.dart';
import 'i18n.dart';
import 'lineup_pages.dart';
import 'match_pages.dart' show whiteBtn;
import 'models.dart';
import 'nat_crests.dart';
import 'national_team_screen.dart';
import 'ranking_screen.dart';
import 'widgets.dart';
import 'world.dart';

/// أقسام مدرب المنتخب: المنتخب • المسابقات • الكشافة • الاتحاد (الرئيسية في national_home.dart)

Widget _box(Widget child, {EdgeInsets? margin}) => Container(
      margin: margin ?? const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
      child: child,
    );

Color _resColor(int a, int b) => a > b ? const Color(0xFF1FA58A) : (a < b ? const Color(0xFFE5533D) : kMuted);

// ───────────────────────── المنتخب ─────────────────────────

class NatSquadTab extends StatelessWidget {
  final GameState gs;
  const NatSquadTab({super.key, required this.gs});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: gs,
        builder: (context, _) {
          final n = gs.natJob!;
          final called = gs.natCalled;
          final avg = called.isEmpty ? 0 : called.fold<int>(0, (a, p) => a + p.overall) / called.length;
          final clubOf = {for (final e in gs.natPlayers(n)) e.$1.id: e.$2.name};
          return ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
            _box(Row(children: [
              NatCrest(n, size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('منتخب $n', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                  Text('${called.length} مستدعى • متوسط ${avg.toStringAsFixed(1)}', style: const TextStyle(color: kMuted, fontSize: 12.5)),
                ]),
              ),
            ])),
            Row(children: [
              Expanded(child: blueBtn('الاستدعاءات', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CallupScreen(gs: gs))), icon: Icons.groups_rounded)),
              const SizedBox(width: 8),
              Expanded(child: blueBtn('تعبئة تلقائية', gs.autoCall, icon: Icons.auto_fix_high_rounded)),
            ]),
            const SizedBox(height: 12),
            for (final pos in Pos.values) ...[
              if (called.any((p) => p.pos == pos)) sectionTitle(pos.label),
              for (final p in called.where((p) => p.pos == pos))
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(12), border: Border.all(color: kLine)),
                  child: Row(children: [
                    playerFace(p, 38),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Flexible(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
                          if (p.filler)
                            Container(
                              margin: const EdgeInsetsDirectional.only(start: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                              decoration: BoxDecoration(color: const Color(0x22F5A524), borderRadius: BorderRadius.circular(8)),
                              child: const Text('موهبة محلية', style: TextStyle(fontSize: 10.5, color: Color(0xFFB97A00), fontWeight: FontWeight.w800)),
                            ),
                        ]),
                        Text('${p.pos.short} • ${p.age} سنة • ${clubOf[p.id] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 11.5)),
                      ]),
                    ),
                    ratingRing(p.overall, size: 36),
                  ]),
                ),
            ],
            if (called.isEmpty) const EmptyState(icon: Icons.groups_outlined, title: 'لا مستدعون', subtitle: 'اضغط «تعبئة تلقائية» لاختيار أفضل لاعبي المنتخب.'),
          ]);
        },
      );
}

// ───────────────────────── المسابقات ─────────────────────────

class NatCompetitionsTab extends StatefulWidget {
  final GameState gs;
  const NatCompetitionsTab({super.key, required this.gs});
  @override
  State<NatCompetitionsTab> createState() => _NatCompetitionsTabState();
}

class _NatCompetitionsTabState extends State<NatCompetitionsTab> {
  int sub = 0;
  GameState get gs => widget.gs;

  Widget _chips() {
    const l = ['التصفيات', 'البطولات', 'الودّيات'];
    return Container(
      color: kCard,
      child: Row(children: [
        for (final e in l.indexed)
          Expanded(
            child: InkWell(
              onTap: () => setState(() => sub = e.$1),
              child: Container(
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: sub == e.$1 ? kPrimary : Colors.transparent, width: 3))),
                child: Text(e.$2, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: sub == e.$1 ? kPrimary : kMuted)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _results(Iterable<List<dynamic>> rows) => Column(children: [
        for (final l in rows)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(12), border: Border.all(color: kLine)),
            child: Row(children: [
              NatCrest('${l[1]}', size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text('${l[1]} • ${l.length > 6 ? l[6] : ((l[4] as int) == 0 ? 'تصفيات رسمية' : 'ودية')}', style: const TextStyle(fontWeight: FontWeight.w700))),
              Text('${l[2]}-${l[3]}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: _resColor(l[2] as int, l[3] as int))),
            ]),
          ),
      ]);

  Widget _qual(BuildContext context) {
    final n = gs.natJob!;
    gs.ensureNat();
    final conf = gs.nat.conf[n];
    final groups = gs.nat.qg[conf] ?? const <List<String>>[];
    List<String>? mine;
    for (final g in groups) {
      if (g.contains(n)) mine = g;
    }
    final rows = gs.natJobLog.where((l) => (l[4] as int) == 0).take(10);
    return ListView(padding: const EdgeInsets.all(14), children: [
      _box(Row(children: [
        const Icon(Icons.emoji_events_rounded, color: kPrimary),
        const SizedBox(width: 10),
        Expanded(child: Text(gs.natQualLabel(n), style: const TextStyle(fontWeight: FontWeight.w900))),
        Text('الجولة ${gs.nat.qRound}/${NatState.qRounds}', style: const TextStyle(color: kMuted, fontSize: 12.5)),
      ])),
      if (mine == null)
        const EmptyState(icon: Icons.groups_outlined, title: 'لا مجموعة تصفيات حالياً', subtitle: 'تُسحب مجموعات التصفيات مع بداية دورة جديدة.')
      else
        _box(Column(children: [
          Row(children: const [
            Expanded(flex: 4, child: Text('المنتخب', style: TextStyle(color: kMuted, fontSize: 12))),
            Expanded(child: Text('نقاط', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 12))),
            Expanded(child: Text('فارق', textAlign: TextAlign.center, style: TextStyle(color: kMuted, fontSize: 12))),
          ]),
          const Divider(height: 14),
          for (final t in ([...mine]..sort((a, b) {
            final c = (gs.nat.qp[b] ?? 0).compareTo(gs.nat.qp[a] ?? 0);
            return c != 0 ? c : (gs.nat.qgd[b] ?? 0).compareTo(gs.nat.qgd[a] ?? 0);
          })).indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
              decoration: BoxDecoration(color: t.$2 == n ? kPrimary.withOpacity(0.12) : null, borderRadius: BorderRadius.circular(8), border: Border(right: BorderSide(color: t.$1 < 2 ? const Color(0xFF1FA58A) : Colors.transparent, width: 4))),
              child: Row(children: [
                Expanded(flex: 4, child: Row(children: [NatCrest(t.$2, size: 22), const SizedBox(width: 8), Flexible(child: Text(t.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: t.$2 == n ? FontWeight.w900 : FontWeight.w600)))])),
                Expanded(child: Text('${gs.nat.qp[t.$2] ?? 0}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900))),
                Expanded(child: Text('${(gs.nat.qgd[t.$2] ?? 0) > 0 ? '+' : ''}${gs.nat.qgd[t.$2] ?? 0}', textAlign: TextAlign.center)),
              ]),
            ),
          const SizedBox(height: 8),
          const Row(children: [Icon(Icons.square_rounded, size: 10, color: Color(0xFF1FA58A)), SizedBox(width: 6), Text('الأول والثاني في المجموعة', style: TextStyle(color: kMuted, fontSize: 11.5))]),
        ])),
      sectionTitle('نتائج منتخبك في التصفيات'),
      if (rows.isEmpty) const Panel(child: EmptyState(icon: Icons.sports_soccer_rounded, title: 'لا مباريات بعد', subtitle: 'تُلعب في النوافذ الدولية.')) else _results(rows),
    ]);
  }

  Widget _tours(BuildContext context) {
    final n = gs.natJob!;
    final h = gs.nat.history.reversed.toList();
    return ListView(padding: const EdgeInsets.all(14), children: [
      if (h.isEmpty)
        const EmptyState(icon: Icons.emoji_events_outlined, title: 'لا بطولات منتهية بعد', subtitle: 'تُقام البطولات الكبرى في أوقاتها (كأس العالم كل 4 سنوات).')
      else
        for (final t in h)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(14), border: Border.all(color: t.champion == n ? kGold : kLine, width: t.champion == n ? 2 : 1)),
            child: Row(children: [
              Icon(Icons.emoji_events_rounded, color: t.champion == n ? kGold : kMuted),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${t.name} • موسم ${t.season}', style: const TextStyle(fontWeight: FontWeight.w900)),
                  if (t.champion != null) Text('البطل: ${t.champion}${t.runnerUp == null ? '' : ' • الوصيف: ${t.runnerUp}'}', style: const TextStyle(color: kMuted, fontSize: 12.5)),
                ]),
              ),
              if (t.champion != null) NatCrest(t.champion!, size: 30),
            ]),
          ),
    ]);
  }

  Widget _friendly(BuildContext context) {
    final n = gs.natJob!;
    final rows = gs.natJobLog.where((l) => (l[4] as int) != 0).take(10);
    return ListView(padding: const EdgeInsets.all(14), children: [
      _box(Row(children: [
        const Icon(Icons.sports_soccer_rounded, color: kPrimary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
              gs.natFriendlyWindow != null
                  ? (gs.natFriendlyDone ? 'لعبت ودية في هذه النافذة — الوديات الأخرى في النوافذ القادمة' : 'نافذة الفيفا الآن: يمكنك لعب ودية بمنتخب $n')
                  : 'الودية تُلعب في نوافذ الفيفا فقط',
              style: const TextStyle(fontSize: 12.5, height: 1.5)),
        ),
      ])),
      sectionTitle('نتائج الوديات'),
      if (rows.isEmpty) const Panel(child: EmptyState(icon: Icons.sports_soccer_rounded, title: 'لا وديات بعد', subtitle: 'اختر خصماً من صفحة أي منتخب في نافذة الفيفا.')) else _results(rows),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: gs,
        builder: (context, _) => Column(children: [
          _chips(),
          Expanded(child: switch (sub) { 1 => _tours(context), 2 => _friendly(context), _ => _qual(context) }),
        ]),
      );
}

// ───────────────────────── الكشافة ─────────────────────────

class NatScoutTab extends StatelessWidget {
  final GameState gs;
  const NatScoutTab({super.key, required this.gs});

  @override
  Widget build(BuildContext context) => Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          child: _box(Row(children: [
            const Icon(Icons.person_search_rounded, color: kPrimary),
            const SizedBox(width: 10),
            const Expanded(child: Text('لاعبو الجاليات ومزدوجو الجنسية ممن يحق لهم تمثيل منتخبك ولم يلتزموا بمنتخب آخر.', style: TextStyle(fontSize: 12.5, height: 1.5))),
          ])),
        ),
        Expanded(child: DualBody(gs: gs)),
      ]);
}

// ───────────────────────── الاتحاد ─────────────────────────

class NatFederationTab extends StatelessWidget {
  final GameState gs;
  const NatFederationTab({super.key, required this.gs});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: gs,
        builder: (context, _) {
          final n = gs.natJob!;
          gs.ensureNat();
          final rank = gs.nat.pubRanking;
          final pos = rank.indexOf(n) + 1;
          final r = gs.natRecord(n);
          final tops = gs.natScorers(n);
          final ok = gs.natObjective <= 0 || (pos > 0 && pos <= gs.natObjective);
          return ListView(padding: const EdgeInsets.fromLTRB(14, 12, 14, 24), children: [
            _box(Column(children: [
              Row(children: [
                const Icon(Icons.flag_rounded, color: kPrimary),
                const SizedBox(width: 8),
                const Expanded(child: Text('هدف الاتحاد', style: TextStyle(fontWeight: FontWeight.w900))),
                Text(gs.natObjective > 0 ? 'تصنيف فيفا ${gs.natObjective} أو أفضل' : 'لا هدف محدد', style: TextStyle(color: ok ? const Color(0xFF1FA58A) : const Color(0xFFE5533D), fontWeight: FontWeight.w800, fontSize: 12.5)),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.leaderboard_rounded, color: kMuted, size: 20),
                const SizedBox(width: 8),
                const Expanded(child: Text('تصنيفك الحالي')),
                Text(pos > 0 ? '#$pos' : '—', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: kPrimary)),
              ]),
              const SizedBox(height: 4),
              Row(children: [
                const Icon(Icons.workspace_premium_rounded, color: kMuted, size: 20),
                const SizedBox(width: 8),
                const Expanded(child: Text('مستوى المدرب')),
                Text(gs.mgrTier, style: const TextStyle(fontWeight: FontWeight.w800)),
              ]),
            ])),
            _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('تاريخ المنتخب', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              const SizedBox(height: 8),
              Row(children: [
                _k('${r.w + r.d + r.l}', 'مباريات'),
                _k('${r.w}-${r.d}-${r.l}', 'ف-ت-خ'),
                _k('${r.gf}:${r.ga}', 'الأهداف'),
                _k('${r.titles}', 'ألقاب'),
              ]),
              if (tops.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('أكثر الهدّافين في البطولات', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
                for (final s in tops.take(3)) Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [Expanded(child: Text(s.$1)), Text('${s.$2}', style: const TextStyle(fontWeight: FontWeight.w900))])),
              ],
            ])),
            Row(children: [
              Expanded(child: whiteBtn('صفحة المنتخب', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NationScreen(gs: gs, nation: n))), icon: Icons.flag_rounded)),
              const SizedBox(width: 8),
              Expanded(child: whiteBtn('الترتيب العالمي', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RankingScreen(gs: gs))), icon: Icons.leaderboard_rounded)),
            ]),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), foregroundColor: const Color(0xFFE5533D), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              onPressed: () async {
                final ok2 = await confirmDialog(context, title: 'مغادرة المنتخب', body: 'ستتوقف عن تدريب منتخب $n وتبحث عن نادٍ جديد.', confirm: 'مغادرة', danger: true);
                if (ok2 == true) gs.leaveNatJob();
              },
              icon: const Icon(Icons.logout_rounded),
              label: const Text('ترك المنتخب'),
            ),
          ]);
        },
      );

  Widget _k(String v, String l) => Expanded(
        child: Column(children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17))),
          Text(l, style: const TextStyle(color: kMuted, fontSize: 11.5)),
        ]),
      );
}
