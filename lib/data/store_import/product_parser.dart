import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../../domain/wardrobe_enums.dart';

/// What we could read from a public product page.
class ProductInfo {
  const ProductInfo({this.title, this.brand, this.imageUrl, this.price, this.currency, this.colorName, this.category, this.subcategory});
  final String? title, brand, imageUrl, currency, colorName, subcategory;
  final double? price;
  final ClothingCategory? category;

  bool get hasImage => imageUrl != null && imageUrl!.isNotEmpty;
}

/// Reads product details in order of reliability: JSON-LD `Product` → Open Graph / meta tags →
/// store-specific CSS selectors → page title. Pure Dart, unit-tested with saved fixture pages.
class ProductParser {
  const ProductParser();

  ProductInfo parse(String body, Uri pageUrl, {Map<String, dynamic>? rules}) {
    final doc = html.parse(body);
    final ld = _jsonLdProduct(doc);
    String? meta(List<String> keys) {
      for (final k in keys) {
        final el = doc.querySelector('meta[property="$k"]') ?? doc.querySelector('meta[name="$k"]') ?? doc.querySelector('meta[itemprop="$k"]');
        final v = el?.attributes['content']?.trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    String? rule(String field, {String attr = 'text'}) {
      final sel = rules?[field];
      if (sel is! String || sel.isEmpty) return null;
      final el = doc.querySelector(sel);
      if (el == null) return null;
      final v = attr == 'text' ? el.text.trim() : (el.attributes['src'] ?? el.attributes['data-src'] ?? el.attributes['content'])?.trim();
      return (v == null || v.isEmpty) ? null : v;
    }

    String? sel(List<String> selectors, {String? attr}) {
      for (final q in selectors) {
        final el = doc.querySelector(q);
        if (el == null) continue;
        final v = attr == null
            ? el.text.trim()
            : (el.attributes[attr] ?? el.attributes['data-old-hires'] ?? el.attributes['data-src'] ?? el.attributes['src'] ?? el.attributes['href'])?.trim();
        if (v != null && v.isNotEmpty && !v.startsWith('data:') && !v.endsWith('.gif')) return v;
      }
      return null;
    }

    String? re(String pattern) => RegExp(pattern).firstMatch(body)?.group(1);

    var title = _str(ld?['name']) ??
        rule('title') ??
        meta(['og:title', 'twitter:title']) ??
        sel(['#productTitle', '#title', 'h1']) ??
        doc.querySelector('title')?.text.trim();
    title = _cleanTitle(title);
    final brand = _brandOf(ld?['brand']) ?? rule('brand') ?? meta(['product:brand', 'og:brand', 'brand']);
    // Pages without og:image (Amazon and others) keep the main photo in a known <img> or in inline JSON.
    final image = _imageOf(ld?['image']) ??
        rule('image', attr: 'src') ??
        meta(['og:image:secure_url', 'og:image', 'twitter:image', 'twitter:image:src', 'image']) ??
        sel(['link[rel="image_src"]'], attr: 'href') ??
        sel([
          'img#landingImage',
          'img[data-fling-refmarker="detail_main_image_block"]',
          'img#main-image',
          '#imgTagWrapperId img',
          '#main-image-container img',
          'img[itemprop="image"]',
        ], attr: 'data-old-hires') ??
        re(r'"hiRes":"(https:[^"]+)"') ??
        re(r'"large":"(https:[^"]+\.(?:jpg|jpeg|png|webp))"');
    final offer = _offer(ld?['offers']);
    final price = offer.$1 ??
        _num(rule('price')) ??
        _num(meta(['product:price:amount', 'og:price:amount', 'price'])) ??
        _num(re(r'"priceAmount":([0-9.]+)')) ??
        _num(sel(['#corePrice_feature_div .a-offscreen', '.priceToPay .a-offscreen', '#priceblock_ourprice']));
    final rupee = body.contains('"currencySymbol":"₹"') || pageUrl.host.endsWith('.in');
    final currency = offer.$2 ?? meta(['product:price:currency', 'og:price:currency', 'priceCurrency']) ?? (price != null && rupee ? 'INR' : null);
    final color = _str(ld?['color']) ?? meta(['product:color']);
    final text = [title, _str(ld?['category']), meta(['product:category']), pageUrl.path.replaceAll(RegExp(r'[-_/]'), ' ')].whereType<String>().join(' ');
    final guess = guessCategory(text);

    return ProductInfo(
      title: title,
      brand: brand,
      imageUrl: image == null ? null : pageUrl.resolve(image.replaceAll('&amp;', '&')).toString(),
      price: price,
      currency: currency?.toUpperCase(),
      colorName: color,
      category: guess?.$1,
      subcategory: guess?.$2,
    );
  }

  static String? _str(Object? v) {
    if (v is String && v.trim().isNotEmpty) return v.trim();
    if (v is List && v.isNotEmpty) return _str(v.first);
    return null;
  }

  static double? _num(Object? v) {
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v.replaceAll(RegExp(r'[^0-9.]'), ''));
    return null;
  }

  static String? _brandOf(Object? v) => v is Map ? _str(v['name']) : _str(v);

  static String? _imageOf(Object? v) {
    if (v is String) return v;
    if (v is List && v.isNotEmpty) return _imageOf(v.first);
    if (v is Map) return _str(v['url']) ?? _str(v['contentUrl']);
    return null;
  }

  static (double?, String?) _offer(Object? v) {
    if (v is List && v.isNotEmpty) return _offer(v.first);
    if (v is Map) {
      final p = _num(v['price'] ?? v['lowPrice'] ?? (v['priceSpecification'] is Map ? (v['priceSpecification'] as Map)['price'] : null));
      return (p, _str(v['priceCurrency']));
    }
    return (null, null);
  }

  /// Finds the first schema.org Product in any JSON-LD block (handles @graph and arrays).
  static Map<String, dynamic>? _jsonLdProduct(Document doc) {
    for (final s in doc.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        final found = _findProduct(jsonDecode(s.text));
        if (found != null) return found;
      } catch (_) {
        // Malformed JSON-LD is common; ignore that block.
      }
    }
    return null;
  }

  static Map<String, dynamic>? _findProduct(Object? node) {
    if (node is List) {
      for (final n in node) {
        final f = _findProduct(n);
        if (f != null) return f;
      }
    } else if (node is Map<String, dynamic>) {
      final type = node['@type'];
      final isProduct = type == 'Product' || type == 'ProductGroup' || (type is List && (type.contains('Product') || type.contains('ProductGroup')));
      if (isProduct) return node;
      if (node['@graph'] != null) return _findProduct(node['@graph']);
      if (node['mainEntity'] != null) return _findProduct(node['mainEntity']);
    }
    return null;
  }

  /// Drops shop suffixes like " | Myntra" or " - Buy Online at Amazon.in".
  static String? _cleanTitle(String? t) {
    if (t == null) return null;
    var s = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    s = s.replaceAll(RegExp(r'\s*[|–-]\s*(buy|shop)\b.*$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s*[|]\s*[^|]{2,30}$'), '');
    s = s.replaceAll(RegExp(r'^buy\s+', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s+online\s*$', caseSensitive: false), '');
    return s.isEmpty ? null : s;
  }
}

const _keywords = <(String, ClothingCategory, String?)>[
  // Order matters: more specific first.
  ('t-shirt', ClothingCategory.tops, 'T-shirt'),
  ('tshirt', ClothingCategory.tops, 'T-shirt'),
  ('tee', ClothingCategory.tops, 'T-shirt'),
  ('polo', ClothingCategory.tops, 'Polo'),
  ('shirt', ClothingCategory.tops, 'Shirt'),
  ('blouse', ClothingCategory.tops, 'Blouse'),
  ('sweatshirt', ClothingCategory.tops, 'Sweater'),
  ('sweater', ClothingCategory.tops, 'Sweater'),
  ('pullover', ClothingCategory.tops, 'Sweater'),
  ('hoodie', ClothingCategory.tops, 'Hoodie'),
  ('tank', ClothingCategory.tops, 'Tank top'),
  ('kurta', ClothingCategory.tops, null),
  ('top', ClothingCategory.tops, null),
  ('jeans', ClothingCategory.bottoms, 'Jeans'),
  ('denim', ClothingCategory.bottoms, 'Jeans'),
  ('chino', ClothingCategory.bottoms, 'Chinos'),
  ('jogger', ClothingCategory.bottoms, 'Joggers'),
  ('legging', ClothingCategory.bottoms, 'Leggings'),
  ('shorts', ClothingCategory.bottoms, 'Shorts'),
  ('skirt', ClothingCategory.bottoms, 'Skirt'),
  ('trouser', ClothingCategory.bottoms, 'Trousers'),
  ('pants', ClothingCategory.bottoms, 'Trousers'),
  ('jumpsuit', ClothingCategory.dresses, 'Jumpsuit'),
  ('maxi', ClothingCategory.dresses, 'Maxi dress'),
  ('midi', ClothingCategory.dresses, 'Midi dress'),
  ('gown', ClothingCategory.dresses, 'Evening dress'),
  ('dress', ClothingCategory.dresses, 'Casual dress'),
  ('blazer', ClothingCategory.outerwear, 'Blazer'),
  ('puffer', ClothingCategory.outerwear, 'Puffer'),
  ('raincoat', ClothingCategory.outerwear, 'Raincoat'),
  ('cardigan', ClothingCategory.outerwear, 'Cardigan'),
  ('coat', ClothingCategory.outerwear, 'Coat'),
  ('jacket', ClothingCategory.outerwear, 'Jacket'),
  ('sneaker', ClothingCategory.shoes, 'Sneakers'),
  ('trainer', ClothingCategory.shoes, 'Sneakers'),
  ('boot', ClothingCategory.shoes, 'Boots'),
  ('loafer', ClothingCategory.shoes, 'Loafers'),
  ('sandal', ClothingCategory.shoes, 'Sandals'),
  ('heel', ClothingCategory.shoes, 'Heels'),
  ('shoe', ClothingCategory.shoes, null),
  ('backpack', ClothingCategory.bags, 'Backpack'),
  ('tote', ClothingCategory.bags, 'Tote'),
  ('handbag', ClothingCategory.bags, 'Handbag'),
  ('crossbody', ClothingCategory.bags, 'Crossbody'),
  ('sling', ClothingCategory.bags, 'Crossbody'),
  ('clutch', ClothingCategory.bags, 'Clutch'),
  ('bag', ClothingCategory.bags, null),
  ('watch', ClothingCategory.accessories, 'Watch'),
  ('belt', ClothingCategory.accessories, 'Belt'),
  ('scarf', ClothingCategory.accessories, 'Scarf'),
  ('cap', ClothingCategory.accessories, 'Hat'),
  ('hat', ClothingCategory.accessories, 'Hat'),
  ('sunglass', ClothingCategory.accessories, 'Sunglasses'),
  ('tie', ClothingCategory.accessories, 'Tie'),
  ('necklace', ClothingCategory.accessories, 'Jewellery'),
  ('earring', ClothingCategory.accessories, 'Jewellery'),
  ('bracelet', ClothingCategory.accessories, 'Jewellery'),
];

/// Best-effort category from words in the title/URL. Returns null when unsure.
(ClothingCategory, String?)? guessCategory(String text) {
  final t = ' ${text.toLowerCase()} ';
  for (final (word, cat, sub) in _keywords) {
    if (RegExp('(^|[^a-z])${RegExp.escape(word)}(e?s)?([^a-z]|\$)').hasMatch(t)) return (cat, sub);
  }
  return null;
}
