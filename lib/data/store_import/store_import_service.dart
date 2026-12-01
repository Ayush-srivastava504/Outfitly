import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import 'product_parser.dart';
import 'stores.dart';

enum ImportFailure {
  offline('You seem to be offline. Check your connection and try again.'),
  timeout('The store took too long to answer. Try again.'),
  blocked('This store didn\'t let us read the page. Add a photo instead.'),
  notProduct('This doesn\'t look like a product page. Open the item itself and copy its link.'),
  noImage('We couldn\'t find a product photo on this page. Add a photo instead.'),
  tooLarge('That page is too large to read.');

  const ImportFailure(this.message);
  final String message;
}

class ImportException implements Exception {
  const ImportException(this.reason);
  final ImportFailure reason;
  @override
  String toString() => reason.message;
}

class ImportedProduct {
  const ImportedProduct({required this.url, required this.store, required this.info, required this.imagePath});
  final Uri url;
  final StoreInfo store;
  final ProductInfo info;

  /// Downloaded main image (temporary file); the item form imports it into the wardrobe.
  final String imagePath;
}

/// Reads one public product page the user chose and downloads its main photo. One request per link,
/// no crawling, no cookies, no login.
class StoreImportService {
  StoreImportService({required this.tempDir, http.Client? client, this.parser = const ProductParser()}) : _client = client ?? http.Client();

  final String tempDir;
  final http.Client _client;
  final ProductParser parser;

  static const _ua =
      'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36';
  static const _pageLimit = 3 * 1024 * 1024;
  static const _imageLimit = 6 * 1024 * 1024;
  static const _timeout = Duration(seconds: 12);

  Future<ImportedProduct> importLink(Uri url, StoreInfo store) async {
    final page = await _get(url, accept: 'text/html,application/xhtml+xml', limit: _pageLimit);
    if (page.status == 403 || page.status == 429 || page.status == 503) throw const ImportException(ImportFailure.blocked);
    if (page.status >= 400) throw const ImportException(ImportFailure.notProduct);
    final body = utf8.decode(page.bytes, allowMalformed: true);
    // Short links (amzn.to, fkrt.it…) redirect; parse relative URLs against the final page.
    final info = parser.parse(body, page.finalUrl, rules: store.parseRules);
    if (!info.hasImage) {
      if (info.title == null) throw const ImportException(ImportFailure.notProduct);
      throw const ImportException(ImportFailure.noImage);
    }
    final img = await _get(Uri.parse(info.imageUrl!), accept: 'image/webp,image/jpeg,image/png;q=0.9,image/*;q=0.5', limit: _imageLimit, referer: page.finalUrl);
    if (img.status >= 400 || img.bytes.length < 1024) throw const ImportException(ImportFailure.noImage);
    final dir = Directory(p.join(tempDir, 'imports'))..createSync(recursive: true);
    final file = File(p.join(dir.path, '${const Uuid().v4()}${_ext(img.contentType)}'));
    await file.writeAsBytes(img.bytes, flush: true);
    return ImportedProduct(url: page.finalUrl, store: store, info: info, imagePath: file.path);
  }

  static String _ext(String? type) => switch (type) {
    final t? when t.contains('png') => '.png',
    final t? when t.contains('webp') => '.webp',
    _ => '.jpg',
  };

  Future<({int status, List<int> bytes, Uri finalUrl, String? contentType})> _get(Uri url, {required String accept, required int limit, Uri? referer}) async {
    try {
      var current = url;
      for (var hop = 0; hop < 6; hop++) {
        final req = http.Request('GET', current)
          ..followRedirects = false
          ..headers.addAll({
            'User-Agent': _ua,
            'Accept': accept,
            'Accept-Language': 'en-IN,en;q=0.9',
            'Referer': ?referer?.toString(),
          });
        final res = await _client.send(req).timeout(_timeout);
        if (res.isRedirect || (res.statusCode >= 300 && res.statusCode < 400 && res.headers['location'] != null)) {
          await res.stream.drain<void>();
          current = current.resolve(res.headers['location']!);
          continue;
        }
        final declared = res.contentLength ?? 0;
        if (declared > limit) throw const ImportException(ImportFailure.tooLarge);
        final bytes = <int>[];
        await for (final chunk in res.stream.timeout(_timeout)) {
          bytes.addAll(chunk);
          if (bytes.length > limit) throw const ImportException(ImportFailure.tooLarge);
        }
        return (status: res.statusCode, bytes: bytes, finalUrl: current, contentType: res.headers['content-type']);
      }
      throw const ImportException(ImportFailure.notProduct);
    } on ImportException {
      rethrow;
    } on TimeoutException {
      throw const ImportException(ImportFailure.timeout);
    } on SocketException {
      throw const ImportException(ImportFailure.offline);
    } on http.ClientException {
      throw const ImportException(ImportFailure.offline);
    } on HandshakeException {
      throw const ImportException(ImportFailure.blocked);
    }
  }

  void close() => _client.close();
}
