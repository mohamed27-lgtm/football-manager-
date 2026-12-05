import 'dart:convert';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:football_manager/cups.dart';
import 'package:football_manager/latin_format.dart';

void main() {
  setUp(() => coefBook.reset());
  tearDown(() => coefBook.reset());

  test('الدول اللاتينية تتبع اتحادها وأعداد المشاركين حقيقية', () {
    expect(confedOf('كولومبيا').id, 'conmebol');
    expect(confedOf('تشيلي').id, 'conmebol');
    expect(confedOf('المكسيك').id, 'concacaf');
    expect(kUefa.sizeOf(0), 36);
    expect(kUefa.sizeOf(2), 36);
    expect(confedOf('البرازيل').sizeOf(0), 32);
    expect(confedOf('السعودية').sizeOf(0), 24);
    expect(confedOf('مصر').sizeOf(0), 16);
    expect(slotsFor('البرازيل').$1, 6);
    expect(slotsFor('البرازيل').$2, 6);
  });

  test('مقاعد أوروبا من ترتيب المعامل: الخامسة 3 والسابعة فما دون مقعد', () {
    final r = coefBook.ranking(kUefa);
    expect(r.first, 'إنجلترا');
    expect(slotsFor(r[0]).$1, 4);
    expect(slotsFor(r[4]).$1, 3);
    expect(slotsFor(r[10]).$1, 1);
  });

  test('المعامل يتحرك بنتائج الأندية ويغيّر المقاعد', () {
    final before = coefBook.rankOf('بلجيكا');
    for (var s = 0; s < 4; s++) {
      for (final c in ['بلجيكا']) {
        for (var k = 0; k < 4; k++) {
          coefBook.add(c, 'نادي$k', 14);
        }
      }
      coefBook.closeSeason();
    }
    final after = coefBook.rankOf('بلجيكا');
    expect(after, lessThan(before));
    // التخزين
    final j = jsonDecode(jsonEncode(coefBook.toJson())) as Map<String, dynamic>;
    final tot = coefBook.total('بلجيكا');
    coefBook.reset();
    coefBook.load(j);
    expect(coefBook.total('بلجيكا'), closeTo(tot, 1e-9));
  });

  test('دولتا الأداء الأوروبي تأخذان مقعد أبطال إضافياً', () {
    coefBook.last['هولندا'] = 30;
    coefBook.last['بلجيكا'] = 28;
    coefBook.last['إنجلترا'] = 10;
    expect(coefBook.eps, {'هولندا', 'بلجيكا'});
    final base = slotsFor('إنجلترا').$1;
    expect(slotsFor('هولندا').$1, greaterThan(2 - 1));
    expect(base, 4);
    expect(slotsFor('بلجيكا').$1, 2); // مرتبتها 8 ← مقعد + إضافي
  });

  test('الليغيّا المكسيكية: 8 متأهلين وبطل منطقي والأقوى يفوز أكثر', () {
    final spec = kPlayoffSpecs['المكسيك']!;
    final order = List.generate(18, (i) => i);
    double st(int i) => 90 - i * 2.0;
    final wins = List.filled(18, 0);
    for (var s = 0; s < 400; s++) {
      final r = runPlayoff(order, spec, st, (i) => 'T$i', Random(s));
      expect(r.field.length, 8);
      expect(r.champion, lessThan(10));
      expect(r.log.isNotEmpty, true);
      wins[r.champion]++;
    }
    expect(wins[0] + wins[1] + wins[2], greaterThan(400 * 0.3));
    expect(wins[0], greaterThan(400 / 8)); // أفضل من التوزيع المتساوي
  });

  test('الأرجنتين بمباراة واحدة وكولومبيا بذهاب وإياب', () {
    final order = List.generate(16, (i) => i);
    final one = runPlayoff(order, kPlayoffSpecs['الأرجنتين']!, (i) => 80, (i) => 'T$i', Random(1));
    final two = runPlayoff(order, kPlayoffSpecs['كولومبيا']!, (i) => 80, (i) => 'T$i', Random(1));
    expect(one.log.length, 7); // 4 + 2 + 1
    expect(two.log.length, 14);
    expect(one.field.length, 8);
  });
}
