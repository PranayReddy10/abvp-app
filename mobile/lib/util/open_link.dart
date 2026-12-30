import 'package:url_launcher/url_launcher.dart';

/// Opens a web link the way big apps do: in the app that owns it first (Instagram, Facebook,
/// YouTube, WhatsApp, Maps…), and only if no such app is installed, in a browser view inside
/// ABVP Connect, so the person can come straight back.
Future<bool> openLink(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalNonBrowserApplication)) {
      return true;
    }
  } catch (_) {
    // No app for this link: fall through to the in-app browser.
  }
  try {
    if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return true;
  } catch (_) {}
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}

/// Opens a page in the browser view inside ABVP Connect (Chrome tab on Android, Safari view on
/// iPhone), never in another app: used for Kwikpic, so the selfie and photos stay in our app.
Future<bool> openInAppBrowser(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.scheme != 'https') return false;
  try {
    if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) return true;
  } catch (_) {}
  return launchUrl(uri, mode: LaunchMode.externalApplication);
}
