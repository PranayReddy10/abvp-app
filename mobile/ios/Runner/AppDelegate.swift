import Flutter
import GoogleMobileAds
import UIKit
import google_mobile_ads

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    // Full-screen AdMob ads between reels (factoryId "reelFullScreen" in lib/ads.dart).
    FLTGoogleMobileAdsPlugin.registerNativeAdFactory(
      engineBridge.pluginRegistry, factoryId: "reelFullScreen", nativeAdFactory: ReelAdFactory())
  }
}

/// A full-screen AdMob ad between reels: the ad's video or picture fills the screen, with the
/// advertiser, text and button below it (like a reel).
class ReelAdFactory: NSObject, FLTNativeAdFactory {
  func createNativeAd(_ nativeAd: NativeAd, customOptions: [AnyHashable: Any]? = nil)
    -> NativeAdView?
  {
    let root = NativeAdView()
    root.backgroundColor = .black

    let media = MediaView()
    media.contentMode = .scaleAspectFit
    media.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(media)

    let icon = UIImageView()
    icon.contentMode = .scaleAspectFill
    icon.layer.cornerRadius = 10
    icon.clipsToBounds = true
    icon.backgroundColor = .white

    let headline = UILabel()
    headline.textColor = .white
    headline.font = .boldSystemFont(ofSize: 16)

    let badge = UILabel()
    badge.text = " Ad "
    badge.font = .boldSystemFont(ofSize: 11)
    badge.textColor = .black
    badge.backgroundColor = UIColor(red: 1, green: 0.76, blue: 0.03, alpha: 1)
    badge.layer.cornerRadius = 4
    badge.clipsToBounds = true

    let advertiser = UILabel()
    advertiser.textColor = UIColor(white: 1, alpha: 0.82)
    advertiser.font = .systemFont(ofSize: 13)

    let badgeRow = UIStackView(arrangedSubviews: [badge, advertiser])
    badgeRow.spacing = 8
    badgeRow.alignment = .center

    let names = UIStackView(arrangedSubviews: [headline, badgeRow])
    names.axis = .vertical
    names.spacing = 3

    let row = UIStackView(arrangedSubviews: [icon, names])
    row.spacing = 10
    row.alignment = .center

    let body = UILabel()
    body.textColor = .white
    body.font = .systemFont(ofSize: 14)
    body.numberOfLines = 3

    let cta = UIButton(type: .system)
    cta.backgroundColor = UIColor(red: 0.91, green: 0.40, blue: 0.05, alpha: 1)
    cta.setTitleColor(.white, for: .normal)
    cta.titleLabel?.font = .boldSystemFont(ofSize: 15)
    cta.layer.cornerRadius = 12
    // The ad SDK handles the tap.
    cta.isUserInteractionEnabled = false

    let panel = UIStackView(arrangedSubviews: [row, body, cta])
    panel.axis = .vertical
    panel.spacing = 12
    panel.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(panel)

    NSLayoutConstraint.activate([
      // The media fills the screen above the text; nothing covers it (AdMob rules).
      media.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 56),
      media.bottomAnchor.constraint(equalTo: panel.topAnchor, constant: -16),
      media.leadingAnchor.constraint(equalTo: root.leadingAnchor),
      media.trailingAnchor.constraint(equalTo: root.trailingAnchor),
      panel.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
      panel.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
      panel.bottomAnchor.constraint(equalTo: root.safeAreaLayoutGuide.bottomAnchor, constant: -24),
      icon.widthAnchor.constraint(equalToConstant: 42),
      icon.heightAnchor.constraint(equalToConstant: 42),
      cta.heightAnchor.constraint(equalToConstant: 48),
    ])

    headline.text = nativeAd.headline
    body.text = nativeAd.body
    body.isHidden = (nativeAd.body ?? "").isEmpty
    advertiser.text = nativeAd.advertiser ?? nativeAd.store
    cta.setTitle(nativeAd.callToAction ?? "Learn more", for: .normal)
    cta.isHidden = (nativeAd.callToAction ?? "").isEmpty
    icon.image = nativeAd.icon?.image
    icon.isHidden = nativeAd.icon == nil
    media.mediaContent = nativeAd.mediaContent

    root.mediaView = media
    root.headlineView = headline
    root.bodyView = body
    root.advertiserView = advertiser
    root.callToActionView = cta
    root.iconView = icon
    root.nativeAd = nativeAd
    return root
  }
}
