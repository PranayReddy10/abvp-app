package com.abvp.connect

import android.content.Context
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.text.TextUtils
import android.util.TypedValue
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.google.android.gms.ads.nativead.MediaView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdView
import io.flutter.plugins.googlemobileads.GoogleMobileAdsPlugin.NativeAdFactory

/**
 * A full-screen AdMob ad between reels: the ad's video or picture fills the screen, with the
 * advertiser, text and button below it (like a reel). Used by the Dart side as
 * factoryId "reelFullScreen".
 */
class ReelAdFactory(private val context: Context) : NativeAdFactory {
    private fun dp(v: Int): Int =
        TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, v.toFloat(), context.resources.displayMetrics).toInt()

    override fun createNativeAd(nativeAd: NativeAd, customOptions: MutableMap<String, Any>?): NativeAdView {
        val root = NativeAdView(context)
        root.setBackgroundColor(Color.BLACK)

        // The media fills the screen above the text; nothing covers it (AdMob rules).
        val column = LinearLayout(context)
        column.orientation = LinearLayout.VERTICAL
        column.setPadding(0, dp(80), 0, dp(32))
        root.addView(column, FrameLayout.LayoutParams(FrameLayout.LayoutParams.MATCH_PARENT, FrameLayout.LayoutParams.MATCH_PARENT))

        val media = MediaView(context)
        media.setImageScaleType(ImageView.ScaleType.FIT_CENTER)
        column.addView(media, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1f))

        val panel = LinearLayout(context)
        panel.orientation = LinearLayout.VERTICAL
        panel.setPadding(dp(16), dp(16), dp(16), 0)

        val row = LinearLayout(context)
        row.orientation = LinearLayout.HORIZONTAL
        row.gravity = Gravity.CENTER_VERTICAL

        val icon = ImageView(context)
        icon.scaleType = ImageView.ScaleType.CENTER_CROP
        icon.background = GradientDrawable().apply { cornerRadius = dp(10).toFloat(); setColor(Color.WHITE) }
        icon.clipToOutline = true
        row.addView(icon, LinearLayout.LayoutParams(dp(42), dp(42)).apply { marginEnd = dp(10) })

        val names = LinearLayout(context)
        names.orientation = LinearLayout.VERTICAL
        val headline = TextView(context).apply {
            setTextColor(Color.WHITE)
            textSize = 16f
            setTypeface(typeface, Typeface.BOLD)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        names.addView(headline)

        val badgeRow = LinearLayout(context)
        badgeRow.orientation = LinearLayout.HORIZONTAL
        badgeRow.gravity = Gravity.CENTER_VERTICAL
        val badge = TextView(context).apply {
            text = "Ad"
            setTextColor(Color.BLACK)
            textSize = 11f
            setTypeface(typeface, Typeface.BOLD)
            setPadding(dp(6), dp(1), dp(6), dp(1))
            background = GradientDrawable().apply { cornerRadius = dp(4).toFloat(); setColor(Color.parseColor("#FFC107")) }
        }
        badgeRow.addView(badge)
        val advertiser = TextView(context).apply {
            setTextColor(Color.argb(210, 255, 255, 255))
            textSize = 13f
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
        }
        badgeRow.addView(advertiser, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { marginStart = dp(8) })
        names.addView(badgeRow, LinearLayout.LayoutParams(LinearLayout.LayoutParams.WRAP_CONTENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(3) })
        row.addView(names, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f))
        panel.addView(row)

        val body = TextView(context).apply {
            setTextColor(Color.WHITE)
            textSize = 14f
            maxLines = 3
            ellipsize = TextUtils.TruncateAt.END
        }
        panel.addView(body, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(10) })

        val cta = Button(context).apply {
            setTextColor(Color.WHITE)
            textSize = 15f
            isAllCaps = false
            setTypeface(typeface, Typeface.BOLD)
            background = GradientDrawable().apply { cornerRadius = dp(12).toFloat(); setColor(Color.parseColor("#E8650C")) }
        }
        panel.addView(cta, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, dp(48)).apply { topMargin = dp(12) })

        column.addView(panel, LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, LinearLayout.LayoutParams.WRAP_CONTENT))

        headline.text = nativeAd.headline
        body.text = nativeAd.body ?: ""
        body.visibility = if (nativeAd.body.isNullOrEmpty()) View.GONE else View.VISIBLE
        advertiser.text = nativeAd.advertiser ?: nativeAd.store ?: ""
        cta.text = nativeAd.callToAction ?: "Learn more"
        cta.visibility = if (nativeAd.callToAction.isNullOrEmpty()) View.GONE else View.VISIBLE
        val ic = nativeAd.icon?.drawable
        if (ic != null) icon.setImageDrawable(ic) else icon.visibility = View.GONE

        root.mediaView = media
        root.headlineView = headline
        root.bodyView = body
        root.advertiserView = advertiser
        root.callToActionView = cta
        root.iconView = icon
        root.setNativeAd(nativeAd)
        return root
    }
}
