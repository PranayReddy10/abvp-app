package com.abvp.connect

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.pm.PackageManager
import android.os.Bundle
import android.content.pm.Signature
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Push notifications from the server use this channel: high importance, so they pop up.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(NotificationManager::class.java)
            if (nm != null && nm.getNotificationChannel("abvp_default") == null) {
                val ch = NotificationChannel("abvp_default", "ABVP Connect alerts", NotificationManager.IMPORTANCE_HIGH)
                ch.description = "Announcements, team chat, help desk replies and conference updates"
                nm.createNotificationChannel(ch)
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Full-screen AdMob ads between reels (factoryId "reelFullScreen" in lib/ads.dart).
        GoogleMobileAdsPlugin.registerNativeAdFactory(flutterEngine, "reelFullScreen", ReelAdFactory(this))
        // The SHA-1 of the key that signed this installed copy: Google sign-in only works when
        // this exact value is registered as an Android OAuth client in Google Cloud.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "abvp/app").setMethodCallHandler { call, result ->
            if (call.method == "signingSha1") {
                try {
                    result.success(signingSha1s())
                } catch (e: Exception) {
                    result.error("UNAVAILABLE", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        GoogleMobileAdsPlugin.unregisterNativeAdFactory(flutterEngine, "reelFullScreen")
        super.cleanUpFlutterEngine(flutterEngine)
    }

    @Suppress("DEPRECATION")
    private fun signingSha1s(): List<String> {
        val pm = packageManager
        val signatures: Array<Signature> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val info = pm.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
            val s = info.signingInfo
            when {
                s == null -> emptyArray<Signature>()
                s.hasMultipleSigners() -> s.apkContentsSigners ?: emptyArray<Signature>()
                else -> s.signingCertificateHistory ?: emptyArray<Signature>()
            }
        } else {
            pm.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures ?: emptyArray<Signature>()
        }
        return signatures.map { sig ->
            MessageDigest.getInstance("SHA-1").digest(sig.toByteArray()).joinToString(":") { "%02X".format(it) }
        }.distinct()
    }
}
