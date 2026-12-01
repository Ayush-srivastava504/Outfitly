import 'package:flutter_test/flutter_test.dart';
import 'package:outfitly/data/store_import/product_parser.dart';
import 'package:outfitly/data/store_import/stores.dart';
import 'package:outfitly/domain/wardrobe_enums.dart';

void main() {
  const parser = ProductParser();

  test('JSON-LD Product (inside @graph) wins over meta tags', () {
    const html = '''
<html><head>
<title>Ignored | Myntra</title>
<meta property="og:title" content="OG title">
<script type="application/ld+json">{"@context":"https://schema.org","@graph":[{"@type":"BreadcrumbList"},
 {"@type":"Product","name":"Men Slim Fit Navy Casual Shirt","brand":{"@type":"Brand","name":"Roadster"},
  "image":["/img/shirt.jpg","/img/2.jpg"],"color":"Navy",
  "offers":{"@type":"Offer","price":"1299.00","priceCurrency":"INR"}}]}</script>
</head></html>''';
    final p = parser.parse(html, Uri.parse('https://www.myntra.com/shirts/roadster/123/buy'));
    expect(p.title, 'Men Slim Fit Navy Casual Shirt');
    expect(p.brand, 'Roadster');
    expect(p.imageUrl, 'https://www.myntra.com/img/shirt.jpg');
    expect(p.price, 1299);
    expect(p.currency, 'INR');
    expect(p.colorName, 'Navy');
    expect(p.category, ClothingCategory.tops);
    expect(p.subcategory, 'Shirt');
  });

  test('falls back to Open Graph and cleans shop suffixes from titles', () {
    const html = '''
<html><head>
<meta property="og:title" content="Buy Black Leather Chelsea Boots Online | Zara India">
<meta property="og:image" content="https://static.zara.net/boots.jpg?w=800&amp;q=80">
<meta property="product:price:amount" content="7,990">
<meta property="product:price:currency" content="inr">
<script type="application/ld+json">{ not valid json </script>
</head></html>''';
    final p = parser.parse(html, Uri.parse('https://www.zara.com/in/en/boots-p123.html'));
    expect(p.title, 'Black Leather Chelsea Boots');
    expect(p.imageUrl, 'https://static.zara.net/boots.jpg?w=800&q=80');
    expect(p.price, 7990);
    expect(p.currency, 'INR');
    expect(p.category, ClothingCategory.shoes);
  });

  test('store parse rules are used when there is no structured data', () {
    const html = '<html><body><h1 class="pdp-title">Floral Midi Dress</h1><img class="main" src="/p/dress.webp"></body></html>';
    final p = parser.parse(html, Uri.parse('https://shop.example/dress'), rules: {'title': 'h1.pdp-title', 'image': 'img.main'});
    expect(p.title, 'Floral Midi Dress');
    expect(p.imageUrl, 'https://shop.example/p/dress.webp');
    expect(p.category, ClothingCategory.dresses);
    expect(p.subcategory, 'Midi dress');
  });

  test('a page without product data has no image', () {
    final p = parser.parse('<html><head><title>Home</title></head></html>', Uri.parse('https://example.com'));
    expect(p.hasImage, isFalse);
  });

  test('category guesses avoid partial-word matches', () {
    expect(guessCategory('Slim fit jeans')?.$1, ClothingCategory.bottoms);
    expect(guessCategory('Graphic T-Shirt')?.$2, 'T-shirt');
    expect(guessCategory('Leather belt')?.$1, ClothingCategory.accessories);
    expect(guessCategory('Stopwatch gift'), isNull, reason: '"watch" inside another word');
    expect(guessCategory('Sneakers for men')?.$1, ClothingCategory.shoes);
  });

  test('extracts links from shared text and detects the store', () {
    const shared = 'Check out this Roadster Shirt on Myntra! https://www.myntra.com/shirts/123?utm=app, and https://amzn.in/d/abc.';
    final links = extractLinks(shared);
    expect(links.map((u) => u.toString()), ['https://www.myntra.com/shirts/123?utm=app', 'https://amzn.in/d/abc']);
    final stores = mergeStores(const []);
    expect(storeForUri(stores, links[0])!.id, 'myntra');
    expect(storeForUri(stores, links[1])!.id, 'amazon');
    expect(storeForUri(stores, Uri.parse('https://notmyntra.com/x')), isNull);
    expect(stores.last.isOther, isTrue);
  });

  test('Amazon-style page without og:image: main image, inline price, rupees', () {
    const html = """
<html><head><title>Buy JVX Men Bomber Jacket : Amazon.in: Fashion</title></head><body>
<span id="productTitle"> JVX Men Bomber Jacket </span>
<img alt="JVX jacket" src="https://m.media-amazon.com/images/I/71vO._AC_UY1100_.jpg" data-fling-refmarker="detail_main_image_block">
<script>var x = {"priceAmount":499.00,"currencySymbol":"₹"};</script>
</body></html>""";
    final p = parser.parse(html, Uri.parse('https://www.amazon.in/dp/B0DH3FQFW1'));
    expect(p.imageUrl, 'https://m.media-amazon.com/images/I/71vO._AC_UY1100_.jpg');
    expect(p.price, 499);
    expect(p.currency, 'INR');
    expect(p.title, 'JVX Men Bomber Jacket');
    expect(p.category, ClothingCategory.outerwear);
  });

  test('inline "hiRes" JSON is used when there is no image tag', () {
    const html = '<html><body><h1>Linen shirt</h1><script>{"hiRes":"https://cdn.shop/x.jpg","thumb":"t.jpg"}</script></body></html>';
    expect(parser.parse(html, Uri.parse('https://shop.example/p/1')).imageUrl, 'https://cdn.shop/x.jpg');
  });
}
