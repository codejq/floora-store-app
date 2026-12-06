import 'dart:async';
import 'dart:collection';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'config.dart';
import 'offline_store.dart';
import 'offline_view.dart';
import 'popup_page.dart';

class StorePage extends StatefulWidget {
  const StorePage({super.key});

  @override
  State<StorePage> createState() => _StorePageState();
}

class _StorePageState extends State<StorePage> {
  final _store = OfflineStore.instance;
  InAppWebViewController? _web;
  PullToRefreshController? _ptr;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  late final Future<void> _connReady;
  late final Future<String?> _uaReady = WebSupport.userAgent();
  Timer? _snapshotTimer;

  bool _online = true;
  bool _showOffline = false; // native "no internet" screen is visible
  bool _viewingSnapshot = false; // web view shows a saved copy
  bool _splashRemoved = false;
  bool _precacheStarted = false;
  double _progress = 0;
  int _tabIndex = 0;

  /// The store URL the customer is looking at (even when a saved file is shown).
  String _currentUrl = AppConfig.homeUrl;

  @override
  void initState() {
    super.initState();
    _ptr = PullToRefreshController(
      settings: PullToRefreshSettings(color: AppConfig.brand),
      onRefresh: _reload,
    );
    _connReady = _initConnectivity();
    // Store pages that a pop-up window navigates to open in the main view.
    WebSupport.openInMain = (url) => _load(url.toString());
    // Never keep the splash longer than this, even on a slow network.
    Timer(const Duration(seconds: 6), _removeSplash);
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _snapshotTimer?.cancel();
    super.dispose();
  }

  // ---------------------------------------------------------------- network

  static bool _isOnline(List<ConnectivityResult> r) =>
      r.any((c) => c != ConnectivityResult.none);

  Future<void> _initConnectivity() async {
    final connectivity = Connectivity();
    try {
      _online = _isOnline(await connectivity.checkConnectivity());
    } catch (_) {
      _online = true;
    }
    _connSub = connectivity.onConnectivityChanged.listen((r) {
      final now = _isOnline(r);
      if (now == _online) return;
      setState(() => _online = now);
      if (now && (_showOffline || _viewingSnapshot)) {
        // Back online: swap the saved copy for the live page.
        _load(_currentUrl);
      }
    });
  }

  // -------------------------------------------------------------- navigation

  Future<void> _load(String url) async {
    final web = _web;
    if (web == null) return;
    _currentUrl = url;
    _syncTab(url);
    if (!_online) {
      await _openOffline(url);
      return;
    }
    setState(() {
      _showOffline = false;
      _viewingSnapshot = false;
    });
    await web.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  /// Shows the saved copy of [url] if there is one, else the offline screen.
  Future<void> _openOffline(String url) async {
    _ptr?.endRefreshing();
    _currentUrl = url;
    _syncTab(url);
    final snap = _store.find(url);
    final web = _web;
    if (snap != null && web != null) {
      setState(() {
        _showOffline = false;
        _viewingSnapshot = true;
      });
      await web.loadUrl(
        urlRequest: URLRequest(url: WebUri(Uri.file(snap.file).toString())),
        allowingReadAccessTo:
            WebUri(Uri.directory(_store.directoryPath).toString()),
      );
    } else {
      setState(() => _showOffline = true);
    }
    _removeSplash();
  }

  Future<void> _reload() async {
    if (!_online || _viewingSnapshot || _showOffline) {
      await _load(_currentUrl);
      return;
    }
    await _web?.reload();
  }

  void _syncTab(String url) {
    final path = (Uri.tryParse(url)?.path ?? '/').toLowerCase();
    for (var i = 0; i < AppConfig.tabs.length; i++) {
      final match = AppConfig.tabs[i].paths.any((p) => p == '/'
          ? (path.isEmpty || path == '/')
          : (path == p || path.startsWith('$p/')));
      if (match) {
        if (_tabIndex != i && mounted) setState(() => _tabIndex = i);
        return;
      }
    }
  }

  Future<void> _launchExternal(Uri uri) async {
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }

  void _removeSplash() {
    if (_splashRemoved) return;
    _splashRemoved = true;
    FlutterNativeSplash.remove();
  }

  bool _isHttp(WebUri? u) => u != null && (u.scheme == 'http' || u.scheme == 'https');

  /// Store pages where we may run our own JavaScript. Checkout/payment pages
  /// are skipped so Apple Pay stays available there (iOS).
  bool _canInject(WebUri? u) {
    if (!_isHttp(u) || !AppConfig.isStoreHost(u!.host.toLowerCase())) return false;
    final path = u.path.toLowerCase();
    return !path.contains('checkout') && !path.contains('payment');
  }

  Future<void> _injectCss(InAppWebViewController c, WebUri? url) async {
    if (!_canInject(url)) return;
    try {
      await c.evaluateJavascript(source: AppConfig.hideSiteBarJs);
    } catch (_) {}
  }

  int? _pendingSiteButton; // run after the next store page load
  DateTime? _lastBack;

  /// Opens the store's own menu / search / account panel.
  Future<void> _pressSiteButton(int index) async {
    final web = _web;
    if (web == null) return;
    if (!_online || _viewingSnapshot || _showOffline) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('هذه الميزة تحتاج اتصالاً بالإنترنت'),
        ));
      }
      return;
    }
    dynamic ok;
    if (_canInject(await web.getUrl())) {
      try {
        ok = await web.evaluateJavascript(source: AppConfig.clickSiteBarJs(index));
      } catch (_) {}
    }
    if (ok != true) {
      // Not on a page with the store bar (e.g. checkout): go home, then press.
      _pendingSiteButton = index;
      await _load(AppConfig.homeUrl);
    }
  }

  // ------------------------------------------------------------ web callbacks

  Future<NavigationActionPolicy?> _shouldOverride(
      InAppWebViewController controller, NavigationAction action) async {
    final uri = action.request.url;
    if (uri == null) return NavigationActionPolicy.ALLOW;
    final scheme = uri.scheme.toLowerCase();

    if (const ['about', 'data', 'javascript', 'blob', 'file'].contains(scheme)) {
      return NavigationActionPolicy.ALLOW;
    }
    // tel:, mailto:, whatsapp:, intent:, sms: ... -> native apps.
    if (scheme != 'http' && scheme != 'https') {
      await _launchExternal(uri);
      return NavigationActionPolicy.CANCEL;
    }
    if (AppConfig.isExternalHost(uri.host.toLowerCase())) {
      await _launchExternal(uri);
      return NavigationActionPolicy.CANCEL;
    }
    if (!action.isForMainFrame) return NavigationActionPolicy.ALLOW;

    if (!_online && AppConfig.isStoreHost(uri.host.toLowerCase())) {
      unawaited(_openOffline(uri.toString()));
      return NavigationActionPolicy.CANCEL;
    }
    // Store pages, payment gateways, 3-D Secure, etc. stay inside the app.
    return NavigationActionPolicy.ALLOW;
  }

  void _onLoadStart(InAppWebViewController c, WebUri? url) {
    if (_isHttp(url)) {
      _currentUrl = url.toString();
      _syncTab(_currentUrl);
      if (_viewingSnapshot || _showOffline) {
        setState(() {
          _viewingSnapshot = false;
          _showOffline = false;
        });
      }
    }
  }

  Future<void> _onLoadStop(InAppWebViewController c, WebUri? url) async {
    _ptr?.endRefreshing();
    _removeSplash();
    await _injectCss(c, url);
    if (!_isHttp(url) || !_online) return;

    final pending = _pendingSiteButton;
    if (pending != null && _canInject(url)) {
      _pendingSiteButton = null;
      Timer(const Duration(milliseconds: 600), () {
        c.evaluateJavascript(source: AppConfig.clickSiteBarJs(pending));
      });
    }

    final pageUrl = url.toString();
    // Save the page for offline use once it has settled.
    _snapshotTimer?.cancel();
    _snapshotTimer = Timer(const Duration(milliseconds: 1500), () async {
      final now = await c.getUrl();
      if (now?.toString() != pageUrl || !_online) return;
      await _store.save(c, pageUrl, await c.getTitle());
    });

    if (!_precacheStarted) {
      _precacheStarted = true;
      Timer(const Duration(seconds: 5),
          () => _store.precache(AppConfig.precacheUrls));
    }
  }

  void _onError(InAppWebViewController c, WebResourceRequest request,
      WebResourceError error) {
    if (!(request.isForMainFrame ?? true)) return;
    if (error.type == WebResourceErrorType.CANCELLED) return;
    final desc = '${error.type} ${error.description}'.toUpperCase();
    if (desc.contains('INTERRUPT') || desc.contains('CANCEL')) return;
    if (!_isHttp(request.url)) return;
    _openOffline(request.url.toString());
  }

  // ---------------------------------------------------------------- actions

  Future<void> _onBack() async {
    if (_showOffline) {
      setState(() => _showOffline = false);
      return;
    }
    final web = _web;
    if (web != null && _canInject(await web.getUrl())) {
      try {
        final closed =
            await web.evaluateJavascript(source: AppConfig.closeSitePanelJs);
        if (closed == true) return;
      } catch (_) {}
    }
    if (web != null && await web.canGoBack()) {
      await web.goBack();
      return;
    }
    if (_tabIndex != 0) {
      await _load(AppConfig.homeUrl);
      return;
    }
    final now = DateTime.now();
    if (_lastBack == null ||
        now.difference(_lastBack!) > const Duration(seconds: 2)) {
      _lastBack = now;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('اضغط رجوع مرة أخرى للخروج'),
          duration: Duration(seconds: 2),
        ));
      }
      return;
    }
    await SystemNavigator.pop();
  }

  Future<void> _share(BuildContext ctx) async {
    final box = ctx.findRenderObject() as RenderBox?;
    final origin = (box == null || !box.hasSize)
        ? null
        : box.localToGlobal(Offset.zero) & box.size;
    final title = _viewingSnapshot
        ? _store.find(_currentUrl)?.title
        : await _web?.getTitle();
    await SharePlus.instance.share(ShareParams(
      text: [if (title != null && title.isNotEmpty) title, _currentUrl]
          .join('\n'),
      sharePositionOrigin: origin,
    ));
  }

  void _openSavedPages() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final saved = _store.all;
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.6,
          builder: (ctx, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Text('الصفحات المحفوظة',
                  style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 4),
              const Text('تُحفظ الصفحات التي تزورها تلقائياً لتصفحها بدون إنترنت.'),
              const SizedBox(height: 12),
              if (saved.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('لا توجد صفحات محفوظة بعد')),
                )
              else
                SavedPagesList(
                  snapshots: saved,
                  onOpen: (s) {
                    Navigator.pop(ctx);
                    _online ? _load(s.url) : _openOffline(s.url);
                  },
                ),
              if (saved.isNotEmpty)
                TextButton.icon(
                  onPressed: () async {
                    await _store.clear();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('حذف الصفحات المحفوظة'),
                ),
              const SizedBox(height: 24),
            ],
          ),
        );
      },
    );
  }

  void _openMore() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Builder(
              builder: (tileCtx) => ListTile(
                leading: const Icon(Icons.share_outlined),
                title: const Text('مشاركة الصفحة'),
                onTap: () {
                  _share(tileCtx);
                  Navigator.pop(ctx);
                },
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bookmarks_outlined),
              title: const Text('الصفحات المحفوظة (بدون إنترنت)'),
              onTap: () {
                Navigator.pop(ctx);
                _openSavedPages();
              },
            ),
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('تحديث الصفحة'),
              onTap: () {
                Navigator.pop(ctx);
                _reload();
              },
            ),
            ListTile(
              leading: const Icon(Icons.open_in_browser),
              title: const Text('فتح في المتصفح'),
              onTap: () {
                Navigator.pop(ctx);
                _launchExternal(Uri.parse(_currentUrl));
              },
            ),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('سياسة الخصوصية'),
              onTap: () {
                Navigator.pop(ctx);
                _launchExternal(Uri.parse(AppConfig.privacyPolicyUrl));
              },
            ),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------------ build

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              if (!_online || _viewingSnapshot) _offlineBanner(),
              if (_progress > 0 && _progress < 1)
                LinearProgressIndicator(
                  value: _progress,
                  minHeight: 2,
                  color: AppConfig.brand,
                  backgroundColor: Colors.transparent,
                ),
              Expanded(
                child: Stack(
                  children: [
                    FutureBuilder<String?>(
                      future: _uaReady,
                      builder: (context, ua) => ua.connectionState != ConnectionState.done
                          ? const SizedBox.shrink()
                          : _webView(ua.data),
                    ),
                    if (_showOffline)
                      Positioned.fill(
                        child: OfflineView(
                          onRetry: () => _load(_currentUrl),
                          onOpenSnapshot: (s) => _openOffline(s.url),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tabIndex,
          height: 64,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          backgroundColor: Colors.white,
          indicatorColor: AppConfig.brand.withValues(alpha: 0.15),
          onDestinationSelected: (i) {
            final tab = AppConfig.tabs[i];
            switch (tab.kind) {
              case TabKind.more:
                _openMore();
              case TabKind.site:
                _pressSiteButton(tab.siteIndex);
              case TabKind.url:
                setState(() => _tabIndex = i);
                _load(tab.url);
            }
          },
          destinations: [
            for (final t in AppConfig.tabs)
              NavigationDestination(
                icon: Icon(t.icon),
                selectedIcon: Icon(t.selectedIcon, color: AppConfig.brand),
                label: t.label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _webView(String? userAgent) {
    return InAppWebView(
      initialUserScripts: UnmodifiableListView<UserScript>([
        UserScript(
          source: AppConfig.hideSiteBarJs,
          injectionTime:
              UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
        UserScript(
          source: AppConfig.inPageLoginJs,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
        ),
      ]),
      initialSettings: WebSupport.settings(userAgent)
        ..allowFileAccess = true
        ..allowFileAccessFromFileURLs = true
        ..allowsBackForwardNavigationGestures = true
        ..supportZoom = false,
      pullToRefreshController: _ptr,
      onWebViewCreated: (c) async {
        _web = c;
        await _connReady;
        await _load(AppConfig.homeUrl);
      },
      shouldOverrideUrlLoading: _shouldOverride,
      // target="_blank" links (WhatsApp button) and window.open()
      // (Salla login window) arrive here.
      onCreateWindow: (c, a) => WebSupport.onCreateWindow(context, c, a),
      onLoadStart: _onLoadStart,
      onLoadStop: _onLoadStop,
      onReceivedError: _onError,
      onProgressChanged: (c, p) {
        if (p >= 30) c.getUrl().then((u) => _injectCss(c, u));
        if (p == 100) _ptr?.endRefreshing();
        setState(() => _progress = p / 100);
      },
      onUpdateVisitedHistory: (c, url, _) {
        if (_isHttp(url)) {
          _currentUrl = url.toString();
          _syncTab(_currentUrl);
        }
      },
    );
  }

  Widget _offlineBanner() {
    return Material(
      color: AppConfig.accent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            const Icon(Icons.cloud_off, color: Colors.white, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _viewingSnapshot
                    ? 'بدون إنترنت – تعرض نسخة محفوظة من الصفحة'
                    : 'لا يوجد اتصال بالإنترنت',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
