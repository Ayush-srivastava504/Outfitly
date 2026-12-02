import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:outfitly/data/store_import/store_import_service.dart';
import 'package:outfitly/data/store_import/stores.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('outfitly_import'));
  tearDown(() => dir.deleteSync(recursive: true));

  final myntra = kBundledStores.firstWhere((s) => s.id == 'myntra');
  const page = '<html><head><meta property="og:title" content="Navy Shirt | Myntra"><meta property="og:image" content="/img/a.jpg"></head></html>';

  test('follows a short-link redirect, reads the page and downloads the photo', () async {
    final seen = <String>[];
    final client = MockClient((req) async {
      seen.add(req.url.toString());
      expect(req.headers['User-Agent'], contains('Mobile'));
      if (req.url.host == 'myntr.it') return http.Response('', 301, headers: {'location': 'https://www.myntra.com/shirt/1'});
      if (req.url.path == '/shirt/1') return http.Response(page, 200, headers: {'content-type': 'text/html'});
      if (req.url.path == '/img/a.jpg') return http.Response.bytes(List.filled(4096, 7), 200, headers: {'content-type': 'image/jpeg'});
      return http.Response('nope', 404);
    });
    final svc = StoreImportService(tempDir: dir.path, client: client);
    final r = await svc.importLink(Uri.parse('https://myntr.it/abc'), myntra);
    expect(r.url.toString(), 'https://www.myntra.com/shirt/1');
    expect(r.info.title, 'Navy Shirt');
    expect(File(r.imagePath).lengthSync(), 4096);
    expect(seen.last, 'https://www.myntra.com/img/a.jpg');
  });

  test('typed failures: blocked, not a product, no image, offline', () async {
    Future<ImportFailure?> failureOf(MockClient c) async {
      try {
        await StoreImportService(tempDir: dir.path, client: c).importLink(Uri.parse('https://www.myntra.com/x'), myntra);
      } on ImportException catch (e) {
        return e.reason;
      }
      return null;
    }

    expect(await failureOf(MockClient((_) async => http.Response('', 403))), ImportFailure.blocked);
    expect(await failureOf(MockClient((_) async => http.Response('<html></html>', 200))), ImportFailure.notProduct);
    expect(await failureOf(MockClient((_) async => http.Response('<html><head><title>Shirt</title></head></html>', 200))), ImportFailure.noImage);
    expect(await failureOf(MockClient((_) async => throw const SocketException('down'))), ImportFailure.offline);
  });
}
