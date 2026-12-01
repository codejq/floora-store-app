import 'package:flutter/material.dart';

/// Everything store-specific lives here, so the app can be pointed at another
/// store by editing this one file.
class AppConfig {
  static const appName = 'فلورا';
  static const host = 'floorastore.com';
  static const homeUrl = 'https://floorastore.com/';

  static const brand = Color(0xFF20A898); // teal from the logo
  static const accent = Color(0xFFE87020); // orange from the logo

  static const tabs = <StoreTab>[
    StoreTab('الرئيسية', Icons.home_outlined, Icons.home, homeUrl, '/'),
    StoreTab('العروض', Icons.local_offer_outlined, Icons.local_offer,
        'https://floorastore.com/most-Sales-products', '/most-sales-products'),
    StoreTab('السلة', Icons.shopping_bag_outlined, Icons.shopping_bag,
        'https://floorastore.com/cart', '/cart'),
    StoreTab('حسابي', Icons.person_outline, Icons.person,
        'https://floorastore.com/profile', '/profile'),
  ];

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

class StoreTab {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String url;

  /// Lower-case path prefix used to highlight the tab for the current page.
  final String pathPrefix;

  const StoreTab(
      this.label, this.icon, this.selectedIcon, this.url, this.pathPrefix);
}
