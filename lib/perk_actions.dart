import 'package:flutter/material.dart' hide Text;
import 'ads.dart';
import 'game_state.dart';
import 'i18n.dart';
import 'models.dart';
import 'negotiation.dart';
import 'perks_screen.dart' show dposAr2;
import 'wallet.dart';
import 'widgets.dart';

/// أفعال مشتركة لعناصر المتجر تُستدعى من الشاشات السياقية (السوق، الفريق، بطاقة اللاعب…) ومن المتجر نفسه

void perkMsg(BuildContext context, String t, {bool ad = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(t),
    action: ad
        ? SnackBarAction(
            label: tr('شاهد إعلاناً'),
            onPressed: () async {
              final err = await Ads.watch();
              if (context.mounted) perkMsg(context, err ?? 'حصلت على ${Ads.reward} كوينز');
            })
        : null,
  ));
}

/// نتيجة خدمة: null نجاح، وإلا الرسالة (مع عرض الإعلان عند نقص الكوينز)
void perkRes(BuildContext context, String? err, {String ok = 'تم'}) {
  if (err == null) {
    perkMsg(context, ok);
  } else {
    perkMsg(context, err, ad: err.startsWith('الكوينز غير كافية'));
  }
}

/// زر خدمة سياقي صغير بسعره
Widget perkChip(IconData icon, Color c, String label, int cost, VoidCallback? onTap, {bool done = false}) => Padding(
      padding: const EdgeInsetsDirectional.only(end: 6),
      child: ActionChip(
        avatar: Icon(done ? Icons.check_circle_rounded : icon, size: 17, color: c),
        label: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
          if (!done) ...[
            const SizedBox(width: 4),
            const Icon(Icons.monetization_on, size: 13, color: kGold),
            Text('$cost', style: const TextStyle(fontSize: 12, color: kGold, fontWeight: FontWeight.w900)),
          ],
        ]),
        side: BorderSide(color: c.withOpacity(0.5)),
        onPressed: done ? null : onTap,
      ),
    );

void perkMarket(BuildContext context, GameState gs, [VoidCallback? after]) {
  final (err, picks) = gs.marketAssistant();
  if (err != null) {
    perkRes(context, err);
    after?.call();
    return;
  }
  after?.call();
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

void perkPlan(BuildContext context, GameState gs, [VoidCallback? after]) {
  final (err, lines) = gs.matchPlan();
  if (err != null) {
    perkRes(context, err);
    after?.call();
    return;
  }
  after?.call();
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

void perkBulk(BuildContext context, GameState gs, [VoidCallback? after]) {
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
              perkRes(context, err, ok: 'جُدّدت عقود $n لاعبين');
              after?.call();
            },
            child: Text('تنفيذ (${CoinPerks.costBulk} كوينز)'),
          ),
      ],
    ),
  );
}

