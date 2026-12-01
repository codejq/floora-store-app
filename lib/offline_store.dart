import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import 'config.dart';

/// A page saved to disk as a web archive (.mht on Android, .webarchive on iOS).
class Snapshot {
  final String url;
  final String title;
  final String file;
  final DateTime savedAt;

  Snapshot(this.url, this.title, this.file, this.savedAt);

  Map<String, dynamic> toJson() => {
        'url': url,
        'title': title,
        'file': file,
        'savedAt': savedAt.toIso8601String(),
      };

  factory Snapshot.fromJson(Map<String, dynamic> j) => Snapshot(
        j['url'] as String,
        (j['title'] as String?) ?? '',
        j['file'] as String,
        DateTime.tryParse(j['savedAt'] as String? ?? '') ?? DateTime(2000),
      );
}

/// Saves visited store pages so they can be viewed later without internet.
class OfflineStore {
  OfflineStore._();
  static final OfflineStore instance = OfflineStore._();

  late Directory _dir;
  final Map<String, Snapshot> _index = {};
  Future<void> _writeQueue = Future.value();
  bool _precaching = false;

  String get directoryPath => _dir.path;
  File get _indexFile => File('${_dir.path}/index.json');

  Future<void> init() async {
    final base = await getApplicationSupportDirectory();
    _dir = Directory('${base.path}/offline_pages');
    await _dir.create(recursive: true);
    try {
      if (await _indexFile.exists()) {
        final list = jsonDecode(await _indexFile.readAsString()) as List;
        for (final e in list) {
          final s = Snapshot.fromJson(Map<String, dynamic>.from(e as Map));
          if (File(s.file).existsSync()) _index[normalize(s.url)] = s;
        }
      }
    } catch (_) {
      // Corrupt index: start fresh.
    }
  }

  /// Canonical form used as the lookup key (no fragment, no "www.", no
  /// trailing slash, lower-case host).
  static String normalize(String url) {
    final u = Uri.tryParse(url);
    if (u == null) return url;
    var path = u.path.isEmpty ? '/' : u.path;
    if (path.length > 1 && path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    final host = u.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
    final query = u.query.isEmpty ? '' : '?${u.query}';
    return 'https://$host$path$query';
  }

  bool canSnapshot(String url) {
    final u = Uri.tryParse(url);
    if (u == null || (u.scheme != 'https' && u.scheme != 'http')) return false;
    if (!AppConfig.isStoreHost(u.host)) return false;
    final path = u.path.toLowerCase();
    return !AppConfig.noSnapshotPaths
        .any((p) => path == p || path.startsWith('$p/'));
  }

  Snapshot? find(String url) => _index[normalize(url)];

  List<Snapshot> get all =>
      _index.values.toList()..sort((a, b) => b.savedAt.compareTo(a.savedAt));

  Future<void> save(
      InAppWebViewController controller, String url, String? title) async {
    if (!canSnapshot(url)) return;
    final key = normalize(url);
    final ext = Platform.isIOS ? 'webarchive' : 'mht';
    final path = '${_dir.path}/${_hash(key)}.$ext';
    try {
      final saved =
          await controller.saveWebArchive(filePath: path, autoname: false);
      if (saved == null) return;
      _index[key] = Snapshot(
        key,
        (title == null || title.trim().isEmpty) ? key : title.trim(),
        saved,
        DateTime.now(),
      );
      await _trimAndPersist();
    } catch (e) {
      debugPrint('Snapshot failed for $url: $e');
    }
  }

  Future<void> clear() async {
    for (final s in _index.values) {
      try {
        await File(s.file).delete();
      } catch (_) {}
    }
    _index.clear();
    await _trimAndPersist();
  }

  Future<void> _trimAndPersist() {
    _writeQueue = _writeQueue.then((_) async {
      if (_index.length > AppConfig.maxSnapshots) {
        final oldest = all.reversed
            .take(_index.length - AppConfig.maxSnapshots)
            .toList();
        for (final s in oldest) {
          _index.remove(normalize(s.url));
          try {
            await File(s.file).delete();
          } catch (_) {}
        }
      }
      await _indexFile.writeAsString(
          jsonEncode(_index.values.map((s) => s.toJson()).toList()));
    }).catchError((Object e) => debugPrint('Index write failed: $e'));
    return _writeQueue;
  }

  /// Loads [urls] in an invisible web view and saves them, so the main pages
  /// are available offline even if the customer never opened them.
  Future<void> precache(List<String> urls) async {
    if (_precaching) return;
    _precaching = true;
    try {
      for (final url in urls) {
        final existing = find(url);
        if (existing != null &&
            DateTime.now().difference(existing.savedAt) <
                const Duration(hours: 12)) {
          continue;
        }
        await _precacheOne(url);
      }
    } finally {
      _precaching = false;
    }
  }

  Future<void> _precacheOne(String url) async {
    final done = Completer<void>();
    final headless = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: WebUri(url)),
      initialSize: const Size(412, 915),
      initialSettings: InAppWebViewSettings(
        javaScriptEnabled: true,
        cacheEnabled: true,
      ),
      onLoadStop: (controller, _) async {
        if (done.isCompleted) return;
        // Give lazy-loaded product images a moment to appear.
        await Future<void>.delayed(const Duration(seconds: 3));
        if (done.isCompleted) return;
        await save(controller, url, await controller.getTitle());
        if (!done.isCompleted) done.complete();
      },
      onReceivedError: (controller, request, error) {
        if (request.isForMainFrame ?? true) {
          if (!done.isCompleted) done.complete();
        }
      },
    );
    try {
      await headless.run();
      await done.future.timeout(const Duration(seconds: 45));
    } catch (_) {
      // Timeout or failure: just skip this page.
    } finally {
      await headless.dispose();
    }
  }

  /// FNV-1a 32-bit hash -> stable short file name.
  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }
}
