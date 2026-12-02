import 'package:flutter_test/flutter_test.dart';
import 'package:outfitly/features/store_import/store_import_screens.dart';

void main() {
  test('name from shared text drops links and store boilerplate', () {
    final n = guessNameFromLink(Uri.parse('https://www.ajio.com/x/p/1'), 'Check out this Netplay Slim Fit Shirt on AJIO! https://www.ajio.com/x/p/1');
    expect(n, 'Netplay Slim Fit Shirt');
  });

  test('falls back to the URL slug', () {
    expect(guessNameFromLink(Uri.parse('https://www.ajio.com/netplay-men-slim-fit-shirt/p/469581234_navy'), null), 'Netplay men slim fit shirt');
    expect(guessNameFromLink(Uri.parse('https://amzn.in/d/abc'), 'https://amzn.in/d/abc'), isNull);
  });
}
