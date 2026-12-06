import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';

/// Shared web view behaviour for the main page and pop-up windows.
class WebSupport {
  WebSupport._();

  static String? _userAgent;

  /// Set by the store page: loads a store URL in the main web view.
  static void Function(Uri url)? openInMain;

  static bool isStore(Uri uri) =>
      (uri.scheme == 'http' || uri.scheme == 'https') &&
      AppConfig.isStoreHost(uri.host.toLowerCase());

  /// The system web view's user agent without the "; wv" marker.
  ///
  /// Salla's storefront treats a page with "wv" in the user agent as Salla's
  /// own native app and hands "log in" to a native screen that does not exist
  /// here, so the login button did nothing. Without the marker the store uses
  /// its normal mobile-browser login (accounts.salla.com in a pop-up window).
  static Future<String?> userAgent() async {
    if (_userAgent != null) return _userAgent;
    try {
      var ua = await InAppWebViewController.getDefaultUserAgent();
      ua = ua
          .replaceAll(RegExp(r';\s*wv\)'), ')')
          .replaceAll(RegExp(r'\bVersion/\d+(\.\d+)*\s+'), '');
      // iOS WKWebView: add the Safari token browsers send.
      if (ua.contains('iPhone') || ua.contains('iPad')) {
        if (!ua.contains('Safari')) ua = '$ua Safari/604.1';
      }
      _userAgent = ua;
    } catch (_) {}
    return _userAgent;
  }

  static Future<void> launchExternal(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  /// True if [uri] must leave the app (WhatsApp, social apps, tel:, mailto:, ...).
  static bool isExternal(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (const ['about', 'data', 'javascript', 'blob', 'file'].contains(scheme)) {
      return false;
    }
    if (scheme != 'http' && scheme != 'https') return true;
    return AppConfig.isExternalHost(uri.host.toLowerCase());
  }

  /// Handles `window.open()` / `target="_blank"` from any web view.
  /// External links go to their app; anything else (the Salla login window,
  /// payment windows) opens as an in-app pop-up that keeps `window.opener`,
  /// so it can report back to the store page.
  static Future<bool?> onCreateWindow(BuildContext context,
      InAppWebViewController controller, CreateWindowAction action) async {
    final url = action.request.url;
    if (url != null && url.toString().isNotEmpty && isExternal(url)) {
      await launchExternal(url);
      return false;
    }
    // A store page in a new tab: just show it in the main view.
    if (url != null && isStore(url) && openInMain != null) {
      openInMain!(url);
      return false;
    }
    if (!context.mounted) return false;
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => PopupPage(windowId: action.windowId, initialUrl: url),
    ));
    return true;
  }

  static InAppWebViewSettings settings(String? userAgent) => InAppWebViewSettings(
        userAgent: userAgent ?? '',
        javaScriptEnabled: true,
        domStorageEnabled: true,
        databaseEnabled: true,
        cacheEnabled: true,
        useShouldOverrideUrlLoading: true,
        supportMultipleWindows: true,
        javaScriptCanOpenWindowsAutomatically: true,
        mediaPlaybackRequiresUserGesture: false,
        allowsInlineMediaPlayback: true,
        thirdPartyCookiesEnabled: true,
        sharedCookiesEnabled: true,
        applePayAPIEnabled: true,
        isTextInteractionEnabled: true,
      );
}

/// A window opened by the store (for example the Salla login page).
class PopupPage extends StatefulWidget {
  final int windowId;
  final WebUri? initialUrl;
  const PopupPage({super.key, required this.windowId, this.initialUrl});

  @override
  State<PopupPage> createState() => _PopupPageState();
}

class _PopupPageState extends State<PopupPage> {
  InAppWebViewController? _web;
  String _title = '';
  double _progress = 0;
  bool _closed = false;
  bool _loadedSomething = false;

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).maybePop();
  }

  Future<NavigationActionPolicy?> _shouldOverride(
      InAppWebViewController c, NavigationAction action) async {
    final uri = action.request.url;
    if (uri == null) return NavigationActionPolicy.ALLOW;
    // The window went to a store page (e.g. after logging in): continue there
    // in the main view, which shares the same cookies.
    if (action.isForMainFrame && WebSupport.isStore(uri) && WebSupport.openInMain != null) {
      WebSupport.openInMain!(uri);
      _close();
      return NavigationActionPolicy.CANCEL;
    }
    if (!WebSupport.isExternal(uri)) return NavigationActionPolicy.ALLOW;
    await WebSupport.launchExternal(uri);
    // A window opened only to reach WhatsApp etc.: nothing left to show.
    if (!_loadedSomething) _close();
    return NavigationActionPolicy.CANCEL;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final web = _web;
        if (web != null && await web.canGoBack()) {
          await web.goBack();
        } else {
          _closed = true;
          if (context.mounted) Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          leading: IconButton(
            icon: const Icon(Icons.close),
            tooltip: 'إغلاق',
            onPressed: () {
              _closed = true;
              Navigator.of(context).pop();
            },
          ),
          title: Text(_title,
              style: const TextStyle(fontSize: 15), overflow: TextOverflow.ellipsis),
          bottom: _progress > 0 && _progress < 1
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(
                      value: _progress, minHeight: 2, color: AppConfig.brand),
                )
              : null,
        ),
        body: FutureBuilder<String?>(
          future: WebSupport.userAgent(),
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox.shrink();
            }
            return InAppWebView(
              windowId: widget.windowId,
              initialSettings: WebSupport.settings(snap.data),
              onWebViewCreated: (c) => _web = c,
              shouldOverrideUrlLoading: _shouldOverride,
              onCreateWindow: (c, a) => WebSupport.onCreateWindow(context, c, a),
              onCloseWindow: (c) => _close(),
              onLoadStart: (c, url) {
                if (url != null && url.scheme.startsWith('http')) {
                  _loadedSomething = true;
                  setState(() => _title = url.host);
                }
              },
              onTitleChanged: (c, t) {
                if (t != null && t.isNotEmpty) setState(() => _title = t);
              },
              onProgressChanged: (c, p) => setState(() => _progress = p / 100),
            );
          },
        ),
      ),
    );
  }
}
