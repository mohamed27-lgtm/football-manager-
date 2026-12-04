import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Text;
import 'package:flutter/services.dart' show rootBundle;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'countries.dart' show countryByName;
import 'flags.dart';
import 'widgets.dart';

/// شعارات المنتخبات الوطنية الحقيقية: الروابط في assets/nat_teams.json، والصور تُنزَّل من صفحة التنزيلات (docs/nat_crests)
class NatCrestStore {
  static final Map<String, String> ids = {}; // رمز الدولة ← رابط الشعار (TheSportsDB)
  static final _files = <String, File>{};
  static final version = ValueNotifier<int>(0);
  static Directory? _dir;

  static int get total => ids.length;
  static int get count => ids.keys.where(_files.containsKey).length;
  static bool get full => total > 0 && count >= total;

  static Future<Directory> _d() async {
    if (_dir != null) return _dir!;
    final docs = await getApplicationDocumentsDirectory();
    return _dir = Directory('${docs.path}/nat_crests')..createSync(recursive: true);
  }

  static Future<void> init() async {
    try {
      final m = json.decode(await rootBundle.loadString('assets/nat_teams.json')) as Map<String, dynamic>;
      ids
        ..clear()
        ..addAll({for (final e in m.entries) e.key: e.value as String});
    } catch (_) {}
    try {
      final d = await _d();
      _files.clear();
      for (final f in d.listSync()) {
        if (f is File && f.path.endsWith('.png') && f.lengthSync() > 200) {
          _files[f.uri.pathSegments.last.replaceAll('.png', '')] = f;
        }
      }
      version.value++;
    } catch (_) {}
  }

  static String? isoOf(String nation) => kCountryIso[nation] ?? countryByName(nation)?.iso;

  static File? fileOf(String nation) {
    final iso = isoOf(nation);
    return iso == null ? null : _files[iso];
  }

  /// ينزّل الشعارات الناقصة؛ يعيد عدد الإخفاقات
  static Future<int> download(void Function(double) progress) async {
    final d = await _d();
    final todo = ids.keys.toList();
    var fail = 0;
    for (var i = 0; i < todo.length; i++) {
      final iso = todo[i];
      progress(i / todo.length);
      if (_files.containsKey(iso)) continue;
      try {
        final r = await http.get(Uri.parse(ids[iso]!)).timeout(const Duration(seconds: 20));
        if (r.statusCode == 200 && r.bodyBytes.length > 200 && r.bodyBytes[0] == 0x89) {
          final f = File('${d.path}/$iso.png');
          await f.writeAsBytes(r.bodyBytes);
          _files[iso] = f;
        } else {
          fail++;
        }
      } catch (_) {
        fail++;
      }
    }
    progress(1);
    version.value++;
    return fail;
  }

  static Future<void> remove() async {
    try {
      final d = await _d();
      if (await d.exists()) await d.delete(recursive: true);
      _dir = null;
    } catch (_) {}
    _files.clear();
    version.value++;
  }
}

/// شعار المنتخب (اتحاد الكرة) إن كان منزّلاً، وإلا العلم الاعتيادي
class NatCrest extends StatelessWidget {
  final String nation;
  final double size;
  const NatCrest(this.nation, {super.key, this.size = 48});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: NatCrestStore.version,
        builder: (_, __, ___) {
          final f = NatCrestStore.fileOf(nation);
          if (f == null) return FlagBadge(nation, size: size);
          return SizedBox(
            width: size * 1.1,
            height: size * 0.74 + size * 0.1,
            child: Unfilter(child: Image.file(f, fit: BoxFit.contain, errorBuilder: (_, __, ___) => FlagBadge(nation, size: size))),
          );
        },
      );
}
