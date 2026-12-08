bool isWebRtcVoiceSupported() => false;

bool startVoiceRingtone() => false;

void stopVoiceRingtone() {}

Future<Map<String, dynamic>> rtcStartCaller({
  List<Map<String, dynamic>>? iceServers,
}) async =>
    {
      'ok': false,
      'error':
          'In-app WebRTC voice calling is currently supported on the web app. Use cellular Call on this device.',
    };

Future<Map<String, dynamic>> rtcAcceptCallee(
  Map<String, dynamic> offer, {
  List<Map<String, dynamic>>? iceServers,
}) async =>
    {
      'ok': false,
      'error': 'In-app WebRTC voice calling is not available on this platform.',
    };

Future<bool> rtcApplyRemoteAnswer(Map<String, dynamic> answer) async => false;

Future<int> rtcAddRemoteIce(List<Map<String, dynamic>> candidates) async => 0;

List<Map<String, dynamic>> rtcDrainLocalIce() => const [];

bool rtcSetMuted(bool muted) => false;

bool rtcSetLowSpeaker(bool low) => false;

Map<String, dynamic> rtcGetState() => const {
      'connectionState': 'closed',
      'iceConnectionState': 'closed',
      'muted': false,
      'hasRemoteAudio': false,
    };

void rtcHangup() {}
