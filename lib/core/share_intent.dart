import 'package:flutter/services.dart';

/// Product links shared into Outfitly (Android Share → Outfitly). See MainActivity.kt.
class ShareIntent {
  static const _channel = MethodChannel('outfitly/share');

  /// Calls [onText] for the link that launched the app and for every later share.
  static Future<void> listen(void Function(String text) onText) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharedText' && call.arguments is String) onText(call.arguments as String);
    });
    try {
      final first = await _channel.invokeMethod<String>('takeInitialText');
      if (first != null && first.isNotEmpty) onText(first);
    } on MissingPluginException {
      // Tests / non-Android.
    } on PlatformException {
      // Ignore.
    }
  }
}
