import 'dart:math' as math;
import 'package:flutter/material.dart' hide Text;
import 'i18n.dart';
import 'compare.dart';
import 'data.dart' show subAr;
import 'flags.dart';
import 'game_state.dart';
import 'models.dart';
import 'negotiation.dart';
import 'player_card_extras.dart';
import 'transfers.dart';
import 'widgets.dart';
import 'loan_plan.dart';
import 'trophies.dart';

String? statusOf(Player p) => p.injuredWeeks > 0
    ? (p.injType == null ? 'مصاب (${p.injuredWeeks} أسبوع)' : 'مصاب: ${p.injType} (${p.injuredWeeks} أسبوع)')
    : p.suspendedMatches > 0
        ? 'موقوف'
        : !p.registered
            ? 'غير مسجّل'
            : (p.yellows % 5 == 4 ? 'إنذار من الإيقاف (${p.yellows})' : (p.load >= 65 ? 'مرهق — خطر إصابة' : (p.adapt >= 3 ? 'يتأقلم (${p.adapt} أسابيع)' : null)));

class PlayerTile extends StatelessWidget {
  final Player p;
  final VoidCallback onTap;
  final Widget? trailing;
  const PlayerTile({super.key, required this.p, required this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final st = statusOf(p);
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(children: [
          statusFace(p, 48, ring: posColor(p.pos), ringWidth: 2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
                if (p.nat != null && p.nat!.isNotEmpty) ...[const SizedBox(width: 6), FlagBadge(p.nat!, size: 16)],
              ]),
              const SizedBox(height: 3),
              Wrap(spacing: 6, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
                PosChip(p.pos),
                if (p.sub != null && p.sub!.isNotEmpty) Text(subAr(p.sub), style: const TextStyle(color: kMuted, fontSize: 11.5)),
                Text('${p.age} سنة', style: const TextStyle(color: kMuted, fontSize: 12)),
                if (p.ovDelta != 0) Text(p.ovDelta > 0 ? '▲ +${p.ovDelta}' : '▼ ${p.ovDelta}', style: TextStyle(color: p.ovDelta > 0 ? const Color(0xFF1FA58A) : const Color(0xFFE5533D), fontSize: 11.5, fontWeight: FontWeight.w900)),
                if (p.formTrend != 0) Text(p.formTrend > 0 ? '▲ فورمة' : '▼ فورمة', style: TextStyle(color: p.formTrend > 0 ? const Color(0xFF1FA58A) : const Color(0xFFE5533D), fontSize: 11.5, fontWeight: FontWeight.w800)),
                if (st != null) Text(st, style: const TextStyle(color: Color(0xFFFF7043), fontSize: 12)),
                for (final t in p.traits.take(2)) Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: const Color(0xFF6A6FC4).withOpacity(0.15), borderRadius: BorderRadius.circular(6)), child: Text(t, style: const TextStyle(color: Color(0xFF6A6FC4), fontSize: 10.5, fontWeight: FontWeight.w700))),
              ]),
            ]),
          ),
          trailing ??
              SizedBox(
                width: 64,
                child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Text('${p.fitness.round()}%',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.fitness < 70 ? const Color(0xFFFF8A65) : kMuted)),
                    const SizedBox(width: 4),
                    Text(p.morale >= 75 ? '😄' : p.morale >= 50 ? '🙂' : '😟', style: const TextStyle(fontSize: 14)),
                  ]),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (p.fitness / 100).clamp(0.0, 1.0).toDouble(),
                      minHeight: 4,
                      color: p.fitness < 60 ? const Color(0xFFFF5252) : (p.fitness < 80 ? kGold : kAccent),
                      backgroundColor: kCard2,
                    ),
                  ),
                ]),
              ),
          const SizedBox(width: 10),
          ratingRing(p.overall),
        ]),
      ),
    );
  }
}

void showPlayerSheet(BuildContext context, GameState gs, Player p, {bool market = false}) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => _PlayerCard(gs: gs, p: p, market: market, outer: context)));
}

class _PlayerCard extends StatefulWidget {
  final GameState gs;
  final Player p;
  final bool market;
  final BuildContext outer;
  const _PlayerCard({required this.gs, required this.p, required this.market, required this.outer});
  @override
  State<_PlayerCard> createState() => _PlayerCardState();
}

class _PlayerCardState extends State<_PlayerCard> {
  int tab = 0;

  Widget _compLogo(String name, bool indiv) {
    const files = {
      'دوري أبطال أوروبا': 'uefa_champions_league',
      'الدوري الأوروبي': 'uefa_europa_league',
      'دوري المؤتمر الأوروبي': 'uefa_conference_league',
      'كأس السوبر': 'uefa_super_cup',
    };
    final f = files[name];
    final fallback = Icon(indiv ? Icons.military_tech_rounded : Icons.shield_rounded, color: kMuted, size: 34);
    if (f == null) return fallback;
    return Unfilter(child: Image.asset('assets/competitions/$f.png', width: 40, height: 40, fit: BoxFit.contain, errorBuilder: (_, __, ___) => fallback));
  }

  /// الجوائز: صف لكل بطولة، كأس لكل موسم فاز به اللاعب
  List<Widget> _awardsRows(Player p) {
    if (p.awards.isEmpty) {
      return [const EmptyState(icon: Icons.emoji_events_outlined, title: 'لا جوائز بعد', subtitle: 'ستظهر هنا البطولات والجوائز التي يفوز بها اللاعب.')];
    }
    final by = <String, List<Map<String, dynamic>>>{};
    for (final a in p.awards) {
      by.putIfAbsent(a['c'] as String, () => []).add(a);
    }
    final names = by.keys.toList()..sort((x, y) => by[y]!.length.compareTo(by[x]!.length));
    return [
      for (final n in names)
        Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
          child: Row(children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: kPrimary.withOpacity(0.12), borderRadius: BorderRadius.circular(10)),
              child: Text('${by[n]!.length}', style: const TextStyle(fontWeight: FontWeight.w900, color: kPrimary, fontSize: 16)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(n, style: const TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Wrap(spacing: 12, runSpacing: 8, children: [
                  for (final a in by[n]!)
                    Column(mainAxisSize: MainAxisSize.min, children: [
                      a['k'] == 'indiv'
                          ? const Icon(Icons.star_rounded, size: 40, color: Color(0xFF6A6FC4))
                          : trophyImage(trophyKey(n, widget.gs.leagueName, isLeague: a['k'] == 'league'), size: 46),
                      Text('${a['s']}', style: const TextStyle(color: kMuted, fontSize: 11)),
                    ]),
                ]),
              ]),
            ),
            _compLogo(n, by[n]!.first['k'] == 'indiv'),
          ]),
        ),
    ];
  }

  Color _attrColor(num v) => v >= 70 ? const Color(0xFF1FA58A) : v >= 55 ? const Color(0xFF2F7BE6) : v >= 45 ? const Color(0xFFF5A524) : const Color(0xFFE5533D);

  Widget _section(String t) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 6, right: 4, left: 4),
        child: Text(t, style: const TextStyle(color: kMuted, fontWeight: FontWeight.w800, fontSize: 13)),
      );

  static String _dm(double d) => '${d > 0.05 ? '+' : (d < -0.05 ? '-' : '')}${money(d.abs())}';

  Widget _progressRow(String label, String now, double delta, String note, {required String Function(double) fmt}) {
    final up = delta > 0.05, down = delta < -0.05;
    final col = up ? const Color(0xFF1FA58A) : (down ? const Color(0xFFE5533D) : kMuted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
            Text(note, style: const TextStyle(color: kMuted, fontSize: 11)),
          ]),
        ),
        Text(now, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(color: col.withOpacity(0.14), borderRadius: BorderRadius.circular(8)),
          child: Text('${up ? '▲ ' : (down ? '▼ ' : '')}${up || down ? fmt(delta) : '—'}', style: TextStyle(color: col, fontWeight: FontWeight.w900, fontSize: 12)),
        ),
      ]),
    );
  }

  Widget _card(Widget child, {EdgeInsets pad = const EdgeInsets.symmetric(horizontal: 14, vertical: 6)}) => Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: pad,
        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
        child: child,
      );

  Widget _bars(List<(String, num)> rows) => _card(Column(children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(children: [
              SizedBox(width: 74, child: Text(r.$1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(value: (r.$2 / 100).clamp(0, 1).toDouble(), minHeight: 8, color: _attrColor(r.$2), backgroundColor: kCard2),
                ),
              ),
              SizedBox(width: 38, child: Text('${r.$2.round()}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14))),
            ]),
          ),
      ]));

  Widget _tile(String l, String v, {Color? c, IconData? icon, Color? ic}) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(14), border: Border.all(color: kLine)),
          child: Column(children: [
            if (icon != null) ...[
              Icon(icon, size: 17, color: ic ?? c ?? kMuted),
              const SizedBox(height: 4),
            ],
            Text(v, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: c)),
            const SizedBox(height: 2),
            Text(l, style: const TextStyle(color: kMuted, fontSize: 12)),
          ]),
        ),
      );

  Widget _row(String l, String v, {Color? vc, String? sub}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
              if (sub != null) Text(sub, style: const TextStyle(color: kMuted, fontSize: 11.5)),
            ]),
          ),
          Text(v, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: vc)),
        ]),
      );

  /// ترتيب اللاعب بين كل اللاعبين وبين من هم بمركزه في دوريه
  (int, int, int, int) _ranks(GameState gs, Player p) {
    final all = <Player>[for (final t in gs.teams) ...t.squad];
    final world = all.where((x) => x.overall > p.overall).length + 1;
    final samePos = all.where((x) => x.pos == p.pos).toList();
    final inPos = samePos.where((x) => x.overall > p.overall).length + 1;
    return (world, all.length, inPos, samePos.length);
  }

  void _controls(BuildContext ctx0) {
    final ctx = ctx0;
    final gs = widget.gs, p = widget.p, market = widget.market;
    final context = widget.outer;
    void snack(String? err, String ok) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? ok)));
    final actions = <Widget>[
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => showCompare(context, gs, p),
                icon: const Icon(Icons.compare_arrows),
                label: const Text('قارن مع لاعب آخر'),
              ),
            ),
          ),
          if (market)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () {
                    gs.toggleWatch(p);
                    Navigator.pop(ctx);
                  },
                  icon: Icon(gs.watch.contains(p.id) ? Icons.star : Icons.star_border, color: kGold),
                  label: Text(gs.watch.contains(p.id) ? 'إزالة من المراقبة' : 'إضافة إلى قائمة المراقبة'),
                ),
              ),
            ),
          if (market && p.free)
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  final err = gs.buy(p);
                  Navigator.pop(ctx);
                  snack(err, 'تم التوقيع ✅');
                },
                child: Text('توقيع حر — مكافأة ${money(gs.buyPrice(p))} + عمولة ${money(gs.agentFee(gs.buyPrice(p)))}'),
              ),
            )
          else if (market)
            Column(children: [
            Row(children: [
              Expanded(
                child: FilledButton(
                  onPressed: () {
                    Navigator.pop(ctx);
                    showNegotiation(context, gs, p);
                  },
                  child: Text('تفاوض (${money(gs.buyPrice(p))})'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    final err = gs.loanIn(p);
                    Navigator.pop(ctx);
                    snack(err, 'تمت الإعارة ✅');
                  },
                  child: Text('إعارة ${money(gs.loanFee(p))}'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    final err = gs.loanInOption(p);
                    Navigator.pop(ctx);
                    snack(err, 'تمت الإعارة بخيار شراء ✅');
                  },
                  child: const Text('إعارة بخيار شراء', style: TextStyle(fontSize: 12.5)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: () {
                    final err = gs.loanInOption(p, obligation: true);
                    Navigator.pop(ctx);
                    snack(err, 'تمت الإعارة بإلزامية شراء ✅');
                  },
                  child: const Text('إعارة بإلزامية شراء', style: TextStyle(fontSize: 12.5)),
                ),
              ),
            ]),
          ])
          else if (p.onLoan && p.optionFee != null)
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                p.obligation
                    ? 'معار بإلزامية شراء: يُشترى تلقائياً نهاية الموسم مقابل ${money(p.optionFee!)}'
                    : 'معار بخيار شراء مقابل ${money(p.optionFee!)}',
                style: const TextStyle(color: kMuted),
              ),
              if (!p.obligation) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () {
                      final err = gs.exerciseOption(p);
                      Navigator.pop(ctx);
                      snack(err, 'تم تفعيل خيار الشراء ✅');
                    },
                    child: Text('فعّل خيار الشراء (${money(p.optionFee!)})'),
                  ),
                ),
              ],
            ])
          else if (p.onLoan)
            const Text('لاعب معار — يعود إلى ناديه نهاية الموسم.', style: TextStyle(color: kMuted))
          else
            Column(children: [
              Row(children: [
                Expanded(
                  child: FilledButton(
                    onPressed: () async {
                      final ok = await confirmDialog(ctx,
                          title: 'بيع ${p.name}؟',
                          body: 'ستستلم ${money(gs.sellPrice(p))} وتخسر لاعباً تقييمه ${p.overall} وراتبه ${money(p.wage)}/أسبوع.',
                          confirm: 'بيع', danger: true);
                      if (!ok || !ctx.mounted) return;
                      final err = gs.sell(p);
                      Navigator.pop(ctx);
                      snack(err, 'تم البيع ✅');
                    },
                    child: Text('بيع ${money(gs.sellPrice(p))}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      Navigator.pop(ctx);
                      showRenewal(context, gs, p);
                    },
                    child: const Text('تجديد العقد'),
                  ),
                ),
              ]),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () {
                    final err = gs.toggleRegistration(p);
                    Navigator.pop(ctx);
                    snack(err, p.registered ? 'تم تسجيل اللاعب' : 'أُلغي تسجيل اللاعب');
                  },
                  child: Text(p.registered ? 'إلغاء التسجيل في القائمة' : 'تسجيل في القائمة (${gs.registeredCount}/${GameState.regLimit})'),
                ),
              ),
              const SizedBox(height: 8),
              if (gs.rumorOf(p) != null) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      final err = gs.denyRumor(p);
                      Navigator.pop(ctx);
                      snack(err, 'نفيتَ الشائعات حول ${p.name}');
                    },
                    child: Text('📰 شائعة: اهتمام ${gs.rumorOf(p)!.club} (نفي علني)'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (!p.onLoan) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () async {
                      final opts = gs.focusOptions(p);
                      final pick = await showModalBottomSheet<String>(
                        context: ctx,
                        builder: (_) => SafeArea(
                          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
                            Text('تدريب فردي (${gs.focusCount}/${gs.maxFocus})', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                            const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Text('يرفع فرصة تطور المهارة المختارة نحو 35% لكنه يرهق اللاعب أكثر كل أسبوع.', style: TextStyle(color: kMuted, fontSize: 12))),
                            ListTile(title: const Text('بدون تدريب فردي'), onTap: () => Navigator.pop(ctx, '')),
                            for (final o in opts) ListTile(title: Text(GameState.focusNames[o]!), onTap: () => Navigator.pop(ctx, o)),
                          ]),
                        ),
                      );
                      if (pick == null) return;
                      final err = gs.setFocus(p, pick.isEmpty ? null : pick);
                      Navigator.pop(ctx);
                      snack(err, pick.isEmpty ? 'أُلغي التدريب الفردي' : 'يتدرب ${p.name} على ${GameState.focusNames[pick]} 💪');
                    },
                    child: Text(p.focus == null ? 'تدريب فردي' : 'تدريب فردي: ${GameState.focusNames[p.focus]}'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (!p.onLoan && (p.age <= 21 || gs.menteeOf(p) != null)) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () async {
                      if (gs.menteeOf(p) != null) {
                        snack(null, '${p.name} يرشد ${gs.menteeOf(p)!.name}');
                        return;
                      }
                      if (gs.mentorOf(p) != null) {
                        gs.removeMentor(p);
                        Navigator.pop(ctx);
                        snack(null, 'أُنهي الإرشاد');
                        return;
                      }
                      final cands = [...gs.user.squad.where((x) => gs.canMentor(x, p))]..sort((a, b) => b.overall.compareTo(a.overall));
                      if (cands.isEmpty) {
                        snack('لا يوجد مرشد مناسب: يلزم لاعب 29+ عاماً في المركز نفسه وتقييم 62+', '');
                        return;
                      }
                      final pick = await showModalBottomSheet<Player>(
                        context: ctx,
                        builder: (_) => SafeArea(
                          child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(14), children: [
                            const Text('اختر مرشداً', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
                            for (final c in cands)
                              ListTile(
                                title: Text(c.name),
                                subtitle: Text('${c.age} سنة • ${c.overall} • ${c.trait}'),
                                onTap: () => Navigator.pop(ctx, c),
                              ),
                          ]),
                        ),
                      );
                      if (pick == null) return;
                      final err = gs.assignMentor(p, pick);
                      Navigator.pop(ctx);
                      snack(err, 'عُيّن ${pick.name} مرشداً لـ${p.name} 🎓');
                    },
                    child: Text(gs.menteeOf(p) != null
                        ? 'مرشد لـ${gs.menteeOf(p)!.name} 🎓'
                        : gs.mentorOf(p) != null
                            ? 'مرشده: ${gs.mentorOf(p)!.name} (إنهاء)'
                            : 'تعيين مرشد'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (!p.onLoan) ...[
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: p.promise != 0
                        ? null
                        : () {
                            final err = gs.promisePlaying(p);
                            Navigator.pop(ctx);
                            snack(err, 'وعدتَ ${p.name} بالمشاركة بانتظام 🤝');
                          },
                    child: Text(p.promise != 0 ? 'وعد المشاركة: ${gs.promiseProgress(p).$1} أساسياً من ${gs.promiseProgress(p).$2} (المطلوب نحو 55%)' : 'وعد بالمشاركة بانتظام'),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () {
                      gs.toggleListed(p);
                      Navigator.pop(ctx);
                      snack(null, p.listed ? 'عُرض للبيع' : 'أُزيل من قائمة البيع');
                    },
                    child: Text(p.listed ? 'إلغاء العرض للبيع' : 'عرض للبيع'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () async {
                      final ok = await showLoanPlan(ctx, gs, p);
                      if (ok && ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text('إعارة ${money(gs.loanOutFee(p))}'),
                  ),
                ),
              ]),
            ]),
    ];
    showModalBottomSheet<void>(
      context: ctx0,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: actions),
        ),
      ),
    ).then((_) {
      if (!market && !gs.user.squad.contains(p) && ctx0.mounted) Navigator.of(ctx0).pop();
    });
  }

  @override
  Widget build(BuildContext ctx) {
    final gs = widget.gs, p = widget.p, market = widget.market;
    final context = widget.outer;
    void snack(String? err, String ok) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? ok)));
    Widget info(String l, String v, {Color? c, bool last = false}) => Expanded(
          child: Container(
            decoration: BoxDecoration(border: last ? null : const BorderDirectional(end: BorderSide(color: kLine))),
            child: Column(children: [
              Text(l, style: const TextStyle(color: kMuted, fontSize: 11.5)),
              const SizedBox(height: 4),
              Text(v, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c)),
            ]),
          ),
        );
    final tabs = ['السمات', 'الإحصاءات', 'العقد', 'المسيرة', 'الجوائز'];
    final avg = p.rated == 0 ? '—' : p.avgRating.toStringAsFixed(1);
    final (wr, wn, pr, pn) = _ranks(gs, p);
    final body = <Widget>[
      if (tab == 0) ...[
        if (!market && gs.user.squad.contains(p)) ReadinessCard(gs: gs, p: p),
        FitMap(gs: gs, p: p),
        _section('فنية'),
        _bars(p.pos == Pos.gk ? [('الحراسة', p.gk)] : [('الهجوم', p.atk), ('التمرير', p.pas), ('الدفاع', p.def)]),
        _section('بدنية'),
        _bars([('اللياقة', p.fitness)]),
        _section('ذهنية'),
        _bars([('المعنويات', p.morale)]),
        if (p.recent.length >= 3) _card(Row(children: [
          const Expanded(child: Text('الفورمة (آخر المباريات)', style: TextStyle(fontWeight: FontWeight.w800))),
          Text('${p.formTrend > 0 ? '▲ ' : p.formTrend < 0 ? '▼ ' : '• '}${p.formAvg.toStringAsFixed(1)}', style: TextStyle(fontWeight: FontWeight.w900, color: p.formTrend > 0 ? const Color(0xFF1FA58A) : p.formTrend < 0 ? const Color(0xFFE5533D) : kMuted)),
        ]), pad: const EdgeInsets.all(14)),
        _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Expanded(child: Text('الإمكانية المتوقعة', style: TextStyle(fontWeight: FontWeight.w800))),
            Text('${p.overall} ← ${p.potential}', style: const TextStyle(fontWeight: FontWeight.w900)),
          ]),
          const SizedBox(height: 8),
          Stack(children: [
            ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (p.potential / 100).clamp(0, 1).toDouble(), minHeight: 10, color: const Color(0xFFBFE6DC), backgroundColor: kCard2)),
            ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (p.overall / 100).clamp(0, 1).toDouble(), minHeight: 10, color: const Color(0xFF1FA58A), backgroundColor: Colors.transparent)),
          ]),
        ]), pad: const EdgeInsets.all(14)),
      ],
      if (tab == 1) ...[
        Row(children: [
          _tile('مباريات', '${p.apps}', icon: Icons.stadium_rounded),
          _tile('أهداف', '${p.goals}', c: const Color(0xFF1FA58A), icon: Icons.sports_soccer_rounded),
          _tile('تمريرات حاسمة', '${p.assists}', c: const Color(0xFF2F7BE6), icon: Icons.multiple_stop_rounded),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          _tile('بطاقات', '${p.yellows}', c: const Color(0xFFF5A524), icon: Icons.crop_portrait_rounded),
          _tile('إصابات', '${p.injuryCount}', icon: Icons.healing_rounded, ic: const Color(0xFFE5533D)),
          _tile('التقييم', avg, c: const Color(0xFF1FA58A), icon: Icons.star_rounded),
        ]),
        const SizedBox(height: 10),
        _card(Row(children: [
          _RankGauge(v: 1 - (wr - 1) / (wn <= 1 ? 1 : wn - 1), top: (wr / (wn <= 0 ? 1 : wn) * 100).ceil().clamp(1, 100)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('الترتيب بين كل اللاعبين', style: TextStyle(color: kMuted, fontSize: 12)),
              Text('#$wr', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w900)),
              Text('من $wn • بين من بمركزه: $pr من $pn', style: const TextStyle(color: kMuted, fontSize: 12)),
            ]),
          ),
        ]), pad: const EdgeInsets.all(14)),
        if (p.injuredWeeks > 0) Text('🚑 مصاب — يعود بعد ${p.injuredWeeks} أسابيع', style: const TextStyle(color: Color(0xFFE5533D), fontSize: 13)),
        if (p.suspendedMatches > 0) Text('🟥 موقوف ${p.suspendedMatches} مباراة', style: const TextStyle(color: Color(0xFFE5533D), fontSize: 13)),
      ],
      if (tab == 2) ...[
        _card(Column(children: [
          _row('الراتب الأسبوعي', money(p.wage)),
          const Divider(height: 1),
          _row('القيمة السوقية', money(p.value)),
          _row('الشخصية', p.trait),
          _row('البنية البدنية', p.fragilityLabel, vc: p.fragility < 0 ? const Color(0xFFE5533D) : (p.fragility > 0 ? const Color(0xFF1FA58A) : null)),
          if (p.injLog.isNotEmpty) ...[
            const Divider(height: 1),
            const Padding(padding: EdgeInsets.fromLTRB(0, 8, 0, 4), child: Text('سجل الإصابات', style: TextStyle(fontWeight: FontWeight.w800))),
            for (final l in p.injLog.reversed.take(5))
              Builder(builder: (_) {
                final x = l.split('|');
                return _row('الموسم ${x[0]}', '${x.length > 1 ? x[1] : ''} — غياب ${x.length > 2 ? x[2] : ''} أسابيع');
              }),
          ],
          const Divider(height: 1),
          if (!market && p.preClub != null) _row('اتفاق ما قبل العقد', p.preClub!, vc: const Color(0xFFE5533D)),
          if (!market) _row('ينتهي العقد', 'بعد ${p.contract} ${p.contract <= 1 ? 'سنة' : 'سنوات'}', vc: p.contract <= 1 ? const Color(0xFFE5533D) : null),
          if (market)
            _row(
              'رغبة اللاعب بالانضمام',
              switch (gs.joinOutlook(p)) { 0 => 'مرتفعة', 1 => 'متردد', _ => 'ضعيفة' },
              vc: switch (gs.joinOutlook(p)) { 0 => const Color(0xFF1FA58A), 1 => const Color(0xFFF5A524), _ => const Color(0xFFE5533D) },
            ),
        ])),
        if (!market && gs.user.squad.contains(p) && !p.onLoan) ContractExtras(gs: gs, p: p, onChanged: () => setState(() {})),
        if (p.onLoan) _card(Text(p.optionFee != null ? (p.obligation ? 'معار بإلزامية شراء: ${money(p.optionFee!)}' : 'معار بخيار شراء: ${money(p.optionFee!)}') : 'لاعب معار — يعود إلى ناديه نهاية الموسم.', style: const TextStyle(color: kMuted)), pad: const EdgeInsets.all(14)),
        if (!market)
          _card(Column(children: [
            Row(children: [
              const Expanded(child: Text('متاح للبيع', style: TextStyle(fontWeight: FontWeight.w800))),
              Switch(value: p.listed, onChanged: (_) { gs.toggleListed(p); setState(() {}); }),
            ]),
          ])),
      ],
      if (tab == 3) ...[
        _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('تطور اللاعب', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 10),
          Text(
            'آخر تحديث للقيمة: ${gs.valUpdLabel}${gs.matchesToValueUpdate == null ? ' • التالي: بداية الموسم القادم' : ' • التالي بعد ${gs.matchesToValueUpdate} مباراة'}',
            style: const TextStyle(color: kMuted, fontSize: 11.5),
          ),
          if ((p.pendingValue - p.value).abs() >= 0.3)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('متوقع في التحديث القادم: ${money(p.nextPublished)} ${p.nextPublished > p.value ? '▲' : '▼'}', style: TextStyle(color: p.nextPublished > p.value ? const Color(0xFF1FA58A) : const Color(0xFFE5533D), fontSize: 11.5, fontWeight: FontWeight.w800)),
            ),
          const SizedBox(height: 8),
          _progressRow('القوة', '${p.overall}', p.ovDelta.toDouble(), 'منذ بداية الموسم', fmt: (d) => '${d > 0 ? '+' : ''}${d.round()}'),
          _progressRow('القيمة السوقية', money(p.value), p.valDelta, 'منذ بداية الموسم', fmt: _dm),
          if (p.ov0 != null) _progressRow('القوة منذ بداية المسيرة', '${p.overall}', p.ovSinceStart.toDouble(), 'عند الاستيراد ${p.ov0}', fmt: (d) => '${d > 0 ? '+' : ''}${d.round()}'),
          if (p.mv0 != null) _progressRow('القيمة منذ بداية المسيرة', money(p.value), p.valSinceStart, 'عند الاستيراد ${money(p.mv0!)}', fmt: _dm),
        ]), pad: const EdgeInsets.all(14)),
        Builder(builder: (_) {
          final gp = p.growthPoints;
          if (gp.length < 3) {
            return _card(const Text('يظهر منحنى نمو اللاعب بعد موسمين مسجّلين على الأقل.', style: TextStyle(color: kMuted, fontSize: 12.5)), pad: const EdgeInsets.all(14));
          }
          return _card(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('منحنى النمو', style: TextStyle(fontWeight: FontWeight.w900))),
              Text('الإمكانية ${p.potential}', style: const TextStyle(color: kMuted, fontSize: 12)),
            ]),
            const SizedBox(height: 10),
            SizedBox(height: 120, width: double.infinity, child: CustomPaint(painter: GrowthPainter([for (final e in gp) e.$2], p.potential))),
            const SizedBox(height: 4),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              Text(gp.first.$1, style: const TextStyle(color: kMuted, fontSize: 11)),
              Text(gp.last.$1, style: const TextStyle(color: kMuted, fontSize: 11)),
            ]),
          ]), pad: const EdgeInsets.all(14));
        }),
        if (p.career.isEmpty) const Text('لا توجد مسيرة مسجّلة بعد', style: TextStyle(color: kMuted)),
        if (p.career.isNotEmpty)
          _card(Column(children: [
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(children: const [
                SizedBox(width: 56, child: Text('الموسم', style: TextStyle(color: kMuted, fontSize: 12))),
                Expanded(child: Text('النادي', style: TextStyle(color: kMuted, fontSize: 12))),
                SizedBox(width: 44, child: Text('مباريات', style: TextStyle(color: kMuted, fontSize: 12))),
                SizedBox(width: 40, child: Text('أهداف', textAlign: TextAlign.end, style: TextStyle(color: kMuted, fontSize: 12))),
              ]),
            ),
            for (final c in p.career.reversed.take(8)) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(children: [
                  SizedBox(width: 56, child: Text('م${c['s']}', style: const TextStyle(color: kMuted, fontSize: 12.5))),
                  Expanded(child: Text('${c['t']}', overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14))),
                  SizedBox(width: 44, child: Text('${c['a']}', style: const TextStyle(fontWeight: FontWeight.w800))),
                  SizedBox(width: 40, child: Text('${c['g']}', textAlign: TextAlign.end, style: const TextStyle(fontWeight: FontWeight.w900, color: Color(0xFF1FA58A)))),
                ]),
              ),
            ],
          ])),
      ],
      if (tab == 4) ..._awardsRows(p),
    ];
    Widget big(String label, Color bg, Color fg, VoidCallback f, {IconData? icon, int flex = 1}) => Expanded(
          flex: flex,
          child: GestureDetector(
            onTap: f,
            child: Container(
              height: 50,
              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10), boxShadow: [BoxShadow(color: Color.alphaBlend(Colors.black26, bg), offset: const Offset(0, 3))]),
              alignment: Alignment.center,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w900, fontSize: 16)),
                if (icon != null) ...[const SizedBox(width: 6), Icon(icon, color: fg, size: 20)],
              ]),
            ),
          ),
        );
    const purple = Color(0xFF6A6FC4), sky = Color(0xFFA9D4F8), navy = Color(0xFF15233D);
    final bottom = <Widget>[
      if (market && p.free)
        big('توقيع حر', kPrimary, Colors.white, () {
          final err = gs.buy(p);
          Navigator.pop(ctx);
          snack(err, 'تم التوقيع ✅');
        }, icon: Icons.description_rounded, flex: 2)
      else if (market) ...[
        big('تفاوض', kPrimary, Colors.white, () {
          Navigator.pop(ctx);
          showNegotiation(context, gs, p);
        }, icon: Icons.description_rounded, flex: 2),
        const SizedBox(width: 10),
        big('إعارة', purple, Colors.white, () {
          final err = gs.loanIn(p);
          Navigator.pop(ctx);
          snack(err, 'تمت الإعارة ✅');
        }, icon: Icons.handshake_rounded),
      ] else if (!p.onLoan) ...[
        big('بيع', kPrimary, Colors.white, () async {
          final ok = await confirmDialog(ctx,
              title: 'بيع ${p.name}؟',
              body: 'ستستلم ${money(gs.sellPrice(p))} وتخسر لاعباً تقييمه ${p.overall} وراتبه ${money(p.wage)}/أسبوع.',
              confirm: 'بيع', danger: true);
          if (!ok || !ctx.mounted) return;
          final err = gs.sell(p);
          Navigator.pop(ctx);
          snack(err, 'تم البيع ✅');
        }, icon: Icons.attach_money_rounded),
        const SizedBox(width: 10),
        big('إعارة', purple, Colors.white, () async {
          final ok = await showLoanPlan(ctx, gs, p);
          if (ok && ctx.mounted) Navigator.pop(ctx);
        }, icon: Icons.handshake_rounded),
      ],
      if (market || !p.onLoan) const SizedBox(width: 10),
      big('التحكم', sky, navy, () => _controls(ctx)),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('بطاقة اللاعب')),
      bottomNavigationBar: SafeArea(child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 14, 10), child: Row(children: bottom))),
      body: ListView(padding: const EdgeInsets.all(14), children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(20), border: Border.all(color: kLine)),
          child: Row(children: [
            PlayerAvatar(p, size: 76),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: kPrimary)),
                const SizedBox(height: 4),
                Row(children: [
                  if (p.nat != null && p.nat!.isNotEmpty) ...[FlagBadge(p.nat!, size: 20), const SizedBox(width: 6)],
                  Expanded(child: Text([if (p.nat != null && p.nat!.isNotEmpty) p.nat!, if (gs.clubOfPlayer(p) != null) gs.clubOfPlayer(p)!].join(' • '), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 13))),
                ]),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0xFFBFE6DC), borderRadius: BorderRadius.circular(8)),
                  child: Text('${p.pos.label}${p.sub != null ? '\n${subAr(p.sub)}' : ''}', textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF0B6E5A), fontWeight: FontWeight.w900, fontSize: 12)),
                ),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
          child: Row(children: [
            info('القدم', switch ((p.foot ?? '').toLowerCase()) { 'right' => 'اليمنى', 'left' => 'اليسرى', 'both' => 'الاثنتان', _ => '—' }),
            info('الطول', p.height != null ? '${p.height} سم' : '—'),
            info('العمر', '${p.age}'),
            info('الراتب', money(p.wage)),
            info('القيمة السوقية', money(p.value), c: const Color(0xFF1FA58A), last: true),
          ]),
        ),
        const SizedBox(height: 12),
        SegmentedButton<int>(
          showSelectedIcon: false,
          expandedInsets: EdgeInsets.zero,
          style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 2))),
          segments: [for (var i = 0; i < tabs.length; i++) ButtonSegment(value: i, label: Text(tabs[i], style: const TextStyle(fontSize: 13)))],
          selected: {tab},
          onSelectionChanged: (v) => setState(() => tab = v.first),
        ),
        const SizedBox(height: 4),
        ...body,
      ]),
    );
  }
}

/// منحنى تطور تقييم اللاعب عبر المواسم مع خط متقطع للإمكانية القصوى
class GrowthPainter extends CustomPainter {
  final List<int> v;
  final int potential;
  GrowthPainter(this.v, this.potential);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.length < 2) return;
    final lo = (v.reduce((a, b) => a < b ? a : b) - 3).clamp(0, 100).toDouble();
    final hi = ((v.reduce((a, b) => a > b ? a : b) > potential ? v.reduce((a, b) => a > b ? a : b) : potential) + 3).clamp(0, 100).toDouble();
    final span = (hi - lo) <= 0 ? 1.0 : hi - lo;
    double y(num x) => size.height - ((x - lo) / span) * (size.height - 8) - 4;
    double x(int i) => 6 + i * ((size.width - 12) / (v.length - 1));
    final grid = Paint()..color = const Color(0x22808080)..strokeWidth = 1;
    for (var k = 0; k < 4; k++) {
      final gy = 4 + k * (size.height - 8) / 3;
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), grid);
    }
    final pot = Paint()..color = const Color(0xFFF5A524)..strokeWidth = 1.5;
    final py = y(potential);
    for (double dx = 0; dx < size.width; dx += 10) {
      canvas.drawLine(Offset(dx, py), Offset(dx + 5, py), pot);
    }
    final path = Path()..moveTo(x(0), y(v[0]));
    for (var i = 1; i < v.length; i++) {
      path.lineTo(x(i), y(v[i]));
    }
    canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..strokeJoin = StrokeJoin.round..color = const Color(0xFF1FA58A));
    for (var i = 0; i < v.length; i++) {
      canvas.drawCircle(Offset(x(i), y(v[i])), i == v.length - 1 ? 5 : 3.5, Paint()..color = const Color(0xFF1FA58A));
      if (i == 0 || i == v.length - 1) {
        final tp = TextPainter(text: TextSpan(text: '${v[i]}', style: const TextStyle(color: Color(0xFF1FA58A), fontSize: 12, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(x(i) - tp.width / 2, y(v[i]) - 18 < 0 ? y(v[i]) + 6 : y(v[i]) - 18));
      }
    }
  }

  @override
  bool shouldRepaint(covariant GrowthPainter o) => o.v != v || o.potential != potential;
}

/// مؤشر الترتيب: قوس نصف دائري يمتلئ بقدر تقدم اللاعب (الأول = ممتلئ)، ولونه يتبع الشريحة المئوية،
/// مع علامة عند نهاية التعبئة ونص «أفضل X%» في المنتصف. يتبع اتجاه الكتابة (RTL) فيمتلئ من اليمين.
class _RankGauge extends StatelessWidget {
  final double v; // 0..1 (1 = الأفضل)
  final int top; // أفضل X%
  const _RankGauge({required this.v, required this.top});

  static Color colorFor(double v) => v >= 0.75 ? const Color(0xFF1FA58A) : (v >= 0.5 ? const Color(0xFF2F7BE6) : (v >= 0.25 ? const Color(0xFFF5A524) : const Color(0xFFE5533D)));

  @override
  Widget build(BuildContext context) {
    final c = colorFor(v);
    return SizedBox(
      width: 118,
      height: 78,
      child: Stack(alignment: Alignment.bottomCenter, children: [
        Positioned.fill(child: CustomPaint(painter: _GaugePainter(v.clamp(0.0, 1.0).toDouble(), c, Directionality.of(context) == TextDirection.rtl))),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('أفضل', style: const TextStyle(color: kMuted, fontSize: 10.5)),
            Text('$top%', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: c)),
          ]),
        ),
      ]),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double v;
  final Color color;
  final bool rtl;
  _GaugePainter(this.v, this.color, this.rtl);
  @override
  void paint(Canvas canvas, Size size) {
    const w = 12.0, pi = 3.14159265;
    final r = Rect.fromLTWH(w, w, size.width - 2 * w, (size.height - w) * 2);
    final bg = Paint()..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round..color = kLine;
    final fg = Paint()..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round..color = color;
    canvas.drawArc(r, pi, pi, false, bg);
    // يبدأ التعبئة من الجهة التي تبدأ منها القراءة: يسار في LTR، يمين في RTL
    final sweep = pi * v.clamp(0.02, 1.0);
    if (rtl) {
      canvas.drawArc(r, 2 * pi, -sweep, false, fg);
    } else {
      canvas.drawArc(r, pi, sweep, false, fg);
    }
    // علامة عند نهاية التعبئة
    final ang = rtl ? 2 * pi - sweep : pi + sweep;
    final cx = r.center.dx + r.width / 2 * _cos(ang), cy = r.center.dy + r.height / 2 * _sin(ang);
    canvas.drawCircle(Offset(cx, cy), w * 0.62, Paint()..color = kCard);
    canvas.drawCircle(Offset(cx, cy), w * 0.38, Paint()..color = color);
  }

  static double _cos(double a) => math.cos(a);
  static double _sin(double a) => math.sin(a);

  @override
  bool shouldRepaint(covariant _GaugePainter o) => o.v != v || o.color != color || o.rtl != rtl;
}

class SquadTab extends StatefulWidget {
  final GameState gs;
  const SquadTab({super.key, required this.gs});
  @override
  State<SquadTab> createState() => _SquadTabState();
}

class _SquadTabState extends State<SquadTab> {
  Pos? pos;
  bool absentOnly = false;

  @override
  Widget build(BuildContext context) {
    final gs = widget.gs;
    final sq = gs.user.squad;
    final inj = sq.where((p) => !p.available).length;
    final order = {for (var i = 0; i < Pos.values.length; i++) Pos.values[i]: i};
    final list = sq.where((p) => (pos == null || p.pos == pos) && (!absentOnly || !p.available)).toList()
      ..sort((x, y) {
        final c = order[x.pos]!.compareTo(order[y.pos]!);
        return c != 0 ? c : y.overall.compareTo(x.overall);
      });
    Widget chip(String label, bool sel, VoidCallback f) => GestureDetector(
          onTap: f,
          child: Container(
            margin: const EdgeInsetsDirectional.only(end: 8),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            decoration: BoxDecoration(
              color: sel ? const Color(0xFF15233D) : kCard,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: sel ? const Color(0xFF15233D) : kLine),
            ),
            child: Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: sel ? Colors.white : kMuted)),
          ),
        );
    Widget wrapSel(bool sel, Widget c) => sel ? Unfilter(child: c) : c;
    Widget tile(String k, String v, {Color? c}) => Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(12), border: Border.all(color: kLine)),
            child: Column(children: [
              Text(v, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: c)),
              const SizedBox(height: 2),
              Text(k, style: const TextStyle(color: kMuted, fontSize: 11)),
            ]),
          ),
        );
    return ListView(padding: const EdgeInsets.all(14), children: [
      Row(children: [
        tile('اللاعبون', '${sq.length}'),
        tile('التقييم', gs.user.strength.toStringAsFixed(1), c: const Color(0xFF1FA58A)),
        tile('غائبون', '$inj', c: inj > 0 ? const Color(0xFFE5533D) : null),
        tile('الرواتب/أسبوع', money(gs.weeklyWages)),
      ]),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          wrapSel(pos == null && !absentOnly, chip('الكل ${sq.length}', pos == null && !absentOnly, () => setState(() { pos = null; absentOnly = false; }))),
          for (final ps in Pos.values) wrapSel(pos == ps, chip('${ps.plural} ${sq.where((x) => x.pos == ps).length}', pos == ps, () => setState(() { pos = ps; absentOnly = false; }))),
          wrapSel(absentOnly, chip('غائبون $inj', absentOnly, () => setState(() { absentOnly = true; pos = null; }))),
        ]),
      ),
      const SizedBox(height: 10),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final p in list) PlayerTile(p: p, onTap: () => showPlayerSheet(context, gs, p)),
        ]),
      ),
    ]);
  }

  Widget _kv(String k, String v) => Column(children: [
        Text(v, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        Text(k, style: const TextStyle(color: kMuted, fontSize: 11)),
      ]);
}

/// قائمة العقود: الأقرب انتهاءً أولاً، مع تجديد أو إنهاء العقد
class ContractsView extends StatelessWidget {
  final GameState gs;
  const ContractsView({super.key, required this.gs});

  Future<void> _release(BuildContext context, Player p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('إنهاء العقد'),
        content: Text('إنهاء عقد ${p.name} يكلّفك تعويضاً قدره ${money(gs.releaseCost(p))}. هل أنت متأكد؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('إنهاء')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final err = gs.release(p);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'تم إنهاء العقد')));
  }

  @override
  Widget build(BuildContext context) {
    final list = [...gs.user.squad]
      ..sort((a, b) {
        final c = a.contract.compareTo(b.contract);
        return c != 0 ? c : b.overall.compareTo(a.overall);
      });
    return ListView(padding: const EdgeInsets.all(14), children: [
      Panel(
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          Column(children: [
            Text(money(gs.weeklyWages), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const Text('الرواتب/أسبوع', style: TextStyle(color: kMuted, fontSize: 11)),
          ]),
          Column(children: [
            Text('${gs.expiring.length}', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: gs.expiring.isEmpty ? null : const Color(0xFFFFCA28))),
            const Text('عقود تنتهي هذا الموسم', style: TextStyle(color: kMuted, fontSize: 11)),
          ]),
        ]),
      ),
      Panel(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final p in list)
            PlayerTile(
              p: p,
              onTap: () => showPlayerSheet(context, gs, p),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text('${p.contract} ${p.contract == 1 ? 'سنة' : 'سنوات'}',
                      style: TextStyle(fontWeight: FontWeight.w700, color: p.contract <= 1 ? const Color(0xFFFFCA28) : null)),
                  Text('${money(p.wage)}/أسبوع', style: const TextStyle(color: kMuted, fontSize: 11)),
                ]),
                const SizedBox(width: 6),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(56, 30), padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)), textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800)),
                  onPressed: () => showRenewal(context, gs, p),
                  child: const Text('تفاوض'),
                ),
                IconButton(
                  tooltip: tr('إنهاء العقد'),
                  icon: const Icon(Icons.logout, size: 20, color: Color(0xFFFF8A65)),
                  onPressed: () => _release(context, p),
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
