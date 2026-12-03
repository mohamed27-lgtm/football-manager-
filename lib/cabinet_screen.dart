import 'package:flutter/material.dart' hide Text;
import 'i18n.dart';
import 'calendar.dart';
import 'game_state.dart';
import 'models.dart';
import 'trophies.dart';
import 'awards_screens.dart' show AwardMedal;
import 'title_screen.dart';
import 'widgets.dart';
import 'match_pages.dart' show gameBar;

const _cGold = Color(0xFFE9C46A), _cWood = Color(0xFF3A2616), _cBrass1 = Color(0xFFE7C872), _cBrass2 = Color(0xFFA57D2C), _cInk = Color(0xFF2A1D05), _cSand = Color(0xFFB9A98A);

/// تسمية الموسم مثل 25/26 من رقم الموسم داخل اللعبة
String seasonLabel(int s) {
  final y = GameCalendar.seasonStart(s).year;
  return '${(y % 100).toString().padLeft(2, '0')}/${((y + 1) % 100).toString().padLeft(2, '0')}';
}

/// خزينة البطولات: رفوف لكل بطولة (نسخها الفائزة) ثم رف الجوائز الفردية للاعبي النادي
class CabinetScreen extends StatelessWidget {
  final GameState gs;
  const CabinetScreen({super.key, required this.gs});

  /// البطولات مرتبة: الدوري، ثم القارية، ثم بقية الكؤوس
  Map<String, List<int>> _titles() {
    final m = <String, List<int>>{};
    for (final h in gs.honours) {
      final p = parseHonour(h);
      if (p == null) continue;
      m.putIfAbsent(p.$1, () => []).add(p.$2);
    }
    for (final v in m.values) {
      v.sort((a, b) => b.compareTo(a));
    }
    int rank(String k) => k == 'الدوري' ? 0 : (k.contains('أبطال') || k.contains('القاري') || k.contains('الأوروبي') || k.contains('العالم') ? 1 : (k.contains('السوبر') ? 3 : 2));
    final keys = m.keys.toList()..sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.compareTo(b));
    return {for (final k in keys) k: m[k]!};
  }

  List<({String id, String title, int season, Player p})> _indiv() {
    final out = <({String id, String title, int season, Player p})>[];
    for (final p in gs.user.squad) {
      for (final a in p.awards) {
        if (a['k'] != 'indiv') continue;
        final id = kAwardInfo.entries.where((e) => e.value.title == a['c']).firstOrNull?.key;
        if (id == null) continue;
        out.add((id: id, title: a['c'] as String, season: a['s'] as int, p: p));
      }
    }
    out.sort((a, b) => b.season.compareTo(a.season));
    return out;
  }

  /// عنوان قسم: اسم البطولة + عدد الألقاب
  Widget _head(String t, String sub) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
        child: Row(children: [
          Text(t, style: const TextStyle(color: _cGold, fontWeight: FontWeight.w900, fontSize: 15)),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, decoration: const BoxDecoration(gradient: LinearGradient(colors: [Color(0x88C9A24A), Color(0x00C9A24A)])))),
          const SizedBox(width: 10),
          Text(sub, style: const TextStyle(color: _cSand, fontSize: 11)),
        ]),
      );

  /// لوحة نحاسية صغيرة تحت الكأس
  Widget _plate(String title, String sub) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(6, 4, 6, 0),
        padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 2),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_cBrass1, _cBrass2]),
          borderRadius: BorderRadius.circular(2),
          boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 2, offset: Offset(0, 1))],
        ),
        child: Column(children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: _cInk, fontWeight: FontWeight.w900, fontSize: 9.5, height: 1.2)),
          Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _cInk, fontSize: 9)),
        ]),
      );

  /// كأس تحت شعاع ضوء مع لوحته
  Widget _item(Widget art, String title, String sub, {bool isNew = false, VoidCallback? onTap}) => GestureDetector(
        onTap: onTap,
        child: Column(children: [
          SizedBox(
            height: 100,
            child: Stack(alignment: Alignment.bottomCenter, clipBehavior: Clip.none, children: [
              const Positioned(top: 0, child: _Beam()),
              Align(alignment: Alignment.bottomCenter, child: art),
              if (isNew)
                Positioned(
                  top: 2,
                  left: 6,
                  child: Container(padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1), decoration: BoxDecoration(color: _cGold, borderRadius: BorderRadius.circular(2)), child: const Text('جديد', style: TextStyle(color: _cInk, fontWeight: FontWeight.w900, fontSize: 10))),
                ),
            ]),
          ),
          _plate(title, sub),
        ]),
      );

  /// خزانة زجاجية بإطار خشبي: كل بطولة في خزانتها الخاصة (3 كؤوس في الرف)
  Widget _cabinet(List<Widget> items) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 3) {
      final chunk = items.skip(i).take(3).toList();
      rows.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 0),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var k = 0; k < 3; k++) Expanded(child: k < chunk.length ? chunk[k] : const SizedBox()),
        ]),
      ));
      rows.add(Container(
        height: 13,
        margin: const EdgeInsets.only(top: 6),
        decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A3320), Color(0xFF1E130A)]), border: Border(top: BorderSide(color: Color(0xFF8A6A3A)))),
      ));
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _cWood, width: 6),
        gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF0A0F17), Color(0xFF121B29)]),
        boxShadow: const [BoxShadow(color: Colors.black87, blurRadius: 18, offset: Offset(0, 10))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Column(children: rows),
        Positioned.fill(
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topRight, end: Alignment.bottomLeft, colors: [Color(0x1CFFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x12FFFFFF)], stops: [0, 0.26, 0.74, 1])),
            ),
          ),
        ),
      ]),
    );
  }

  Widget _stat(String n, String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(color: const Color(0x66000000), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x88C9A24A))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(n, style: const TextStyle(color: _cGold, fontSize: 21, fontWeight: FontWeight.w900, height: 1)),
          Text(label, style: const TextStyle(color: _cSand, fontSize: 10)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final titles = _titles();
    final ind = _indiv();
    final cur = gs.season;
    final total = titles.values.fold<int>(0, (a, v) => a + v.length);
    final byAward = <String, List<({String id, String title, int season, Player p})>>{};
    for (final a in ind) {
      byAward.putIfAbsent(a.title, () => []).add(a);
    }
    String plural(int n, String one, String two, String many) => n == 1 ? one : (n == 2 ? two : many);
    return Scaffold(
      appBar: gameBar(context, gs, 'خزينة البطولات'),
      body: Unfilter(
        child: Container(
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF241810), Color(0xFF140C07)])),
          child: Stack(children: [
            const Positioned.fill(child: IgnorePointer(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -0.85), radius: 0.9, colors: [Color(0x33FFCF7A), Color(0x00000000)]))))),
            ListenableBuilder(
              listenable: gs,
              builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(0, 8, 0, 34), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
                  child: Row(children: [
                    Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: const Color(0xFFC9A24A), width: 2)),
                      child: teamBadge(gs.user, size: 46),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('غرفة ألقاب ${gs.user.name}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: _cGold, fontWeight: FontWeight.w900, fontSize: 19)),
                        Text('${seasonLabel(1)} – ${seasonLabel(cur)}', style: const TextStyle(color: _cSand, fontSize: 11.5)),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    _stat('$total', 'لقباً'),
                    const SizedBox(width: 6),
                    _stat('${ind.length}', 'جائزة فردية'),
                  ]),
                ),
                if (titles.isEmpty && ind.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 60),
                    child: Center(child: Text('الخزينة فارغة — ستظهر هنا كل ألقابك وجوائز لاعبيك', style: TextStyle(color: _cSand))),
                  ),
                for (final e in titles.entries) ...[
                  _head(e.key == 'الدوري' ? gs.leagueName : e.key, '${e.value.length} ${plural(e.value.length, 'لقب', 'لقبان', 'ألقاب')}'),
                  _cabinet([
                    for (final s in e.value)
                      _item(
                        trophyImage(trophyKey(e.key == 'الدوري' ? gs.leagueName : e.key, gs.leagueName, isLeague: e.key == 'الدوري'), size: 90),
                        e.key == 'الدوري' ? gs.leagueName : e.key,
                        seasonLabel(s),
                        isNew: s == cur || s == cur - 1 && gs.seasonOver,
                        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TitleScreen(gs: gs, comp: e.key, season: s))),
                      ),
                  ]),
                ],
                for (final g in byAward.entries) ...[
                  _head(g.key, '${g.value.length} ${plural(g.value.length, 'جائزة', 'جائزتان', 'جوائز')}'),
                  _cabinet([
                    for (final a in g.value)
                      _item(AwardMedal(a.id, size: 70), a.p.name, seasonLabel(a.season), isNew: a.season == cur || a.season == cur - 1 && gs.seasonOver),
                  ]),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// شعاع ضوء من السقف على الكأس
class _Beam extends StatelessWidget {
  const _Beam();
  @override
  Widget build(BuildContext context) => ClipPath(
        clipper: _BeamClip(),
        child: Container(
          width: 66,
          height: 96,
          decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66FFE3A0), Color(0x00FFE3A0)])),
        ),
      );
}

class _BeamClip extends CustomClipper<Path> {
  @override
  Path getClip(Size s) => Path()
    ..moveTo(s.width * 0.38, 0)
    ..lineTo(s.width * 0.62, 0)
    ..lineTo(s.width, s.height)
    ..lineTo(0, s.height)
    ..close();
  @override
  bool shouldReclip(covariant CustomClipper<Path> old) => false;
}
