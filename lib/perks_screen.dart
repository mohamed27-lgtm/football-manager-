import 'package:flutter/material.dart' hide Text;
import 'ads.dart';
import 'data.dart' show subAr;
import 'game_state.dart';
import 'i18n.dart';
import 'models.dart';
import 'negotiation.dart';
import 'wallet.dart';
import 'widgets.dart';

/// متجر العناصر: خدمات وتخصيص تُشترى بالكوينز وتوفّر الوقت (بلا شفاء سحري ولا لاعبين أساطير)
class PerksScreen extends StatefulWidget {
  final GameState gs;
  const PerksScreen({super.key, required this.gs});
  @override
  State<PerksScreen> createState() => _PerksScreenState();
}

class _PerksScreenState extends State<PerksScreen> {
  GameState get gs => widget.gs;
  int cat = 0; // 0 الكل، 1 الانتقالات، 2 الفريق، 3 المنشآت، 4 النادي
  static const _cats = ['الكل', 'الانتقالات', 'الفريق', 'المنشآت', 'النادي'];

  void _rename() {
    final c = TextEditingController(text: gs.user.venue ?? '');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تسمية الملعب'),
        content: TextField(controller: c, maxLength: 30, decoration: InputDecoration(hintText: tr('اسم الملعب'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء')),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _res(gs.renameStadium(c.text), ok: 'تم تغيير اسم الملعب');
            },
            child: Text('تأكيد (${CoinPerks.costStadiumName} كوينز)'),
          ),
        ],
      ),
    );
  }

  void _msg(String t, {bool ad = false}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(t),
      action: ad ? SnackBarAction(label: tr('شاهد إعلاناً'), onPressed: _ad) : null,
    ));
  }

  Future<void> _ad() async {
    final err = await Ads.watch();
    if (!mounted) return;
    _msg(err ?? 'حصلت على ${Ads.reward} كوينز');
  }

  /// نتيجة خدمة: null نجاح، وإلا الرسالة (مع عرض الإعلان عند نقص الكوينز)
  void _res(String? err, {String ok = 'تم'}) {
    if (err == null) {
      _msg(ok);
    } else {
      _msg(err, ad: err.startsWith('الكوينز غير كافية'));
    }
    setState(() {});
  }

  /// أيقونة الخدمة: أيقونة رئيسية بلون الخدمة مع شارة صغيرة توضح الفكرة (بحث، نبض، برق، ميزان، ساعة، تقديم، نجمة)
  Widget _icon(IconData main, Color c, [IconData? badge]) => SizedBox(
        width: 46,
        height: 46,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: c.withOpacity(0.16), borderRadius: BorderRadius.circular(13), border: Border.all(color: c.withOpacity(0.45))),
            child: Icon(main, color: c, size: 24),
          ),
          if (badge != null)
            PositionedDirectional(
              end: -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(color: c, shape: BoxShape.circle, border: Border.all(color: kCard, width: 1.5)),
                child: Icon(badge, color: Colors.white, size: 11),
              ),
            ),
        ]),
      );

  Widget _card(Widget ic, String title, String desc, int cost, Widget action, {String? state}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ic,
              const SizedBox(width: 10),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15))),
              const Icon(Icons.monetization_on, color: kGold, size: 16),
              const SizedBox(width: 3),
              Text('$cost', style: const TextStyle(color: kGold, fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 6),
            Text(desc, style: const TextStyle(color: kMuted, fontSize: 12.5, height: 1.5)),
            if (state != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(state, style: const TextStyle(color: kAccent, fontSize: 12, fontWeight: FontWeight.w800))),
            const SizedBox(height: 8),
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
          ]),
        ),
      );

  void _market() {
    final (err, picks) = gs.marketAssistant();
    if (err != null) {
      _res(err);
      return;
    }
    setState(() {});
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: kCard,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(14, 0, 14, 18), children: [
          Text('أفضل ${picks.length} صفقات لك الآن', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
          const SizedBox(height: 8),
          for (final k in picks)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: PlayerAvatar(k.p),
              title: Text('${k.p.name} • ${k.p.overall}', style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text('${dposAr2(k.p)} • ${k.p.age} سنة\n${k.why.take(3).join(' • ')}', style: const TextStyle(fontSize: 12, height: 1.4)),
              isThreeLine: true,
              trailing: const Icon(Icons.chevron_left),
              onTap: () {
                Navigator.pop(ctx);
                showNegotiation(context, gs, k.p);
              },
            ),
        ]),
      ),
    );
  }

  void _plan() {
    final (err, lines) = gs.matchPlan();
    if (err != null) {
      _res(err);
      return;
    }
    setState(() {});
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('خطة المباراة جاهزة'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('• $l', style: const TextStyle(height: 1.4))),
          const SizedBox(height: 4),
          Text('يمكنك تعديل التشكيلة والتكتيك من صفحة الفريق قبل المباراة.', style: const TextStyle(color: kMuted, fontSize: 12)),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text('حسناً'))],
      ),
    );
  }

  void _bulk() {
    final plan = gs.planBulkRenewal();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('تجديد العقود الجماعي'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (plan.lines.isEmpty) Text('لا يوجد تجديد مقترح الآن'),
            for (final l in plan.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('• ${l.p.name}: ${(l.wage * 1000).round()}K أسبوعياً لـ${l.years} ${l.years == 1 ? 'سنة' : 'سنوات'}'),
              ),
            if (plan.lines.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('إجمالي تكلفة التوقيع والعمولات ${money(plan.cost)} • زيادة الرواتب ${(plan.wageDelta * 1000).round()}K أسبوعياً', style: const TextStyle(color: kMuted, fontSize: 12)),
            ],
            for (final n in plan.notes) Padding(padding: const EdgeInsets.only(top: 6), child: Text('⚠️ $n', style: const TextStyle(fontSize: 12, color: Color(0xFFF5A524)))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text('إلغاء')),
          if (plan.lines.isNotEmpty)
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                final (err, n) = gs.executeBulkRenewal(plan);
                _res(err, ok: 'جُدّدت عقود $n لاعبين');
              },
              child: Text('تنفيذ (${CoinPerks.costBulk} كوينز)'),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final injured = gs.user.squad.where((p) => p.injuredWeeks >= 2 && !gs.rehabDone(p)).toList()..sort((a, b) => b.injuredWeeks.compareTo(a.injuredWeeks));
    final projects = [for (final k in kFacilityKinds) if (gs.projectOf(k) != null) gs.projectOf(k)!];
    return Scaffold(
      appBar: AppBar(title: Text('متجر العناصر')),
      body: ListenableBuilder(
        listenable: Wallet.i,
        builder: (ctx, _) => ListView(padding: const EdgeInsets.all(14), children: [
          Panel(
            child: Row(children: [
              const Icon(Icons.monetization_on, color: kGold, size: 28),
              const SizedBox(width: 8),
              Text('${Wallet.i.coins}', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: kGold)),
              const Spacer(),
              ValueListenableBuilder<bool>(
                valueListenable: Ads.busy,
                builder: (c, busy, _) => OutlinedButton.icon(
                  onPressed: busy ? null : _ad,
                  icon: const Icon(Icons.play_circle_outline),
                  label: Text('إعلان +${Ads.reward}'),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 40,
            child: ListView(scrollDirection: Axis.horizontal, children: [
              for (final e in _cats.indexed)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 8),
                  child: ChoiceChip(label: Text(e.$2), selected: cat == e.$1, onSelected: (_) => setState(() => cat = e.$1)),
                ),
            ]),
          ),
          const SizedBox(height: 10),
          for (final it in <({int cat, Widget w})>[
          (cat: 1, w: _card(_icon(Icons.person_search_rounded, const Color(0xFF14B8C4), Icons.bolt_rounded), 'مساعد السوق الذكي', 'يفلتر السوق ويعرض أفضل 5 لاعبين يناسبون ميزانيتك ومراكز تشكيلتك ومستعدين للانتقال. اضغط لاعباً لتبدأ التفاوض.', CoinPerks.costAssistant, FilledButton(onPressed: _market, child: Text('ابحث لي')))),
          (cat: 2, w: _card(_icon(Icons.assignment_rounded, const Color(0xFFF5A524), Icons.bolt_rounded), 'تجهيز خطة المباراة', 'زر واحد: تشكيلة حسب اللياقة والمركز الدقيق، تكتيك مضاد للخصم القادم، ومنفّذو الكرات الثابتة. تستطيع تعديلها بعدها.', CoinPerks.costPlan, FilledButton(onPressed: _plan, child: Text('جهّز')))),
          (cat: 2, w: _card(_icon(Icons.description_rounded, const Color(0xFF7C5CD6), Icons.balance_rounded), 'مُحسِّن تجديد العقود الجماعي', 'يقترح تجديد لاعبي العقود المنتهية بأقل رواتب مقبولة، ويحمي هيكل الرواتب من الغيرة وحد اللعب المالي النظيف، ثم تنفّذه دفعة واحدة.', CoinPerks.costBulk, FilledButton(onPressed: _bulk, child: Text('اعرض الخطة')))),
          (cat: 1, w: _card(_icon(Icons.monitor_heart_rounded, const Color(0xFF1FA58A), Icons.check_rounded), 'فحص طبي مسبق', 'يظهر في شاشة التفاوض مع أي لاعب: يكشف هشاشته وسجل إصاباته واحتمال فشل الفحص قبل أن تهدر جولات التفاوض. يُدفع مرة لكل لاعب.', CoinPerks.costMedical, const SizedBox.shrink())),
          (cat: 2, w: _card(_icon(Icons.healing_rounded, const Color(0xFFF0802D), Icons.hourglass_bottom_rounded), 'برنامج تأهيل مكثف', 'يقلّص إصابة قائمة أسبوعاً (أسبوعين للإصابات من 6 أسابيع فأكثر) مرة لكل إصابة. لا شفاء فورياً.', CoinPerks.costRehab,
              injured.isEmpty
                  ? Text('لا إصابات مناسبة الآن', style: const TextStyle(color: kMuted))
                  : Wrap(spacing: 6, children: [
                      for (final p in injured.take(6)) ActionChip(label: Text('${p.name} (${p.injuredWeeks})'), onPressed: () => _res(gs.intensiveRehab(p), ok: 'بدأ برنامج التأهيل')),
                    ]))),
          (cat: 3, w: _card(_icon(Icons.construction_rounded, const Color(0xFF2F7BE6), Icons.fast_forward_rounded), 'تسريع بناء المنشآت', 'مقاولون إضافيون يقلّصون المتبقي من مشروع قيد الإنشاء إلى النصف (مرة لكل مشروع).', CoinPerks.costBuild,
              projects.isEmpty
                  ? Text('لا مشاريع قيد الإنشاء', style: const TextStyle(color: kMuted))
                  : Wrap(spacing: 6, children: [
                      for (final pr in projects)
                        ActionChip(label: Text('${FacilitiesLogic.facNames[pr.kind]} (${pr.left})'), onPressed: gs.buildRushed(pr) ? null : () => _res(gs.coinRush(pr.kind), ok: 'تقلّصت مدة المشروع')),
                    ]))),
          (cat: 3, w: _card(_icon(Icons.public_rounded, kGold, Icons.star_rounded), 'شبكة كشافة عالمية لموسم', 'تكشف مواهب عالية الإمكانات ولاعبين تنتهي عقودهم في كل الدوريات: دفعة فورية ثم اكتشاف جديد كل أسبوعين حتى نهاية الموسم.', CoinPerks.costNetwork,
              FilledButton(onPressed: gs.scoutNetActive ? null : () => _res(gs.scoutNetwork(), ok: 'فُعّلت الشبكة لهذا الموسم'), child: Text(gs.scoutNetActive ? 'مفعّلة هذا الموسم ✓' : 'فعّل')))),
          (cat: 1, w: _card(_icon(Icons.timer_outlined, const Color(0xFF8A94A6)), 'تمديد نافذة الانتقالات', 'جولتان إضافيتان بعد إغلاقها، مرة في الموسم.', CoinPerks.costWindow, FilledButton(onPressed: () => _res(gs.extendWindow(), ok: 'مُدّدت النافذة'), child: Text('مدّد')))),
          (cat: 4, w: _card(_icon(Icons.workspace_premium_outlined, const Color(0xFF8A94A6)), 'أولوية التفاوض', 'لا يتدخل منافس في صفقاتك لأربع جولات.', CoinPerks.costPriority, FilledButton(onPressed: () => _res(gs.buyPriority(), ok: 'الأولوية مفعّلة'), child: Text('فعّل')), state: gs.priorityActive ? 'مفعّلة الآن' : null)),
          (cat: 4, w: _card(_icon(Icons.stadium_rounded, const Color(0xFFF5A524), Icons.edit_rounded), 'تسمية الملعب', 'اختر اسماً مخصصاً لملعبك يظهر في صفحة الملعب.', CoinPerks.costStadiumName, FilledButton(onPressed: _rename, child: Text('غيّر الاسم')), state: (gs.user.venue ?? '').isEmpty ? null : 'الحالي: ${gs.user.venue}')),
          (cat: 4, w: _card(_icon(Icons.replay_rounded, const Color(0xFFE5533D), Icons.handshake_rounded), 'إعادة التفاوض', 'عند فشل تفاوض يمكنك إعادة المحاولة مرة واحدة من نافذة التفاوض نفسها.', CoinPerks.costRetry, const SizedBox.shrink(), state: 'تُشترى من نافذة التفاوض')),
          ])
            if (cat == 0 || cat == it.cat) it.w,
        ]),
      ),
    );
  }
}

String dposAr2(Player p) => p.sub == null || p.sub!.isEmpty ? p.pos.label : subAr(p.sub);
