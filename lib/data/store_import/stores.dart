import 'package:flutter/painting.dart';

import '../community/community_api.dart';

/// A store the user can import from. Shown as a coloured monogram tile (no third-party logos bundled).
class StoreInfo {
  const StoreInfo({required this.id, required this.name, required this.domains, this.url, required this.color, this.sortOrder = 100, this.parseRules});
  final String id;
  final String name;
  final List<String> domains;
  final String? url;
  final Color color;
  final int sortOrder;

  /// Optional CSS selectors from the server, e.g. {"title": "h1.pdp-title", "image": "img.main"}.
  final Map<String, dynamic>? parseRules;

  bool get isOther => id == 'other';

  String get initials {
    final words = name.replaceAll('&', ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.length >= 2) return (words[0][0] + words[1][0]).toUpperCase();
    return name.length >= 2 ? name.substring(0, 2).toUpperCase() : name.toUpperCase();
  }

  bool matches(Uri uri) {
    final host = uri.host.toLowerCase();
    return domains.any((d) => host == d || host.endsWith('.$d'));
  }

  factory StoreInfo.fromRow(StoreRow r) => StoreInfo(
    id: r.id,
    name: r.name,
    domains: r.domains,
    url: r.url,
    color: _parseColor(r.color) ?? const Color(0xFF6E665E),
    sortOrder: r.sortOrder,
    parseRules: r.parseRules,
  );
}

Color? _parseColor(String? hex) {
  if (hex == null) return null;
  final h = hex.replaceAll('#', '');
  final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
  return v == null ? null : Color(v);
}

/// Bundled list so the picker works offline and before the server list loads. The server `stores`
/// table can add stores or rules without an app update.
const kBundledStores = <StoreInfo>[
  StoreInfo(id: 'myntra', name: 'Myntra', domains: ['myntra.com'], url: 'https://www.myntra.com', color: Color(0xFFE8336B), sortOrder: 10),
  StoreInfo(id: 'ajio', name: 'Ajio', domains: ['ajio.com'], url: 'https://www.ajio.com', color: Color(0xFF2C4152), sortOrder: 20),
  StoreInfo(id: 'amazon', name: 'Amazon', domains: ['amazon.in', 'amazon.com', 'amzn.in', 'amzn.to', 'amazon.co.uk'], url: 'https://www.amazon.in', color: Color(0xFF232F3E), sortOrder: 30),
  StoreInfo(id: 'flipkart', name: 'Flipkart', domains: ['flipkart.com', 'fkrt.it', 'dl.flipkart.com'], url: 'https://www.flipkart.com', color: Color(0xFF2874F0), sortOrder: 40),
  StoreInfo(id: 'hm', name: 'H&M', domains: ['hm.com', 'www2.hm.com'], url: 'https://www2.hm.com', color: Color(0xFFCC071E), sortOrder: 50),
  StoreInfo(id: 'zara', name: 'Zara', domains: ['zara.com'], url: 'https://www.zara.com', color: Color(0xFF111111), sortOrder: 60),
  StoreInfo(id: 'uniqlo', name: 'Uniqlo', domains: ['uniqlo.com'], url: 'https://www.uniqlo.com', color: Color(0xFFE60012), sortOrder: 70),
  StoreInfo(id: 'nykaa', name: 'Nykaa Fashion', domains: ['nykaafashion.com', 'nykaa.com'], url: 'https://www.nykaafashion.com', color: Color(0xFFE80071), sortOrder: 80),
  StoreInfo(id: 'other', name: 'Other', domains: [], color: Color(0xFF8A7F74), sortOrder: 1000),
];

/// Server rows override bundled ones with the same id; "Other" always stays last.
List<StoreInfo> mergeStores(List<StoreRow> server) {
  final byId = {for (final s in kBundledStores) s.id: s};
  for (final r in server) {
    byId[r.id] = StoreInfo.fromRow(r);
  }
  final list = byId.values.toList()..sort((a, b) => a.isOther ? 1 : (b.isOther ? -1 : a.sortOrder.compareTo(b.sortOrder)));
  return list;
}

StoreInfo? storeForUri(List<StoreInfo> stores, Uri uri) {
  for (final s in stores) {
    if (!s.isOther && s.matches(uri)) return s;
  }
  return null;
}

/// Pulls every http(s) link out of pasted/shared text (share sheets often add a product name before the link).
List<Uri> extractLinks(String text) {
  final out = <Uri>[];
  for (final m in RegExp(r'https?://[^\s<>"]+', caseSensitive: false).allMatches(text)) {
    final raw = m.group(0)!.replaceAll(RegExp(r'[).,;!]+$'), '');
    final u = Uri.tryParse(raw);
    if (u != null && u.host.isNotEmpty && !out.contains(u)) out.add(u);
  }
  return out;
}
