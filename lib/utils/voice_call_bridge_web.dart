import 'dart:convert';
import 'dart:js_interop';

@JS('__lcRtcSupported')
external bool _jsRtcSupported();

@JS('__lcStartRingtone')
external bool _jsStartRingtone();

@JS('__lcStopRingtone')
external void _jsStopRingtone();

@JS('__lcRtcStartCaller')
external JSPromise<JSString> _jsRtcStartCaller(String iceServersJson);

@JS('__lcRtcAcceptCallee')
external JSPromise<JSString> _jsRtcAcceptCallee(
  String offerJson,
  String iceServersJson,
);

@JS('__lcRtcApplyRemoteAnswer')
external JSPromise<JSBoolean> _jsRtcApplyRemoteAnswer(String answerJson);

@JS('__lcRtcAddRemoteIce')
external JSPromise<JSNumber> _jsRtcAddRemoteIce(String candidatesJson);

@JS('__lcRtcDrainLocalIce')
external String _jsRtcDrainLocalIce();

@JS('__lcRtcSetMuted')
external bool _jsRtcSetMuted(bool muted);

@JS('__lcRtcSetLowSpeaker')
external bool _jsRtcSetLowSpeaker(bool low);

@JS('__lcRtcGetState')
external String _jsRtcGetState();

@JS('__lcRtcHangup')
external void _jsRtcHangup();

bool isWebRtcVoiceSupported() {
  try {
    return _jsRtcSupported();
  } catch (_) {
    return false;
  }
}

bool startVoiceRingtone() {
  try {
    return _jsStartRingtone();
  } catch (_) {
    return false;
  }
}

void stopVoiceRingtone() {
  try {
    _jsStopRingtone();
  } catch (_) {}
}

Future<Map<String, dynamic>> rtcStartCaller({
  List<Map<String, dynamic>>? iceServers,
}) async {
  try {
    final iceJson = (iceServers != null && iceServers.isNotEmpty)
        ? jsonEncode(iceServers)
        : '';
    final raw = (await _jsRtcStartCaller(iceJson).toDart).toDart;
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'ok': false, 'error': 'Unexpected WebRTC initialization response.'};
  } catch (_) {
    return {'ok': false, 'error': 'Could not initialize browser microphone.'};
  }
}

Future<Map<String, dynamic>> rtcAcceptCallee(
  Map<String, dynamic> offer, {
  List<Map<String, dynamic>>? iceServers,
}) async {
  try {
    final iceJson = (iceServers != null && iceServers.isNotEmpty)
        ? jsonEncode(iceServers)
        : '';
    final raw =
        (await _jsRtcAcceptCallee(jsonEncode(offer), iceJson).toDart).toDart;
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    return {'ok': false, 'error': 'Unexpected WebRTC answer response.'};
  } catch (_) {
    return {'ok': false, 'error': 'Could not answer call with microphone.'};
  }
}

Future<bool> rtcApplyRemoteAnswer(Map<String, dynamic> answer) async {
  try {
    final res = await _jsRtcApplyRemoteAnswer(jsonEncode(answer)).toDart;
    return res.toDart;
  } catch (_) {
    return false;
  }
}

Future<int> rtcAddRemoteIce(List<Map<String, dynamic>> candidates) async {
  if (candidates.isEmpty) return 0;
  try {
    final res = await _jsRtcAddRemoteIce(jsonEncode(candidates)).toDart;
    return res.toDartInt;
  } catch (_) {
    return 0;
  }
}

List<Map<String, dynamic>> rtcDrainLocalIce() {
  try {
    final raw = _jsRtcDrainLocalIce();
    final decoded = jsonDecode(raw);
    if (decoded is List) {
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return const [];
  } catch (_) {
    return const [];
  }
}

bool rtcSetMuted(bool muted) {
  try {
    return _jsRtcSetMuted(muted);
  } catch (_) {
    return false;
  }
}

bool rtcSetLowSpeaker(bool low) {
  try {
    return _jsRtcSetLowSpeaker(low);
  } catch (_) {
    return false;
  }
}

Map<String, dynamic> rtcGetState() {
  try {
    final decoded = jsonDecode(_jsRtcGetState());
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {}
  return const {
    'connectionState': 'closed',
    'iceConnectionState': 'closed',
    'muted': false,
    'hasRemoteAudio': false,
  };
}

void rtcHangup() {
  try {
    _jsRtcHangup();
  } catch (_) {}
}
