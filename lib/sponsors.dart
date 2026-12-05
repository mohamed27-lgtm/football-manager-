import 'cups.dart' show confedOf;
import 'economy_tier.dart';

/// صفقة رعاية (أسماء علامات تجارية حقيقية للمحاكاة فقط، بلا شعارات)
class SponsorDeal {
  final String type; // shirt / kit / stadium
  final String brand;
  double weekly;
  int years;
  /// بنود العقد: مكافأة نهاية الموسم عند إنهاء الدوري ضمن المركز [target]، تخفيض عند الهبوط، زيادة سنوية
  int target;
  double endBonus;
  bool relCut;
  double esc;
  SponsorDeal(this.type, this.brand, this.weekly, this.years, {this.target = 0, this.endBonus = 0, this.relCut = false, this.esc = 0});

  Map<String, dynamic> toJson() => {'t': type, 'b': brand, 'w': weekly, 'y': years, 'tg': target, 'eb': endBonus, 'rc': relCut, 'es': esc};
  factory SponsorDeal.fromJson(Map<String, dynamic> j) => SponsorDeal(j['t'] as String, j['b'] as String, (j['w'] as num).toDouble(), j['y'] as int,
      target: (j['tg'] as int?) ?? 0, endBonus: (j['eb'] as num?)?.toDouble() ?? 0, relCut: (j['rc'] as bool?) ?? false, esc: (j['es'] as num?)?.toDouble() ?? 0);
}

class SponsorOffer {
  final SponsorDeal deal;
  final double bonus;
  /// عدد مرات التفاوض (كل مرة أقل نجاحاً) وأسابيع الصلاحية المتبقية
  final int nego;
  final int ttl;
  final bool renewal; // عرض تجديد من راعٍ حالي
  const SponsorOffer(this.deal, this.bonus, {this.nego = 0, this.ttl = 14, this.renewal = false});
  SponsorOffer copy({SponsorDeal? deal, int? nego, int? ttl}) => SponsorOffer(deal ?? this.deal, bonus, nego: nego ?? this.nego, ttl: ttl ?? this.ttl, renewal: renewal);
  Map<String, dynamic> toJson() => {...deal.toJson(), 'bonus': bonus, 'ng': nego, 'ttl': ttl, 'rn': renewal};
  factory SponsorOffer.fromJson(Map<String, dynamic> j) =>
      SponsorOffer(SponsorDeal.fromJson(j), (j['bonus'] as num).toDouble(), nego: (j['ng'] as int?) ?? 0, ttl: (j['ttl'] as int?) ?? 14, renewal: (j['rn'] as bool?) ?? false);
}

const sponsorTypes = <String, String>{
  'shirt': 'راعي القميص',
  'kit': 'مصنّع الأطقم',
  'stadium': 'تسمية الملعب',
};

/// (الاسم، فئة 1 الأعلى … 3، شعبية مطلوبة)
const sponsorBrands = <String, List<(String, int)>>{
  'shirt': [
    ('Emirates', 1), ('Qatar Airways', 1), ('Etihad Airways', 1), ('Samsung', 1),
    ('Rakuten', 2), ('Allianz', 2), ('Turkish Airlines', 2), ('Orange', 2), ('Spotify', 2),
    ('Ooredoo', 3), ('Huawei', 3), ('Coca-Cola', 3), ('Visit Rwanda', 3),
  ],
  'kit': [
    ('Nike', 1), ('Adidas', 1), ('Puma', 1),
    ('Umbro', 2), ('New Balance', 2), ('Kappa', 2),
    ('Macron', 3), ('Joma', 3), ('Hummel', 3),
  ],
  'stadium': [
    ('Etihad', 1), ('Emirates', 1), ('Allianz', 2), ('Signal Iduna', 2),
    ('Vodafone', 2), ('Orange', 3), ('Ooredoo', 3), ('Carrefour', 3),
  ],
};

const tierMult = {1: 1.45, 2: 1.1, 3: 0.8};
const tierFans = {1: 62.0, 2: 38.0, 3: 0.0};
const typeMult = {'shirt': 1.0, 'kit': 0.65, 'stadium': 0.5};

/// المنطقة التجارية للدولة: تحدد العلامات التي تهتم برعاية أنديتها
String sponsorRegion(String country) {
  const gulf = {'السعودية', 'الإمارات', 'قطر'};
  if (gulf.contains(country)) return 'gulf';
  if (leagueEcon(country) >= 0.6) return 'elite';
  return switch (confedOf(country).id) {
    'caf' => 'africa',
    'uefa' => 'europe',
    _ => 'world',
  };
}

/// علامات كل منطقة: الأفريقي لا ترعاه Emirates في الغالب بل شركات الاتصالات والبنوك المحلية
const _regional = <String, Map<String, List<(String, int)>>>{
  'africa': {
    'shirt': [('Total Energies', 1), ('MTN', 1), ('Orange', 2), ('Vodafone', 2), ('Ooredoo', 2), ('Visit Rwanda', 2), ('Jumia', 3), ('Access Bank', 3), ('Safaricom', 3), ('Dangote', 3)],
    'kit': [('Puma', 1), ('Adidas', 1), ('Umbro', 2), ('Kappa', 2), ('Joma', 3), ('Macron', 3), ('Hummel', 3), ('Kelme', 3)],
    'stadium': [('Total Energies', 1), ('MTN', 2), ('Orange', 2), ('Vodafone', 2), ('Ooredoo', 3), ('Carrefour', 3)],
  },
  'gulf': {
    'shirt': [('Emirates', 1), ('Qatar Airways', 1), ('Aramco', 1), ('STC', 1), ('Etihad Airways', 1), ('Mobily', 2), ('Zain', 2), ('Ooredoo', 2), ('Almarai', 3), ('Al Rajhi Bank', 3)],
    'kit': [('Nike', 1), ('Adidas', 1), ('Puma', 1), ('Umbro', 2), ('New Balance', 2), ('Kappa', 3)],
    'stadium': [('Etihad', 1), ('Emirates', 1), ('STC', 2), ('Zain', 2), ('Ooredoo', 3), ('Carrefour', 3)],
  },
  'europe': {
    'shirt': [('Rakuten', 2), ('Allianz', 2), ('Turkish Airlines', 2), ('Orange', 2), ('Spotify', 2), ('Vodafone', 3), ('Coca-Cola', 3), ('Carrefour', 3), ('Huawei', 3)],
    'kit': [('Puma', 1), ('Adidas', 1), ('Umbro', 2), ('New Balance', 2), ('Kappa', 2), ('Macron', 3), ('Joma', 3), ('Hummel', 3)],
    'stadium': [('Allianz', 2), ('Signal Iduna', 2), ('Vodafone', 2), ('Orange', 3), ('Carrefour', 3)],
  },
  'world': {
    'shirt': [('Samsung', 1), ('Rakuten', 2), ('Huawei', 2), ('Coca-Cola', 2), ('Orange', 3), ('Ooredoo', 3), ('Visit Rwanda', 3)],
    'kit': [('Nike', 1), ('Adidas', 1), ('Puma', 1), ('Umbro', 2), ('New Balance', 2), ('Kappa', 2), ('Macron', 3), ('Joma', 3), ('Hummel', 3)],
    'stadium': [('Allianz', 2), ('Vodafone', 2), ('Orange', 3), ('Ooredoo', 3), ('Carrefour', 3)],
  },
};

List<(String, int)> sponsorBrandsFor(String type, String country) => sponsorRegion(country) == 'elite' ? sponsorBrands[type]! : _regional[sponsorRegion(country)]![type]!;
