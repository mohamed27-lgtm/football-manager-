/// المراكز الدقيقة (من بيانات Transfermarkt الحقيقية للاعب) وعقوبة اللعب خارج المركز حسب القرب.
enum DPos { gk, cb, lb, rb, dm, cm, am, lw, rw, st }

/// المركز الدقيق من النص الإنجليزي للمصدر؛ يعود لمركز افتراضي حسب الخط عند الغياب (0 حارس، 1 دفاع، 2 وسط، 3 هجوم)
DPos dposOf(String? sub, int line) {
  switch (sub) {
    case 'Goalkeeper':
      return DPos.gk;
    case 'Centre-Back':
      return DPos.cb;
    case 'Left-Back':
      return DPos.lb;
    case 'Right-Back':
      return DPos.rb;
    case 'Defensive Midfield':
      return DPos.dm;
    case 'Central Midfield':
      return DPos.cm;
    case 'Attacking Midfield':
      return DPos.am;
    case 'Left Midfield':
    case 'Left Winger':
      return DPos.lw;
    case 'Right Midfield':
    case 'Right Winger':
      return DPos.rw;
    case 'Centre-Forward':
    case 'Second Striker':
      return DPos.st;
  }
  return switch (line) { 0 => DPos.gk, 1 => DPos.cb, 2 => DPos.cm, _ => DPos.st };
}

String dposAr(DPos d) => switch (d) {
      DPos.gk => 'حارس مرمى',
      DPos.cb => 'قلب دفاع',
      DPos.lb => 'ظهير أيسر',
      DPos.rb => 'ظهير أيمن',
      DPos.dm => 'وسط مدافع',
      DPos.cm => 'وسط ميدان',
      DPos.am => 'وسط مهاجم',
      DPos.lw => 'جناح أيسر',
      DPos.rw => 'جناح أيمن',
      DPos.st => 'رأس حربة',
    };

// (عرض: -1 يسار … 1 يمين، عمق: 0 قرب المرمى … 1 قرب مرمى الخصم)
const _xy = <DPos, (double, double)>{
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

/// نسبة كفاءة لاعب مركزه [nat] حين يلعب في [slot]: 1 في مركزه، وتنقص بالبعد في العمق (أثقل) والعرض (أخف).
/// أمثلة: قلب دفاع كظهير ≈ 0.90، ظهير أيمن كأيسر ≈ 0.91، وسط مدافع كقلب دفاع ≈ 0.88، قلب دفاع كمهاجم ≈ 0.62.
double posFit(DPos nat, DPos slot) {
  if (nat == slot) return 1.0;
  if (slot == DPos.gk) return 0.2;
  if (nat == DPos.gk) return 0.3;
  final a = _xy[nat]!, b = _xy[slot]!;
  return (1 - 0.5 * (a.$2 - b.$2).abs() - 0.045 * (a.$1 - b.$1).abs()).clamp(0.5, 1.0).toDouble();
}

/// مراكز الخانات الإحدى عشرة لكل تشكيلة بنفس ترتيب خانات الفريق (حارس، دفاع، وسط، هجوم)
List<DPos> formationDSlots(String name, int d, int m, int a) {
  List<DPos> back() => switch (d) {
        3 => [DPos.cb, DPos.cb, DPos.cb],
        5 => [DPos.lb, DPos.cb, DPos.cb, DPos.cb, DPos.rb],
        _ => [DPos.lb, DPos.cb, DPos.cb, DPos.rb],
      };
  final mid = switch (name) {
    '4-4-2' => [DPos.lw, DPos.cm, DPos.cm, DPos.rw],
    '4-3-3' || '5-3-2' => [DPos.dm, DPos.cm, DPos.cm],
    '3-5-2' => [DPos.lw, DPos.dm, DPos.cm, DPos.am, DPos.rw],
    '4-5-1' => [DPos.lw, DPos.cm, DPos.cm, DPos.cm, DPos.rw],
    '4-2-3-1' => [DPos.dm, DPos.dm, DPos.lw, DPos.am, DPos.rw],
    _ => [for (var i = 0; i < m; i++) DPos.cm],
  };
  final att = switch (name) {
    '4-3-3' => [DPos.lw, DPos.st, DPos.rw],
    _ => [for (var i = 0; i < a; i++) DPos.st],
  };
  return [DPos.gk, ...back(), ...mid, ...att];
}

/// أفضل توزيع لمجموعة لاعبين على مراكز خطّ واحد: يعيد فهرس المركز لكل لاعب (تجريب كل التبديلات، الحد الأقصى 5)
List<int> bestAssign(List<DPos> players, List<DPos> slots) {
  final n = players.length;
  var best = List<int>.generate(n, (i) => i);
  var bestV = -1.0;
  final cur = List<int>.filled(n, 0);
  final used = List<bool>.filled(n, false);
  void go(int i, double v) {
    if (i == n) {
      if (v > bestV) {
        bestV = v;
        best = [...cur];
      }
      return;
    }
    for (var k = 0; k < n; k++) {
      if (used[k]) continue;
      used[k] = true;
      cur[i] = k;
      go(i + 1, v + posFit(players[i], slots[k]));
      used[k] = false;
    }
  }

  go(0, 0);
  return best;
}
