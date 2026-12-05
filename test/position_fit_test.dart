import 'package:flutter_test/flutter_test.dart';
import 'package:football_manager/attributes.dart';
import 'package:football_manager/engine.dart';
import 'package:football_manager/models.dart';

Player mk(int id, Pos pos, String sub) => Player(id: id, name: 'p$id', age: 26, pos: pos, atk: 70, def: 70, pas: 70, gk: pos == Pos.gk ? 70 : 20, potential: 75)..sub = sub;

void main() {
  test('عقوبة المركز تتدرج بالقرب لا بنسبة موحدة', () {
    expect(posFit(DPos.cb, DPos.cb), 1.0);
    final cbAsLb = posFit(DPos.cb, DPos.lb);
    final rbAsLb = posFit(DPos.rb, DPos.lb);
    final dmAsCb = posFit(DPos.dm, DPos.cb);
    final cbAsSt = posFit(DPos.cb, DPos.st);
    expect(cbAsLb, inInclusiveRange(0.88, 0.93));
    expect(rbAsLb, inInclusiveRange(0.88, 0.94));
    expect(dmAsCb, inInclusiveRange(0.85, 0.90));
    expect(cbAsSt, lessThan(0.7));
    expect(posFit(DPos.st, DPos.lw), greaterThan(posFit(DPos.cb, DPos.lw)));
    expect(posFit(DPos.gk, DPos.cb), 0.3);
    expect(posFit(DPos.cm, DPos.gk), 0.2);
  });

  test('تحويل المركز الدقيق من المصدر والافتراضي حسب الخط', () {
    expect(dposOf('Left-Back', 1), DPos.lb);
    expect(dposOf('Right Winger', 3), DPos.rw);
    expect(dposOf('Second Striker', 3), DPos.st);
    expect(dposOf(null, 1), DPos.cb);
    expect(dposOf('', 2), DPos.cm);
    expect(dposOf(null, 3), DPos.st);
  });

  test('خانات كل تشكيلة 11 وتطابق عدد كل خط', () {
    for (final f in formations) {
      final ds = formationDSlots(f.name, f.d, f.m, f.a);
      expect(ds.length, 11, reason: f.name);
      expect(ds.first, DPos.gk);
      expect(ds.sublist(1, 1 + f.d).every((x) => const {DPos.cb, DPos.lb, DPos.rb}.contains(x)), true, reason: f.name);
      expect(ds.sublist(1 + f.d, 1 + f.d + f.m).length, f.m, reason: f.name);
      expect(ds.sublist(1 + f.d + f.m).length, f.a, reason: f.name);
    }
  });

  test('أفضل توزيع يضع كل لاعب في أقرب مركز', () {
    final a = bestAssign([DPos.rb, DPos.cb, DPos.cb, DPos.lb], [DPos.lb, DPos.cb, DPos.cb, DPos.rb]);
    expect(a[0], 3); // الظهير الأيمن على اليمين
    expect(a[3], 0);
  });

  test('خانة المحرك: لاعب في مركزه أقوى منه خارجه', () {
    final lb = mk(1, Pos.def, 'Left-Back');
    final cb = mk(2, Pos.def, 'Centre-Back');
    final st = mk(3, Pos.att, 'Centre-Forward');
    final nat = Slot(Pos.def, lb)..d = DPos.lb;
    final off = Slot(Pos.def, cb)..d = DPos.lb;
    final far = Slot(Pos.def, st)..d = DPos.lb;
    expect(nat.rate, greaterThan(off.rate));
    expect(off.rate, greaterThan(far.rate));
    expect(nat.fit, 1.0);
    // بلا تفاصيل: السلوك القديم
    expect(Slot(Pos.def, cb).rate, cb.effective);
    expect(Slot(Pos.def, st).rate, closeTo(st.effective * 0.85, 1e-9));
  });

  test('الاختيار التلقائي يفضّل الظهير الحقيقي على الأعلى تقييماً من غير مركزه', () {
    final squad = <Player>[
      mk(1, Pos.gk, 'Goalkeeper'),
      for (var i = 0; i < 3; i++) mk(10 + i, Pos.def, 'Centre-Back')..def = 76,
      mk(20, Pos.def, 'Left-Back')..def = 68,
      mk(21, Pos.def, 'Right-Back')..def = 68,
      for (var i = 0; i < 5; i++) mk(30 + i, Pos.mid, 'Central Midfield'),
      for (var i = 0; i < 3; i++) mk(40 + i, Pos.att, 'Centre-Forward'),
    ];
    final t = Team(id: 0, name: 'T', reputation: 3, squad: squad, budget: 10);
    t.setFormation(formations[0]);
    expect(t.lineup[1].sub, 'Left-Back');
    expect(t.lineup[4].sub, 'Right-Back');
  });
}
