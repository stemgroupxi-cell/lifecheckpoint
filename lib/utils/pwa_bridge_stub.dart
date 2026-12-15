bool isDeviceOnline() => true;

bool isDocumentVisible() => true;

void Function() listenConnectivity(void Function(bool isOnline) onChanged) {
  return () {};
}

void Function() listenVisibility(void Function(bool isVisible) onChanged) {
  return () {};
}

bool canTriggerNativePwaInstall() => false;

bool isRunningAsInstalledPwa() => true;

bool isIosBrowser() => false;

bool isMobileWebDevice() => false;

Future<bool> triggerNativePwaInstall() async => false;

bool startEmergencyWhistle() => false;

void stopEmergencyWhistle() {}

void syncBrowserThemeColor(bool isDark) {}

String getBrowserNotificationPermission() => 'unsupported';

Future<String> requestBrowserNotificationPermission() async => 'unsupported';

bool showBrowserNotification({
  required String title,
  required String body,
  String tag = 'lifecheckpoint-advisory',
}) =>
    false;

void playAlertChime({bool isCritical = false}) {}

bool startAdminSosSiren({int maxDurationMs = 45000}) => false;

void stopAdminSosSiren() {}

bool get supportsOfflineMapDownload => false;

Future<int> getCachedMapTileCount() async => 0;

Future<int> downloadManilaOfflineMap({
  void Function(int done, int total)? onProgress,
}) async =>
    0;

Future<Map<String, dynamic>?> subscribeWebPush(String vapidPublicKey) async =>
    null;

Future<String?> unsubscribeWebPush() async => null;

Future<bool> setCameraTorch(bool enabled, {bool keepStream = false}) async =>
    false;

void stopCameraTorch() {}

bool printHtmlDocument(String html) => false;

Future<String?> pickTextFile({String accept = '.json'}) async => null;

Future<({bool active, String version, int assetCount})>
    getLivePwaCacheStatus() async =>
        (active: false, version: '', assetCount: 0);

bool supportsCameraBarcodeScanner() => false;

Future<({bool ok, String code, String format, String error})>
    scanBarcodeWithCamera({
  String title = 'Scan Go-Bag Item Barcode',
  String hint = 'Point rear camera at any grocery or medicine barcode',
  String cancelLabel = 'Cancel / Type Manually',
}) async =>
        (ok: false, code: '', format: '', error: 'unsupported_detector');
