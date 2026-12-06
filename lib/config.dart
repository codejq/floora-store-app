import 'package:flutter/material.dart';

/// Everything store-specific lives here, so the app can be pointed at another
/// store by editing this one file.
class AppConfig {
  static const appName = 'فلورا';
  static const host = 'floorastore.com';
  static const homeUrl = 'https://floorastore.com/';

  static const brand = Color(0xFF20A898); // teal from the logo
  static const accent = Color(0xFFE87020); // orange from the logo

  /// Native bottom bar. It mirrors the store's own mobile bar
  /// (nav.mobile-bottom-bar), which is hidden inside the app.
  static const tabs = <StoreTab>[
    StoreTab.url('الرئيسية', Icons.home_outlined, Icons.home, homeUrl, ['/']),
    StoreTab.site('الأقسام', Icons.grid_view_outlined, Icons.grid_view, 1),
    StoreTab.site('بحث', Icons.search, Icons.search, 2),
    StoreTab.url('السلة', Icons.shopping_bag_outlined, Icons.shopping_bag,
        'https://floorastore.com/cart', ['/cart']),
    StoreTab.site('حسابي', Icons.person_outline, Icons.person, 4,
        paths: ['/profile', '/orders', '/order', '/wishlist', '/notifications', '/addresses']),
    StoreTab.more('المزيد', Icons.more_horiz, Icons.more_horiz),
  ];

  /// CSS injected into store pages: hides the website's own bottom bar,
  /// because the app shows a native one.
  static const hideSiteBarJs = """
(function(){
  if (document.getElementById('floora-app-css')) return;
  var s = document.createElement('style');
  s.id = 'floora-app-css';
  s.textContent = 'nav.mobile-bottom-bar,.mobile-bottom-bar-scrim{display:none!important}';
  (document.head || document.documentElement).appendChild(s);
})();
""";

  /// Salla's mobile login opens accounts.salla.com in a separate browser tab
  /// (window.open). When no tab can be opened it shows the same login inside
  /// the page (an iframe dialog), which works in the app. Returning null for
  /// that one window makes the store use the in-page login straight away.
  static const inPageLoginJs = """
(function(){
  if (window.__flooraLogin) return; window.__flooraLogin = true;
  var open = window.open;
  window.open = function(u){
    try {
      var s = String(u || '');
      if (/^https:\/\/accounts\.salla\.(com|sa)\b/.test(s) && /[?&]mode=tab\b/.test(s)) return null;
    } catch (e) {}
    return open.apply(window, arguments);
  };
})();
""";

  /// Closes an open store drawer / modal (menu, search, account sheet).
  /// Returns true if something was open.
  static const closeSitePanelJs = """
(function(){
  var b = document.body; if (!b) return false;
  var open = b.classList.contains('menu-opened') || b.classList.contains('modal-is-open') ||
             getComputedStyle(b).overflow === 'hidden';
  if (!open) return false;
  document.querySelectorAll('salla-modal').forEach(function(m){ try { if (m.close) m.close(); } catch(e){} });
  var o = {key:'Escape', code:'Escape', keyCode:27, which:27, bubbles:true, cancelable:true};
  [document.activeElement, document, window].forEach(function(t){
    try { t && t.dispatchEvent(new KeyboardEvent('keydown', o)); } catch(e){}
  });
  return true;
})();
""";

  /// Clicks item [i] of the store's (hidden) mobile bar. Returns true if found.
  static String clickSiteBarJs(int i) => """
(function(){
  var it = document.querySelectorAll('nav.mobile-bottom-bar .mobile-bottom-bar__item');
  if (it.length > $i) { it[$i].click(); return true; }
  return false;
})();
""";

  /// Pages saved in the background (when online) so they open without internet.
  static const precacheUrls = <String>[
    homeUrl,
    'https://floorastore.com/most-Sales-products',
  ];

  /// Personal / transactional pages are never saved for offline use.
  static const noSnapshotPaths = <String>[
    '/cart',
    '/checkout',
    '/payment',
    '/profile',
    '/orders',
    '/order',
    '/login',
    '/auth',
    '/wishlist',
    '/notifications',
    '/addresses',
  ];

  /// Links to these hosts open in the matching app / external browser.
  static const externalHosts = <String>[
    'wa.me',
    'whatsapp.com',
    'instagram.com',
    'tiktok.com',
    'snapchat.com',
    'twitter.com',
    'x.com',
    'facebook.com',
    'youtube.com',
    't.me',
    'telegram.me',
    'maps.google.com',
    'maps.app.goo.gl',
    'goo.gl',
    'apps.apple.com',
    'play.google.com',
  ];

  static const maxSnapshots = 80;

  static const privacyPolicyUrl =
      'https://codejq.github.io/floora-store-app/privacy-policy.html';

  static bool isStoreHost(String host) =>
      host == AppConfig.host || host.endsWith('.${AppConfig.host}');

  static bool isExternalHost(String host) =>
      externalHosts.any((h) => host == h || host.endsWith('.$h'));
}

enum TabKind { url, site, more }

class StoreTab {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final TabKind kind;

  /// For [TabKind.url]: the page to open.
  final String url;

  /// For [TabKind.site]: index of the button in the store's mobile bar.
  final int siteIndex;

  /// Lower-case paths that highlight this tab ('/' matches only the home page).
  final List<String> paths;

  const StoreTab.url(this.label, this.icon, this.selectedIcon, this.url, this.paths)
      : kind = TabKind.url,
        siteIndex = -1;

  const StoreTab.site(this.label, this.icon, this.selectedIcon, this.siteIndex,
      {this.paths = const []})
      : kind = TabKind.site,
        url = '';

  const StoreTab.more(this.label, this.icon, this.selectedIcon)
      : kind = TabKind.more,
        url = '',
        siteIndex = -1,
        paths = const [];
}
