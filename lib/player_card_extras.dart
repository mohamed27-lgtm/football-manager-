import 'perk_actions.dart';
import 'package:flutter/material.dart' hide Text;
import 'attributes.dart';
import 'game_state.dart';
import 'i18n.dart';
import 'models.dart';
import 'negotiation.dart';
import 'widgets.dart';

const _kGreen = Color(0xFF1FA58A), _kAmber = Color(0xFFF5A524), _kRed = Color(0xFFE5533D), _kOrange = Color(0xFFF0802D);

Color _fitColor(double f) => f >= 0.97 ? _kGreen : (f >= 0.9 ? const Color(0xFF7BC77A) : (f >= 0.8 ? _kAmber : (f >= 0.7 ? _kOrange : _kRed)));

Widget _box(Widget child) => Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(16), border: Border.all(color: kLine)),
      child: child,
    );

// ───────────────── 1) خريطة ملاءمة المراكز ─────────────────

/// ملعب مصغّر يلوّن كل مركز بنسبة كفاءة اللاعب فيه، ويربطها بتشكيلتك الحالية
class FitMap extends StatelessWidget {
  final GameState gs;
  final Player p;
  const FitMap({super.key, required this.gs, required this.p});

  static const _xy = <DPos, (double, double)>{
    DPos.gk: (0, 0.0),
    DPos.cb: (0, 0.15),
    DPos.lb: (-1, 0.25),
    DPos.rb: (1, 0.25),
    DPos.dm: (0, 0.40),
    DPos.cm: (0, 0.55),
    DPos.am: (0, 0.70),
    DPos.lw: (-1, 0.75),
    DPos.rw: (1, 0.75),
    DPos.st: (0, 0.92),
  };

  @override
  Widget build(BuildContext context) {
    final nat = p.dpos;
    final ds = gs.user.dslots;
    final idx = gs.user.lineup.indexOf(p);
    var bestI = 0;
    for (var i = 1; i < ds.length; i++) {
      if (posFit(nat, ds[i]) > posFit(nat, ds[bestI])) bestI = i;
    }
    final best = posFit(nat, ds[bestI]);
    final also = [for (final d in DPos.values) if (d != nat && posFit(nat, d) >= 0.9) d];
    return _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('ملاءمة المراكز', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
      const SizedBox(height: 4),
      Text('كفاءته إن لعب في كل مركز (100% في مركزه الأصلي). تنقص بالبعد عن مركزه.', style: const TextStyle(color: kMuted, fontSize: 12)),
      const SizedBox(height: 10),
      AspectRatio(
        aspectRatio: 1.3,
        child: Container(
          decoration: BoxDecoration(color: const Color(0xFF1E6B4E), borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.white24)),
          child: Stack(children: [
            const Positioned.fill(child: CustomPaint(painter: _PitchLines())),
            for (final e in _xy.entries)
              Align(
                alignment: Alignment(e.value.$1 * 0.78, (1 - e.value.$2) * 1.72 - 0.86),
                child: _node(e.key, posFit(nat, e.key), e.key == nat),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 10),
      Text('مركزه: ${dposAr(nat)}${also.isEmpty ? '' : ' • يصلح أيضاً: ${also.map(dposAr).join('، ')}'}', style: const TextStyle(fontSize: 12.5, height: 1.5)),
      const SizedBox(height: 4),
      if (idx >= 0)
        Text('يشغل الآن خانة ${dposAr(ds[idx])} في ${gs.user.formation.name}: ${(posFit(nat, ds[idx]) * 100).round()}%', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _fitColor(posFit(nat, ds[idx]))))
      else
        Text('أنسب خانة له في ${gs.user.formation.name}: ${dposAr(ds[bestI])} بكفاءة ${(best * 100).round()}%', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: _fitColor(best))),
    ]));
  }

  Widget _node(DPos d, double f, bool natural) => Container(
        width: 38,
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: _fitColor(f),
          shape: BoxShape.circle,
          border: Border.all(color: natural ? Colors.white : Colors.black26, width: natural ? 2.5 : 1),
        ),
        child: Text('${(f * 100).round()}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12)),
      );
}

class _PitchLines extends CustomPainter {
  const _PitchLines();
  @override
  void paint(Canvas c, Size s) {
    final p = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    c.drawRect(Rect.fromLTWH(4, 4, s.width - 8, s.height - 8), p);
    c.drawLine(Offset(4, s.height / 2), Offset(s.width - 4, s.height / 2), p);
    c.drawCircle(Offset(s.width / 2, s.height / 2), s.width * 0.1, p);
    c.drawRect(Rect.fromLTWH(s.width * 0.28, 4, s.width * 0.44, s.height * 0.16), p);
    c.drawRect(Rect.fromLTWH(s.width * 0.28, s.height * 0.84 - 4, s.width * 0.44, s.height * 0.16), p);
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}

// ───────────────── 3) شريط الجاهزية ─────────────────

class ReadinessCard extends StatelessWidget {
  final GameState gs;
  final Player p;
  const ReadinessCard({super.key, required this.gs, required this.p});

  /// (التوصية، لونها)
  (String, Color) get advice {
    if (p.injuredWeeks > 0) return ('مصاب: يغيب ${p.injuredWeeks} أسابيع', _kRed);
    if (p.suspendedMatches > 0) return ('موقوف ${p.suspendedMatches} مباراة', _kRed);
    if (p.load >= 65 || p.fitness < 60) return ('يحتاج راحة هذه الجولة: إرهاق مرتفع', _kOrange);
    if (p.fitness >= 85 && p.load < 40 && p.morale >= 60) return ('جاهز للعب بكامل طاقته', _kGreen);
    return ('جاهز بنسبة محدودة، راقب إرهاقه', _kAmber);
  }

  /// أسباب محتملة للمعنويات الحالية (تقدير مبني على حالة اللاعب والفريق): (النص، إيجابي؟)
  List<(String, bool)> get moraleWhy {
    final out = <(String, bool)>[];
    final t = gs.user;
    final inXI = t.lineup.take(11).contains(p);
    final top = ([...t.squad.where((x) => !x.filler)]..sort((a, b) => b.overall.compareTo(a.overall))).take(14).toList();
    if (inXI) {
      out.add(('يلعب أساسياً', true));
    } else if (top.contains(p) && p.available) {
      out.add(('على الدكة رغم أنه من أفضل لاعبي الفريق', false));
    }
    if (p.promise > 0) out.add(('وعدته بالمشاركة (أساسي ${p.promStarts} مرة منذ الوعد)', p.promStarts > 0));
    final w5 = ([...t.squad.where((x) => !x.filler)]..sort((a, b) => b.wage.compareTo(a.wage))).take(5).toList();
    final avgTop = w5.isEmpty ? 0.0 : w5.fold(0.0, (a, b) => a + b.wage) / w5.length;
    if (top.take(5).contains(p) && avgTop > 0 && p.wage < avgTop * 0.6) out.add(('راتبه أقل بكثير من نجوم الفريق', false));
    final f = t.form.take(5).toList();
    final l = f.where((x) => x == 'L').length, w = f.where((x) => x == 'W').length;
    if (f.length >= 4 && l >= 3) out.add(('سلسلة نتائج سيئة للفريق', false));
    if (f.length >= 4 && w >= 4) out.add(('نتائج الفريق ممتازة', true));
    if (p.adapt > 0) out.add(('يتأقلم مع بيئته الجديدة (${p.adapt} أسابيع)', false));
    if (p.formTrend > 0) out.add(('فورمته جيدة', true));
    if (p.formTrend < 0) out.add(('فورمته هابطة', false));
    return out;
  }

  Widget _chip(String l, String v, Color c) => Expanded(
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: c.withOpacity(0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withOpacity(0.4))),
          child: Column(children: [
            Text(v, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: c)),
            const SizedBox(height: 2),
            Text(l, style: const TextStyle(color: kMuted, fontSize: 11)),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final (txt, col) = advice;
    final why = moraleWhy;
    Color lvl(double v, {bool inv = false}) {
      final x = inv ? 100 - v : v;
      return x >= 70 ? _kGreen : (x >= 50 ? _kAmber : _kRed);
    }

    return _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(Icons.bolt_rounded, color: col),
        const SizedBox(width: 6),
        Expanded(child: Text(txt, style: TextStyle(fontWeight: FontWeight.w900, color: col, fontSize: 14.5))),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        _chip('اللياقة', '${p.fitness.round()}%', lvl(p.fitness)),
        _chip('الإرهاق', '${p.load.round()}', lvl(p.load, inv: true)),
        _chip('المعنويات', '${p.morale.round()}%', lvl(p.morale)),
        _chip('الفورمة', p.formAvg == 0 ? '—' : p.formAvg.toStringAsFixed(1), p.formTrend > 0 ? _kGreen : (p.formTrend < 0 ? _kRed : _kAmber)),
      ]),
      if (p.injuredWeeks >= 2 && gs.user.squad.contains(p)) ...[
        const SizedBox(height: 10),
        Row(children: [
          perkChip(Icons.healing_rounded, const Color(0xFFF0802D), 'تأهيل مكثف', CoinPerks.costRehab, () => perkRes(context, gs.intensiveRehab(p), ok: 'بدأ برنامج التأهيل'), done: gs.rehabDone(p)),
          if (gs.rehabDone(p)) Text('خضع للتأهيل', style: const TextStyle(color: kMuted, fontSize: 12)),
        ]),
      ],
      if (why.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('أسباب محتملة لمعنوياته', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5)),
        const SizedBox(height: 4),
        for (final r in why)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(children: [
              Icon(r.$2 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 14, color: r.$2 ? _kGreen : _kRed),
              const SizedBox(width: 6),
              Expanded(child: Text(r.$1, style: const TextStyle(fontSize: 12.5))),
            ]),
          ),
      ],
    ]));
  }
}

// ───────────────── 5) العقد والسوق ─────────────────

class ContractExtras extends StatelessWidget {
  final GameState gs;
  final Player p;
  final VoidCallback onChanged;
  const ContractExtras({super.key, required this.gs, required this.p, required this.onChanged});

  Widget _kv(String k, String v, {Color? c}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(children: [
          Expanded(child: Text(k, style: const TextStyle(color: kMuted, fontSize: 13))),
          Flexible(child: Text(v, textAlign: TextAlign.end, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: c))),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final buyers = p.clause == null ? 0 : gs.teams.where((t) => t != gs.user && t.budget >= p.clause!).length;
    final dem = gs.renewDemand(p);
    final rel = p.wage / (p.baseWage <= 0 ? 1 : p.baseWage);
    return _box(Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('العقد والسوق', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
      const SizedBox(height: 6),
      _kv('بند الفسخ', p.clause == null ? 'لا يوجد' : money(p.clause!)),
      if (p.clause != null)
        _kv('من يستطيع تفعيله', buyers == 0 ? 'لا نادٍ قادر الآن' : '$buyers أندية', c: buyers >= 3 ? _kRed : (buyers > 0 ? _kAmber : _kGreen)),
      _kv('مكافأة الهدف والتمريرة', p.goalBonus > 0 ? money(p.goalBonus) : 'لا يوجد'),
      _kv('راتبه مقارنة بمستواه', rel > 1.15 ? 'أعلى من المعتاد بـ${((rel - 1) * 100).round()}%' : (rel < 0.85 ? 'أقل من المعتاد بـ${((1 - rel) * 100).round()}%' : 'مناسب'), c: rel > 1.15 ? _kAmber : (rel < 0.85 ? _kGreen : null)),
      if (p.contract <= 1)
        _kv('خطر الرحيل', 'عقده ينتهي قريباً: سيرحل مجاناً إن لم تجدد', c: _kRed),
      _kv('يطلب لتجديد العقد', '${(dem * 1000).round()}K أسبوعياً (${dem >= p.wage ? '+' : ''}${((dem / (p.wage <= 0 ? 1 : p.wage) - 1) * 100).round()}%)'),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              showRenewal(context, gs, p);
              onChanged();
            },
            icon: const Icon(Icons.edit_document, size: 18),
            label: Text('جدّد العقد'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: OutlinedButton.icon(
            onPressed: () {
              gs.toggleListed(p);
              onChanged();
            },
            icon: Icon(p.listed ? Icons.sell : Icons.sell_outlined, size: 18),
            label: Text(p.listed ? 'ألغِ العرض للبيع' : 'اعرضه للبيع'),
          ),
        ),
      ]),
    ]));
  }
}
