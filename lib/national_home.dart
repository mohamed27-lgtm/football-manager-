import 'package:flutter/material.dart' hide Text;
import 'flags.dart';
import 'nat_crests.dart';
import 'game_state.dart';
import 'i18n.dart';
import 'lineup_pages.dart';
import 'match_pages.dart' show whiteBtn;
import 'match_screen.dart' show playNatMatch;
import 'national_team_screen.dart';
import 'dual_screen.dart';
import 'ranking_screen.dart';
import 'widgets.dart';

/// واجهة مدرب المنتخب: مختلفة عن واجهة النادي — تصنيف فيفا، النافذة الدولية القادمة، الاستدعاءات والنتائج
class NationalDashboard extends StatelessWidget {
  final GameState gs;
  const NationalDashboard({super.key, required this.gs});

  String _date(DateTime d) => '${d.day}/${d.month}/${d.year}';

  Widget _kpi(String v, String l, IconData ic, Color c) => Expanded(
        child: Column(children: [
          Icon(ic, size: 18, color: c),
          const SizedBox(height: 4),
          FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900, color: c))),
          const SizedBox(height: 2),
          Text(l, style: const TextStyle(color: kMuted, fontSize: 11.5)),
        ]),
      );

  Widget _bar(String l, double v, String t, Color c) => Column(children: [
        Row(children: [
          Expanded(child: Text(l, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
          Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 12.5)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: v, minHeight: 8, backgroundColor: kLine, color: c)),
      ]);

  @override
  Widget build(BuildContext context) {
    final n = gs.natJob!;
    gs.ensureNat();
    final rank = gs.nat.pubRanking;
    final pos = rank.indexOf(n) + 1;
    final pts = gs.nat.pub[n] ?? gs.nat.rating(n);
    final w = gs.nextWindow;
    final called = gs.natCalled;
    final r = gs.natRecord(n);
    final ok = gs.natObjective <= 0 || (pos > 0 && pos <= gs.natObjective);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 14, 16, 24), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0xFF14543C), Color(0xFF0B2A20)]),
        ),
        child: Row(children: [
          NatCrest(n, size: 64),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('منتخب $n', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: Colors.white)),
              const SizedBox(height: 4),
              Text('المدرب • ${gs.mgrTier}', style: const TextStyle(color: Colors.white70, fontSize: 12.5)),
              Text('هدف الاتحاد: تصنيف فيفا ${gs.natObjective > 0 ? gs.natObjective : '—'} أو أفضل', style: TextStyle(color: ok ? const Color(0xFF9FE6C6) : const Color(0xFFFFB4A6), fontSize: 12.5)),
            ]),
          ),
          Column(children: [
            Text(pos > 0 ? '#$pos' : '—', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: kGold)),
            const Text('تصنيف فيفا', style: TextStyle(fontSize: 11, color: Colors.white70)),
            Text(pts.toStringAsFixed(1), style: const TextStyle(fontSize: 11, color: Colors.white60)),
          ]),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
        child: Row(children: [
          _kpi('${r.w + r.d + r.l}', 'مباريات', Icons.sports_soccer_rounded, kMuted),
          _kpi('${r.w}-${r.d}-${r.l}', 'ف-ت-خ', Icons.timeline_rounded, const Color(0xFF1FA58A)),
          _kpi('${r.gf}:${r.ga}', 'الأهداف', Icons.sports_score_rounded, const Color(0xFF2F7BE6)),
          _kpi('${r.titles}', 'ألقاب', Icons.emoji_events_rounded, kGold),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
        child: Column(children: [
          _bar('هدف الاتحاد', gs.natObjective <= 0 ? 1.0 : (pos <= 0 ? 0.0 : (gs.natObjective / pos).clamp(0.0, 1.0).toDouble()), gs.natObjective <= 0 ? 'لا هدف' : (ok ? 'محقق: #$pos' : 'الحالي #$pos • المطلوب #${gs.natObjective}'), ok ? const Color(0xFF1FA58A) : const Color(0xFFE5533D)),
          const SizedBox(height: 12),
          _bar('القائمة المستدعاة', (called.length / 26).clamp(0.0, 1.0).toDouble(), '${called.length} / 26', called.length >= 23 ? const Color(0xFF1FA58A) : const Color(0xFFF5A524)),
          const SizedBox(height: 12),
          _bar('قوة القائمة', ((called.isEmpty ? 0 : called.fold<int>(0, (a, p) => a + p.overall) / called.length) / 100).clamp(0.0, 1.0).toDouble(), called.isEmpty ? '—' : 'متوسط ${(called.fold<int>(0, (a, p) => a + p.overall) / called.length).toStringAsFixed(1)}', const Color(0xFF2F7BE6)),
        ]),
      ),
      const SizedBox(height: 12),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
        child: Row(children: [
          const Icon(Icons.event_rounded, color: kPrimary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('النافذة الدولية القادمة', style: TextStyle(fontWeight: FontWeight.w900)),
              Text(w == null ? 'لا نوافذ متبقية هذا الموسم' : '${_date(gs.windowDate(w))} • بعد ${gs.windowDate(w).difference(gs.today).inDays.clamp(0, 999)} يوماً', style: const TextStyle(color: kMuted, fontSize: 12.5)),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      if (gs.natLiveFix.isNotEmpty && gs.natLiveCur == null) ...[
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kPrimary, width: 1.6)),
          child: Column(children: [
            Row(children: [
              const Icon(Icons.sports_soccer_rounded, color: kPrimary),
              const SizedBox(width: 10),
              const Expanded(child: Text('مباراة دولية جاهزة', style: TextStyle(fontWeight: FontWeight.w900))),
              Text(gs.natLiveFr ? 'ودية' : gs.natQualLabel(n), style: const TextStyle(color: kMuted, fontSize: 12)),
            ]),
            const SizedBox(height: 10),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              NatCrest(gs.natLiveFix.first.$1, size: 34),
              const SizedBox(width: 8),
              Flexible(child: Text('${gs.natLiveFix.first.$1}  ×  ${gs.natLiveFix.first.$2}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
              const SizedBox(width: 8),
              NatCrest(gs.natLiveFix.first.$2, size: 34),
            ]),
            const SizedBox(height: 10),
            GradientButton(label: gs.natLiveFix.length > 1 ? 'العب المباراة (${gs.natLiveFix.length} متبقية)' : 'العب المباراة', icon: Icons.play_arrow_rounded, onPressed: () => playNatMatch(context, gs)),
          ]),
        ),
        const SizedBox(height: 12),
      ],
      Row(children: [
        Expanded(child: GradientButton(label: gs.seasonOver ? 'ابدأ موسماً جديداً' : 'متابعة الأسبوع', icon: Icons.play_arrow_rounded, onPressed: gs.seasonOver ? gs.startNewSeason : gs.spectateRound)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: whiteBtn('الاستدعاءات (${called.length})', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => CallupScreen(gs: gs))), icon: Icons.groups_rounded)),
        const SizedBox(width: 8),
        Expanded(child: whiteBtn('صفحة المنتخب', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NationScreen(gs: gs, nation: n))), icon: Icons.flag_rounded)),
      ]),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: whiteBtn('مزدوجو الجنسية', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DualScreen(gs: gs))), icon: Icons.swap_horiz_rounded)),
        const SizedBox(width: 8),
        Expanded(child: whiteBtn('الترتيب العالمي', () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RankingScreen(gs: gs))), icon: Icons.leaderboard_rounded)),
      ]),
      const SizedBox(height: 14),
      const Text('نتائج منتخبك', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
      const SizedBox(height: 8),
      if (gs.natJobLog.isEmpty)
        const Panel(child: EmptyState(icon: Icons.sports_soccer_rounded, title: 'لا مباريات بعد', subtitle: 'تُلعب مباريات المنتخب في النوافذ الدولية بالمحرك الكامل. تابع الأسابيع.'))
      else
        for (final l in gs.natJobLog.take(8))
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(12), border: Border.all(color: kLine)),
            child: Row(children: [
              NatCrest('${l[1]}', size: 28),
              const SizedBox(width: 10),
              Expanded(child: Text('${l[1]} • ${l.length > 6 ? l[6] : ((l[4] as int) == 0 ? 'تصفيات رسمية' : 'ودية')}', style: const TextStyle(fontWeight: FontWeight.w700))),
              Text('${l[2]}-${l[3]}', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: (l[2] as int) > (l[3] as int) ? const Color(0xFF1FA58A) : ((l[2] as int) < (l[3] as int) ? const Color(0xFFE5533D) : kMuted))),
            ]),
          ),
      const SizedBox(height: 14),
      OutlinedButton.icon(
        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 50), foregroundColor: const Color(0xFFE5533D), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
        onPressed: () async {
          final ok = await confirmDialog(context, title: 'مغادرة المنتخب', body: 'ستتوقف عن تدريب منتخب $n وتبحث عن نادٍ جديد.', confirm: 'مغادرة', danger: true);
          if (ok == true) gs.leaveNatJob();
        },
        icon: const Icon(Icons.logout_rounded),
        label: const Text('ترك المنتخب'),
      ),
    ]);
  }
}

/// صفحة النادي المقفلة أثناء تدريب منتخب
class NatLocked extends StatelessWidget {
  final GameState gs;
  const NatLocked({super.key, required this.gs});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline_rounded, size: 46, color: kMuted),
            const SizedBox(height: 12),
            Text('أنت مدرب منتخب ${gs.natJob}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 6),
            const Text('لا يمكن تدريب نادٍ ومنتخب معاً، وناديك السابق يلعب آلياً. أدِر المنتخب من الرئيسية.', textAlign: TextAlign.center, style: TextStyle(color: kMuted, height: 1.5)),
          ]),
        ),
      );
}
