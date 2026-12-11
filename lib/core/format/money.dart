import '../config.dart';

String formatMoney(dynamic value, {String currency = 'с.'}) {
  final n = value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
  final abs = n.abs();
  final intPart = abs.truncate();
  final frac = ((abs - intPart) * 100).round();
  final withSpaces = _spaces(intPart);
  final sign = n < 0 ? '−' : '';
  if (frac == 0) return '$sign$withSpaces $currency';
  var decimals = frac.toString().padLeft(2, '0');
  if (decimals.endsWith('0')) decimals = decimals.substring(0, 1);
  return '$sign$withSpaces,$decimals $currency';
}

String _spaces(int n) {
  final s = '$n';
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(' ');
    buf.write(s[i]);
  }
  return buf.toString();
}

double? priceFromLabel(String? text) {
  if (text == null || text.isEmpty) return null;
  final raw = text
      .toLowerCase()
      .replaceAll('ё', 'е')
      .replaceAll('cмн', 'смн')
      .replaceAll('cом', 'сом')
      .replaceAll(RegExp(r'сомон[иӣiíì]'), 'сомони');
  final patterns = [
    RegExp(r'(\d+(?:[.,]\d+)?)\s*(?:смн|сомони|сом)(?=$|[\s),.*\-/])'),
    RegExp(r'\*(\d+(?:[.,]\d+)?)\s*(?:смн|сомони|сом)?'),
    RegExp(r'\((\d+(?:[.,]\d+)?)\s*(?:смн|сомони|сом|с\.?)?\)'),
    RegExp(r'(\d+(?:[.,]\d+)?)с(?:мн)?(?=$|[\s),.*\-/])'),
  ];
  double? best;
  for (final pattern in patterns) {
    for (final match in pattern.allMatches(raw)) {
      final num = double.tryParse((match.group(1) ?? '').replaceAll(',', '.'));
      if (num != null && num > 0 && (best == null || num < best)) best = num;
    }
  }
  return best;
}

double asDouble(dynamic value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.replaceAll(',', '.').trim()) ?? 0;
  return 0;
}

double resolveVariantPrice(Map<String, dynamic> variant) {
  final direct = asDouble(variant['price']);
  if (direct > 0) return direct;
  return priceFromLabel(variant['name']?.toString()) ?? 0;
}

List<Map<String, dynamic>> activeVariants(Map<String, dynamic> product) {
  final raw = product['variants'];
  if (raw is! List) return [];
  return raw
      .whereType<Map>()
      .map((e) => Map<String, dynamic>.from(e))
      .where((v) => v['is_active'] != false)
      .toList();
}

double sizeSortKey(Map<String, dynamic> variant) {
  final name = (variant['name'] ?? '').toString().toLowerCase();
  if (RegExp(r'майда|kichik|small|0\s*[,.]?\s*5|½').hasMatch(name)) return 1;
  if (RegExp(r'калон|katta|large|big').hasMatch(name)) return 1000;
  final m = RegExp(r'(\d+(?:[.,]\d+)?)').firstMatch(name);
  if (m != null) {
    final n = double.tryParse(m.group(1)!.replaceAll(',', '.'));
    if (n != null) return n;
  }
  final w = asDouble(variant['weight']);
  if (w > 0) return w;
  return double.infinity;
}

class PriceHint {
  const PriceHint(this.price, this.from);
  final double price;
  final bool from;
}

PriceHint minPrice(Map<String, dynamic> product) {
  final priced = activeVariants(product)
      .map((v) => (v: v, price: resolveVariantPrice(v)))
      .where((x) => x.price > 0)
      .toList();
  if (priced.isNotEmpty) {
    priced.sort((a, b) {
      final s = sizeSortKey(a.v).compareTo(sizeSortKey(b.v));
      return s != 0 ? s : a.price.compareTo(b.price);
    });
    final distinct = priced.map((e) => e.price).toSet();
    return PriceHint(priced.first.price, distinct.length > 1);
  }
  final base = asDouble(product['effective_price'] ?? product['price']);
  if (base > 0) return PriceHint(base, false);
  return PriceHint(priceFromLabel(product['display_name']?.toString() ?? product['name']?.toString()) ?? 0, false);
}

Map<String, dynamic>? defaultVariant(Map<String, dynamic> product) {
  final list = activeVariants(product);
  if (list.isEmpty) return null;
  return list.firstWhere((v) => v['is_default'] == true, orElse: () => list.first);
}

double unitPrice(Map<String, dynamic> product, Map<String, dynamic>? variant) {
  if (variant != null) return resolveVariantPrice(variant);
  final base = asDouble(product['effective_price'] ?? product['price']);
  if (base > 0) return base;
  return minPrice(product).price;
}

List<String> productGallery(Map<String, dynamic> product) {
  final gallery = product['gallery'];
  if (gallery is List && gallery.isNotEmpty) {
    return gallery.map(mediaUrlSafe).where((s) => s.isNotEmpty).toList();
  }
  final first = productImage(product);
  return first.isEmpty ? [] : [first];
}

String productImage(Map<String, dynamic> product) {
  final gallery = product['gallery'];
  if (gallery is List && gallery.isNotEmpty) return mediaUrlSafe(gallery.first);
  final images = product['images'];
  if (images is List && images.isNotEmpty && images.first is Map) {
    return mediaUrlSafe((images.first as Map)['image']);
  }
  return mediaUrlSafe(product['iiko_image_url']);
}

String mediaUrlSafe(dynamic url) => mediaUrl(url?.toString());
