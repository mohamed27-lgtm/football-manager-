import 'package:flutter/material.dart' hide Text;
import 'game_state.dart';
import 'i18n.dart';
import 'nat_crests.dart';
import 'match_pages.dart' show gameBar;
import 'national_team_screen.dart';
import 'widgets.dart';
import 'world.dart' show kConfNames;

/// اختيار أي منتخب في العالم لتدريبه (بشعاره الحقيقي إن نُزّل، وإلا علمه)
class NatPickScreen extends StatefulWidget {
  final GameState gs;
  const NatPickScreen({super.key, required this.gs});
  @override
  State<NatPickScreen> createState() => _NatPickScreenState();
}

class _NatPickScreenState extends State<NatPickScreen> {
  GameState get gs => widget.gs;
  String query = '';
  String conf = ''; // '' = كل الاتحادات
  final Map<String, int> _count = {};
  final Map<String, int> _best = {};

  @override
  void initState() {
    super.initState();
    gs.ensureNat();
    for (final n in gs.nat.pubRanking) {
      final l = gs.natPlayers(n);
      _count[n] = l.length;
      _best[n] = l.isEmpty ? 0 : l.first.$1.overall;
    }
  }

  Future<void> _coach(String nation) async {
    final ok = await confirmDialog(context,
        title: 'تدريب منتخب $nation',
        body: gs.natJob != null
            ? 'تدرّب منتخباً بالفعل.'
            : 'تدريب المنتخب يعني ترك ${gs.user.name}: لا يمكن تدريب نادٍ ومنتخب معاً. يواصل ناديك اللعب آلياً دون تدخلك.',
        confirm: 'تدريب المنتخب وترك النادي',
        danger: true);
    if (ok != true) return;
    final err = gs.chooseNatJob(nation);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err ?? 'أصبحت مدرباً لمنتخب $nation ✅')));
    if (err == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final rank = gs.nat.pubRanking;
    final rows = <(int, String)>[
      for (var i = 0; i < rank.length; i++)
        if ((_count[rank[i]] ?? 0) >= 14 && (conf.isEmpty || gs.nat.conf[rank[i]] == conf) && (query.isEmpty || rank[i].contains(query.trim())))
          (i + 1, rank[i]),
    ];
    return Scaffold(
      appBar: gameBar(context, gs, 'اختر منتخباً لتدريبه'),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
          child: TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: InputDecoration(
              hintText: 'ابحث عن منتخب…',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: kCard,
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: kLine)),
            ),
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(label: const Text('الكل'), selected: conf.isEmpty, onSelected: (_) => setState(() => conf = ''))),
            for (final e in kConfNames.entries)
              Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(label: Text(e.value), selected: conf == e.key, onSelected: (_) => setState(() => conf = e.key))),
          ]),
        ),
        Expanded(
          child: rows.isEmpty
              ? const EmptyState(icon: Icons.flag_outlined, title: 'لا نتائج', subtitle: 'جرّب اسماً آخر أو اتحاداً مختلفاً')
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final (pos, n) = rows[i];
                    final pts = gs.nat.pub[n] ?? gs.nat.rating(n);
                    final mine = gs.natJob == n;
                    return GestureDetector(
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NationScreen(gs: gs, nation: n))),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(color: kCard, borderRadius: BorderRadius.circular(14), border: Border.all(color: mine ? kPrimary : kLine)),
                        child: Row(children: [
                          SizedBox(width: 30, child: Text('#$pos', style: const TextStyle(fontWeight: FontWeight.w900, color: kPrimary))),
                          NatCrest(n, size: 40),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
                              Text('${kConfNames[gs.nat.conf[n]] ?? ''} • ${pts.toStringAsFixed(0)} نقطة • أفضل لاعب ${_best[n]}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: kMuted, fontSize: 11.5)),
                            ]),
                          ),
                          const SizedBox(width: 8),
                          mine
                              ? const Text('منتخبك', style: TextStyle(color: kPrimary, fontWeight: FontWeight.w900))
                              : FilledButton(
                                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8), minimumSize: const Size(0, 36)),
                                  onPressed: gs.natJob != null ? null : () => _coach(n),
                                  child: const Text('تدريب'),
                                ),
                        ]),
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}
