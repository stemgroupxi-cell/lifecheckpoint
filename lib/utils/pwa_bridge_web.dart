import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

@JS('__lcCanInstall')
external bool _jsCanInstall();

@JS('__lcIsInstalled')
external bool _jsIsInstalled();

@JS('__lcIsIos')
external bool _jsIsIos();

@JS('__lcIsMobileDevice')
external bool _jsIsMobileDevice();

@JS('__lcTriggerInstall')
external JSPromise<JSBoolean> _jsTriggerInstall();

@JS('__lcStartWhistle')
external bool _jsStartWhistle();

@JS('__lcStopWhistle')
external void _jsStopWhistle();

@JS('__lcSetThemeColor')
external void _jsSetThemeColor(bool isDark);

@JS('__lcNotificationPermission')
external String _jsNotificationPermission();

@JS('__lcRequestNotificationPermission')
external JSPromise<JSString> _jsRequestNotificationPermission();

@JS('__lcShowBrowserNotification')
external bool _jsShowBrowserNotification(String title, String body, String tag);

@JS('__lcPlayAlertChime')
external void _jsPlayAlertChime(bool isCritical);

@JS('__lcStartAdminSiren')
external bool _jsStartAdminSiren(int maxDurationMs);

@JS('__lcStopAdminSiren')
external void _jsStopAdminSiren();

@JS('__lcCountCachedMapTiles')
external JSPromise<JSNumber> _jsCountCachedMapTiles();

@JS('__lcCacheManilaMapTiles')
external JSPromise<JSNumber> _jsCacheManilaMapTiles(JSFunction? onProgress);

@JS('__lcSubscribeWebPush')
external JSPromise<JSString> _jsSubscribeWebPush(String vapidPublicKey);

@JS('__lcUnsubscribeWebPush')
external JSPromise<JSString> _jsUnsubscribeWebPush();

@JS('__lcSetCameraTorch')
external JSPromise<JSBoolean> _jsSetCameraTorch(bool enabled, bool keepStream);

@JS('__lcStopCameraTorch')
external void _jsStopCameraTorch();

@JS('__lcPrintHtmlDocument')
external bool _jsPrintHtmlDocument(String html);

@JS('__lcPickTextFile')
external JSPromise<JSString> _jsPickTextFile(String accept);

@JS('__lcGetPwaCacheStatus')
external JSPromise<JSString> _jsGetPwaCacheStatus();

@JS('__lcSupportsCameraBarcode')
external bool _jsSupportsCameraBarcode();

@JS('__lcScanBarcode')
external JSPromise<JSString> _jsScanBarcode(
  String title,
  String hint,
  String cancelLabel,
);

bool isDeviceOnline() {
  try {
    return web.window.navigator.onLine;
  } catch (_) {
    return true;
  }
}

bool isDocumentVisible() {
  try {
    return web.document.visibilityState != 'hidden';
  } catch (_) {
    return true;
  }
}

void Function() listenConnectivity(void Function(bool isOnline) onChanged) {
  try {
    final onOnline = ((web.Event _) => onChanged(true)).toJS;
    final onOffline = ((web.Event _) => onChanged(false)).toJS;
    web.window.addEventListener('online', onOnline);
    web.window.addEventListener('offline', onOffline);
    return () {
      web.window.removeEventListener('online', onOnline);
      web.window.removeEventListener('offline', onOffline);
    };
  } catch (_) {
    return () {};
  }
}

void Function() listenVisibility(void Function(bool isVisible) onChanged) {
  try {
    final onVis = ((web.Event _) {
      onChanged(web.document.visibilityState != 'hidden');
    }).toJS;
    final onFocus = ((web.Event _) => onChanged(true)).toJS;
    web.document.addEventListener('visibilitychange', onVis);
    web.window.addEventListener('focus', onFocus);
    return () {
      web.document.removeEventListener('visibilitychange', onVis);
      web.window.removeEventListener('focus', onFocus);
    };
  } catch (_) {
    return () {};
  }
}

bool canTriggerNativePwaInstall() {
  try {
    return _jsCanInstall();
  } catch (_) {
    return false;
  }
}

bool isRunningAsInstalledPwa() {
  try {
    return _jsIsInstalled();
  } catch (_) {
    return false;
  }
}

bool isIosBrowser() {
  try {
    return _jsIsIos();
  } catch (_) {
    return false;
  }
}

bool isMobileWebDevice() {
  try {
    return _jsIsMobileDevice();
  } catch (_) {
    return false;
  }
}

Future<bool> triggerNativePwaInstall() async {
  try {
    final res = await _jsTriggerInstall().toDart;
    return res.toDart;
  } catch (_) {
    return false;
  }
}

bool startEmergencyWhistle() {
  try {
    return _jsStartWhistle();
  } catch (_) {
    return false;
  }
}

void stopEmergencyWhistle() {
  try {
    _jsStopWhistle();
  } catch (_) {}
}

void syncBrowserThemeColor(bool isDark) {
  try {
    _jsSetThemeColor(isDark);
  } catch (_) {}
}

String getBrowserNotificationPermission() {
  try {
    return _jsNotificationPermission();
  } catch (_) {
    return 'unsupported';
  }
}

Future<String> requestBrowserNotificationPermission() async {
  try {
    final res = await _jsRequestNotificationPermission().toDart;
    return res.toDart;
  } catch (_) {
    return 'unsupported';
  }
}

bool showBrowserNotification({
  required String title,
  required String body,
  String tag = 'lifecheckpoint-advisory',
}) {
  try {
    return _jsShowBrowserNotification(title, body, tag);
  } catch (_) {
    return false;
  }
}

void playAlertChime({bool isCritical = false}) {
  try {
    _jsPlayAlertChime(isCritical);
  } catch (_) {}
}

bool startAdminSosSiren({int maxDurationMs = 45000}) {
  try {
    return _jsStartAdminSiren(maxDurationMs);
  } catch (_) {
    return false;
  }
}

void stopAdminSosSiren() {
  try {
    _jsStopAdminSiren();
  } catch (_) {}
}

bool get supportsOfflineMapDownload => true;

Future<int> getCachedMapTileCount() async {
  try {
    final res = await _jsCountCachedMapTiles().toDart;
    return res.toDartInt;
  } catch (_) {
    return 0;
  }
}

Future<int> downloadManilaOfflineMap({
  void Function(int done, int total)? onProgress,
}) async {
  try {
    final jsCb = onProgress != null
        ? ((JSNumber done, JSNumber total) {
            onProgress(done.toDartInt, total.toDartInt);
          }).toJS
        : null;
    final res = await _jsCacheManilaMapTiles(jsCb).toDart;
    return res.toDartInt;
  } catch (_) {
    return 0;
  }
}

Future<Map<String, dynamic>?> subscribeWebPush(String vapidPublicKey) async {
  try {
    final raw = (await _jsSubscribeWebPush(vapidPublicKey).toDart).toDart;
    if (raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return null;
  } catch (_) {
    return null;
  }
}

Future<String?> unsubscribeWebPush() async {
  try {
    final ep = (await _jsUnsubscribeWebPush().toDart).toDart;
    return ep.isEmpty ? null : ep;
  } catch (_) {
    return null;
  }
}

Future<bool> setCameraTorch(bool enabled, {bool keepStream = false}) async {
  try {
    final res = await _jsSetCameraTorch(enabled, keepStream).toDart;
    return res.toDart;
  } catch (_) {
    return false;
  }
}

void stopCameraTorch() {
  try {
    _jsStopCameraTorch();
  } catch (_) {}
}

bool printHtmlDocument(String html) {
  try {
    return _jsPrintHtmlDocument(html);
  } catch (_) {
    return false;
  }
}

Future<String?> pickTextFile({String accept = '.json'}) async {
  try {
    final text = (await _jsPickTextFile(accept).toDart).toDart;
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

Future<({bool active, String version, int assetCount})>
    getLivePwaCacheStatus() async {
  try {
    final raw = (await _jsGetPwaCacheStatus().toDart).toDart;
    if (raw.isEmpty) {
      return (active: false, version: '', assetCount: 0);
    }
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return (
        active: decoded['active'] == true,
        version: (decoded['version'] ?? '').toString(),
        assetCount: ((decoded['assetCount'] ?? 0) as num).round(),
      );
    }
    return (active: false, version: '', assetCount: 0);
  } catch (_) {
    return (active: false, version: '', assetCount: 0);
  }
}

bool supportsCameraBarcodeScanner() {
  try {
    return _jsSupportsCameraBarcode();
  } catch (_) {
    return false;
  }
}

Future<({bool ok, String code, String format, String error})>
    scanBarcodeWithCamera({
  String title = 'Scan Go-Bag Item Barcode',
  String hint = 'Point rear camera at any grocery or medicine barcode',
  String cancelLabel = 'Cancel / Type Manually',
}) async {
  try {
    final raw = (await _jsScanBarcode(title, hint, cancelLabel).toDart).toDart;
    if (raw.isEmpty) {
      return (ok: false, code: '', format: '', error: 'cancelled');
    }
    final decoded = jsonDecode(raw);
    if (decoded is Map) {
      return (
        ok: decoded['ok'] == true,
        code: (decoded['code'] ?? '').toString(),
        format: (decoded['format'] ?? '').toString(),
        error: (decoded['error'] ?? '').toString(),
      );
    }
    return (ok: false, code: '', format: '', error: 'scan_failed');
  } catch (_) {
    return (ok: false, code: '', format: '', error: 'scan_failed');
  }
}
