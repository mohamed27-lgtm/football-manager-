import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:football_manager/data.dart';
import 'package:football_manager/engine.dart';
import 'package:football_manager/models.dart';

/// مسح معايرة المحرك: يطبع أرقاماً لعدة تركيبات لمقارنتها بأرقام الدوريات الحقيقية
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('مسح المعايرة', () {
    final combos = <List<double>>[
      [0.26, 0.7, 0.9, 0.23],
    ];
    for (final c in combos) {
      EngineTune.shotScale = c[0];
      EngineTune.shotExp = c[1];
      EngineTune.gkExp = c[2];
      EngineTune.xgScale = c[3];
      final r = Random(7);
      var n = 0, goals = 0, hw = 0, dr = 0, o25 = 0, btts = 0;
      for (var i = 0; i < 1500; i++) {
        final h = createTeam(r, 0, 'H', 3 + r.nextInt(3));
        final a = createTeam(r, 1, 'A', 3 + r.nextInt(3));
        final m = MatchSim(h, a, random: r)..simulateAll();
        n++;
        goals += m.home.goals + m.away.goals;
        if (m.home.goals > m.away.goals) hw++;
        if (m.home.goals == m.away.goals) dr++;
        if (m.home.goals + m.away.goals > 2) o25++;
        if (m.home.goals > 0 && m.away.goals > 0) btts++;
      }
      var sw = 0, sd = 0, ew = 0, ed = 0;
      for (var i = 0; i < 800; i++) {
        final h = createTeam(r, 0, 'H', 7), a = createTeam(r, 1, 'A', 3);
        final m = MatchSim(h, a, random: r)..simulateAll();
        if (m.home.goals > m.away.goals) sw++;
        if (m.home.goals == m.away.goals) sd++;
        final h2 = createTeam(r, 0, 'H', 5), a2 = createTeam(r, 1, 'A', 5);
        final m2 = MatchSim(h2, a2, random: r)..simulateAll();
        if (m2.home.goals > m2.away.goals) ew++;
        if (m2.home.goals == m2.away.goals) ed++;
      }
      // دوري كامل 20 فريقاً بسمعات 3..6
      final ts = [for (var i = 0; i < 20; i++) createTeam(r, i, 'T$i', 3 + i % 4)];
      final pts = List<int>.filled(20, 0);
      for (var i = 0; i < 20; i++) {
        for (var j = 0; j < 20; j++) {
          if (i == j) continue;
          final m = MatchSim(ts[i], ts[j], random: r)..simulateAll();
          if (m.home.goals > m.away.goals) {
            pts[i] += 3;
          } else if (m.home.goals == m.away.goals) {
            pts[i]++;
            pts[j]++;
          } else {
            pts[j] += 3;
          }
        }
      }
      pts.sort();
      // حدود الواقع: أهداف 2.5–3.0، تعادل 21–28%، فوز المضيف 40–49%، فوز الأقوى جداً 70–82%
      expect(goals / n, inInclusiveRange(2.5, 3.0));
      expect(dr * 100 / n, inInclusiveRange(21, 28));
      expect(hw * 100 / n, inInclusiveRange(40, 49));
      expect(sw * 100 / 800, inInclusiveRange(70, 82));
      expect(ed * 100 / 800, inInclusiveRange(19, 30));
      // ignore: avoid_print
      print('CALIB ${c.join(',')} | goals=${(goals / n).toStringAsFixed(2)} home=${(hw * 100 / n).toStringAsFixed(1)} draw=${(dr * 100 / n).toStringAsFixed(1)} o25=${(o25 * 100 / n).toStringAsFixed(1)} btts=${(btts * 100 / n).toStringAsFixed(1)} | strongWin=${(sw * 100 / 800).toStringAsFixed(1)} strongDraw=${(sd * 100 / 800).toStringAsFixed(1)} equalHome=${(ew * 100 / 800).toStringAsFixed(1)} equalDraw=${(ed * 100 / 800).toStringAsFixed(1)} | champ=${pts.last} last=${pts.first} median=${pts[10]}');
    }
    // القيم الافتراضية تُعاد
    EngineTune.shotScale = 0.26;
    EngineTune.shotExp = 0.7;
    EngineTune.gkExp = 0.9;
    EngineTune.xgScale = 0.23;
  });
}
