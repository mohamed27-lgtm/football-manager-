import 'dart:math';
import 'package:flutter/material.dart' hide Text;
import 'game_state.dart';
import 'i18n.dart';
import 'models.dart';
import 'tactical_fit.dart';
import 'widgets.dart';

const _kGood = Color(0xFF1FA58A), _kMid = Color(0xFFF5A524), _kBad = Color(0xFFE5533D);
Color _col(double v) => v >= 75 ? _kGood : (v >= 55 ? _kMid : _kBad);

/// رادار ملف الفريق: 7 محاور، وجه الخصم اختياري كظل للمقارنة
class RadarPainter extends CustomPainter {
  final List<(String, double)> mine;
  final List<(String, double)>? other;
  final Color line, grid, text;
  RadarPainter(this.mine, this.other, this.line, this.grid, this.text);

  Offset _pt(Offset c, double r, int i, int n, double v) {
    final a = -pi / 2 + 2 * pi * i / n;
    return c + Offset(cos(a), sin(a)) * r * (v.clamp(0, 100) / 100);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = mine.length;
    final c = size.center(Offset.zero);
    final r = min(size.width, size.height) / 2 - 28;
    final g = Paint()
      ..color = grid
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    for (final k in [0.25, 0.5, 0.75, 1.0]) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final p = _pt(c, r, i, n, 100 * k);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(path, g);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawLine(c, _pt(c, r, i, n, 100), g);
    }
    void poly(List<(String, double)> d, Color col, double fill) {
      final path = Path();
      for (var i = 0; i < n; i++) {
        final p = _pt(c, r, i, n, d[i].$2);
        i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
      }
      path.close();
      canvas.drawPath(path, Paint()..color = col.withOpacity(fill));
      canvas.drawPath(
          path,
          Paint()
            ..color = col
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
      for (var i = 0; i < n; i++) {
        canvas.drawCircle(_pt(c, r, i, n, d[i].$2), 3, Paint()..color = col);
      }
    }

    if (other != null && other!.length == n) poly(other!, const Color(0xFFE5533D), 0.10);
    poly(mine, line, 0.22);
    for (var i = 0; i < n; i++) {
      final tp = TextPainter(
        text: TextSpan(text: tr(mine[i].$1), style: TextStyle(color: text, fontSize: 11, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.rtl,
      )..layout();
      final p = _pt(c, r + 16, i, n, 100);
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant RadarPainter o) => o.mine != mine || o.other != other;
}

/// لوحة التحليل التكتيكي: ملاءمة الأسلوب للاعبين + رادار + اقتراح مضاد للخصم القادم
class TacticsInsight extends StatelessWidget {
  final GameState gs;
  const TacticsInsight({super.key, required this.gs});

  Widget _bar(FitItem it) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(it.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13))),
            Text('${it.score.round()}%', style: TextStyle(fontWeight: FontWeight.w900, color: _col(it.score))),
          ]),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: it.score / 100),
              duration: const Duration(milliseconds: 600),
              curve: Curves.easeOutCubic,
              builder: (_, v, __) => LinearProgressIndicator(value: v, minHeight: 8, color: _col(it.score), backgroundColor: kMuted.withOpacity(0.18)),
            ),
          ),
          const SizedBox(height: 3),
          Text(it.note, style: const TextStyle(color: kMuted, fontSize: 11.5, height: 1.35)),
        ]),
      );

  static const _names = {
    'mentality': ['دفاعية', 'حذرة', 'متوازنة', 'هجومية', 'شاملة'],
    'pressing': ['منخفض', 'متوسط', 'عالٍ'],
    'tempo': ['بطيء', 'عادي', 'سريع'],
    'width': ['ضيّق', 'عادي', 'واسع'],
    'defLine': ['عميق', 'عادي', 'مرتفع'],
    'passing': ['قصير', 'مختلط', 'مباشر'],
  };
  static const _labels = {'mentality': 'العقلية', 'pressing': 'الضغط', 'tempo': 'الإيقاع', 'width': 'العرض', 'defLine': 'خط الدفاع', 'passing': 'أسلوب التمرير'};

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gs,
      builder: (context, _) {
        final t = gs.user;
        final xi = t.lineup;
        if (xi.length != 11) return const SizedBox.shrink();
        final items = TacticFit.analyze(t, xi);
        final all = TacticFit.overall(items);
        final eff = (TacticFit.factor(t, xi) - 1) * 100;
        final cs = Theme.of(context).colorScheme;
        final f = gs.userFixture;
        Team? opp;
        if (f != null && !gs.fired && !gs.seasonOver) {
          try {
            opp = gs.team(f.home == t.id ? f.away : f.home);
          } catch (_) {}
        }
        final plan = opp == null ? null : CounterPlan.vs(t, opp, xi);
        final cur = {'mentality': t.mentality, 'pressing': t.pressing, 'tempo': t.tempo, 'width': t.width, 'defLine': t.defLine, 'passing': t.passing};
        final diffs = plan == null ? <String>[] : [for (final k in cur.keys) if (plan.set[k] != cur[k]) k];
        List<(String, double)>? oppRadar;
        if (opp != null) {
          try {
            final ox = opp.lineup.length == 11 ? opp.lineup : (opp.squad.where((p) => p.available).toList()..sort((a, b) => b.overall.compareTo(a.overall))).take(11).toList();
            oppRadar = TacticFit.radar(opp, ox);
          } catch (_) {}
        }
        return Panel(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('ملاءمة التكتيك للاعبيك', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(color: _col(all).withOpacity(0.15), borderRadius: BorderRadius.circular(20)),
                child: Text('${all.round()}%', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: _col(all))),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
              eff >= 0.05 ? '${tr('أثره التقديري على قوة الفريق')}: +${eff.toStringAsFixed(1)}%' : (eff <= -0.05 ? '${tr('أثره التقديري على قوة الفريق')}: ${eff.toStringAsFixed(1)}%' : tr('أثره التقديري على قوة الفريق: محايد')),
              style: TextStyle(color: eff >= 0 ? _kGood : _kBad, fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 230,
              child: CustomPaint(
                size: const Size(double.infinity, 230),
                painter: RadarPainter(TacticFit.radar(t, xi), oppRadar, cs.primary, kMuted.withOpacity(0.35), cs.onSurface),
              ),
            ),
            if (oppRadar != null)
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                Container(width: 10, height: 10, decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle)),
                const SizedBox(width: 5),
                Text(t.name, style: const TextStyle(fontSize: 11.5)),
                const SizedBox(width: 14),
                Container(width: 10, height: 10, decoration: const BoxDecoration(color: _kBad, shape: BoxShape.circle)),
                const SizedBox(width: 5),
                Text(opp!.name, style: const TextStyle(fontSize: 11.5)),
              ]),
            const SizedBox(height: 6),
            for (final it in items) _bar(it),
            if (plan != null) ...[
              const Divider(height: 24),
              Text('${tr('اقتراح مضاد لـ')}${opp!.name}', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
              const SizedBox(height: 6),
              for (final r in plan.reasons) Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('• '), Expanded(child: Text(r, style: const TextStyle(fontSize: 13, height: 1.4)))])),
              const SizedBox(height: 8),
              if (diffs.isEmpty)
                Text('✅ ${tr('تكتيكك الحالي يطابق الاقتراح')}', style: const TextStyle(color: _kGood, fontWeight: FontWeight.w800))
              else ...[
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final k in diffs)
                    Chip(
                      visualDensity: VisualDensity.compact,
                      label: Text('${tr(_labels[k]!)}: ${tr(_names[k]![cur[k]!])} ← ${tr(_names[k]![plan.set[k]!])}', style: const TextStyle(fontSize: 12)),
                    ),
                ]),
                const SizedBox(height: 8),
                FilledButton.icon(
                  icon: const Icon(Icons.bolt, size: 18),
                  label: const Text('تطبيق الاقتراح'),
                  onPressed: () {
                    gs.setMentality(plan.set['mentality']!);
                    gs.setPressing(plan.set['pressing']!);
                    gs.setTempo(plan.set['tempo']!);
                    gs.setWidth(plan.set['width']!);
                    gs.setDefLine(plan.set['defLine']!);
                    gs.setPassing(plan.set['passing']!);
                    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('طُبّق الاقتراح التكتيكي'))));
                  },
                ),
              ],
              const SizedBox(height: 4),
              const Text('اقتراح استرشادي مبني على أسلوب الخصم وقدرات لاعبيك، وليس ضماناً للنتيجة', style: TextStyle(color: kMuted, fontSize: 11)),
            ],
          ]),
        );
      },
    );
  }
}
