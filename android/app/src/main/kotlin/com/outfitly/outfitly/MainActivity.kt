package com.outfitly.outfitly

import android.content.Intent
import android.os.Bundle
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Receives product links shared from store apps (Share → Outfitly) and hands them to Dart. */
class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var pendingText: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        publishShareShortcut()
    }

    /** Puts "Outfitly · Add to wardrobe" in the share sheet's Direct Share row. Never fatal. */
    private fun publishShareShortcut() {
        try {
            val shortcut = ShortcutInfoCompat.Builder(this, "add_to_wardrobe")
                .setShortLabel("Add to wardrobe")
                .setLongLabel("Add to Outfitly wardrobe")
                .setIcon(IconCompat.createWithResource(this, R.mipmap.ic_launcher))
                .setIntent(Intent(Intent.ACTION_MAIN, null, this, MainActivity::class.java))
                .setCategories(setOf("com.outfitly.outfitly.category.PRODUCT_LINK"))
                .setLongLived(true)
                .build()
            ShortcutManagerCompat.pushDynamicShortcut(this, shortcut)
        } catch (_: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        pendingText = sharedText(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "outfitly/share").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeInitialText" -> {
                        result.success(pendingText)
                        pendingText = null
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val text = sharedText(intent) ?: return
        channel?.invokeMethod("sharedText", text) ?: run { pendingText = text }
    }

    private fun sharedText(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND || intent.type?.startsWith("text/") != true) return null
        val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
        return listOfNotNull(intent.getStringExtra(Intent.EXTRA_SUBJECT), text).joinToString("\n")
    }
}
