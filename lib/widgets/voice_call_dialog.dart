import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/action_feedback.dart';
import '../utils/app_theme.dart';
import '../utils/voice_call_bridge.dart';

enum _CallPhase {
  initializing,
  incoming,
  ringing,
  connecting,
  connected,
  ended,
  failed,
}

class VoiceCallDialog extends StatefulWidget {
  final bool isCaller;
  final String peerTitle;
  final String? peerPhone;
  final String? targetHouseholdId;
  final String? adminCode;
  final Map<String, dynamic>? incomingCall;

  const VoiceCallDialog._({
    required this.isCaller,
    required this.peerTitle,
    this.peerPhone,
    this.targetHouseholdId,
    this.adminCode,
    this.incomingCall,
  });

  /// Admin starts a free in-app WebRTC voice call to a synced household.
  static Future<void> startAdminCall(
    BuildContext context, {
    required String householdId,
    required String householdName,
    String? contactPhone,
    String? adminCode,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VoiceCallDialog._(
        isCaller: true,
        peerTitle: householdName.trim().isNotEmpty
            ? householdName.trim()
            : 'Household',
        peerPhone: contactPhone?.trim(),
        targetHouseholdId: householdId.trim(),
        adminCode: adminCode,
      ),
    );
  }

  /// Resident sees an incoming Manila DRRMO in-app voice call with Answer/Decline.
  static Future<void> showIncomingResidentCall(
    BuildContext context, {
    required Map<String, dynamic> call,
  }) async {
    final caller = (call['callerName'] ?? 'Manila DRRMO').toString().trim();
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => VoiceCallDialog._(
        isCaller: false,
        peerTitle: caller.isNotEmpty ? caller : 'Manila DRRMO',
        incomingCall: call,
      ),
    );
  }

  @override
  State<VoiceCallDialog> createState() => _VoiceCallDialogState();
}

class _VoiceCallDialogState extends State<VoiceCallDialog> {
  late _CallPhase _phase;
  String? _callId;
  String _statusNote = '';
  String? _answeredBy;
  int _pushSent = 0;
  bool _muted = false;
  bool _lowSpeaker = false;
  bool _answerApplied = false;
  bool _endedOnServer = false;
  bool _isPolling = false;
  bool _isAnswering = false;
  int _iceFailedChecks = 0;
  int _ringSeconds = 0;
  int _callSeconds = 0;

  Timer? _pollTimer;
  Timer? _clockTimer;
  late final AuthProvider _auth;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>();
    if (widget.isCaller) {
      _phase = _CallPhase.initializing;
      _statusNote = 'Requesting microphone permission...';
      WidgetsBinding.instance.addPostFrameCallback((_) => _beginOutgoingCall());
    } else {
      _phase = _CallPhase.incoming;
      _callId = (widget.incomingCall?['id'] ?? '').toString();
      _statusNote = 'Manila DRRMO is calling you inside LifeCheckpoint';
      startVoiceRingtone();
      _startClock();
      _startPolling();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _clockTimer?.cancel();
    stopVoiceRingtone();
    rtcHangup();
    if (!_endedOnServer && _callId != null && _callId!.isNotEmpty) {
      _endedOnServer = true;
      _auth.endVoiceCall(
        _callId!,
        reason: _phase == _CallPhase.incoming ? 'declined' : 'ended',
        adminCode: widget.adminCode,
      );
    }
    super.dispose();
  }

  void _startClock() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_phase == _CallPhase.connected) {
        setState(() => _callSeconds += 1);
      } else if (_phase == _CallPhase.ringing || _phase == _CallPhase.incoming) {
        setState(() => _ringSeconds += 1);
        if (widget.isCaller && _ringSeconds >= 60) {
          _finishCall(
            reason: 'missed',
            finalPhase: _CallPhase.ended,
            note:
                'No answer after 60s. Resident may be offline — try Cellular Call or Rescue Update.',
          );
        } else if (!widget.isCaller &&
            _phase == _CallPhase.incoming &&
            _ringSeconds >= 65) {
          _finishCall(
            reason: 'missed',
            finalPhase: _CallPhase.ended,
            note: 'Incoming call timed out.',
          );
        }
      }
    });
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 1100), (_) {
      _pollSignalingTick();
    });
  }

  Future<void> _beginOutgoingCall() async {
    if (!mounted) return;
    if (!isWebRtcVoiceSupported()) {
      setState(() {
        _phase = _CallPhase.failed;
        _statusNote =
            'In-app voice calling requires a modern HTTPS browser with microphone support. Use Cellular Call below.';
      });
      return;
    }

    final iceServers = await _auth.fetchVoiceCallIceConfig(
      adminCode: widget.adminCode,
    );
    if (!mounted) return;

    final offerRes = await rtcStartCaller(iceServers: iceServers);
    if (!mounted) {
      rtcHangup();
      return;
    }
    if (offerRes['ok'] != true || offerRes['offer'] is! Map) {
      setState(() {
        _phase = _CallPhase.failed;
        _statusNote = (offerRes['error'] ??
                'Could not access microphone. Check browser mic permissions.')
            .toString();
      });
      return;
    }

    final offer = Map<String, dynamic>.from(offerRes['offer'] as Map);
    final initialCandidates = (offerRes['candidates'] as List<dynamic>? ?? [])
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();

    setState(() {
      _statusNote = 'Ringing ${widget.peerTitle}...';
    });

    final auth = context.read<AuthProvider>();
    final startRes = await auth.startAdminVoiceCall(
      householdId: widget.targetHouseholdId ?? '',
      offer: offer,
      candidates: initialCandidates,
      callerName: auth.fullName?.trim().isNotEmpty == true
          ? '${auth.fullName!.trim()} (Manila DRRMO)'
          : 'Manila DRRMO',
      adminCode: widget.adminCode,
    );

    if (!mounted) {
      rtcHangup();
      final createdId = (startRes.call?['id'] ?? '').toString().trim();
      if (startRes.ok && createdId.isNotEmpty) {
        _auth.endVoiceCall(
          createdId,
          reason: 'ended',
          adminCode: widget.adminCode,
        );
      }
      return;
    }

    if (!startRes.ok || startRes.call == null) {
      rtcHangup();
      setState(() {
        _phase = _CallPhase.failed;
        _statusNote =
            startRes.error ?? 'Could not connect call to server. Try again.';
      });
      return;
    }

    setState(() {
      _callId = (startRes.call!['id'] ?? '').toString();
      _pushSent = startRes.pushSent;
      _phase = _CallPhase.ringing;
      _statusNote = _pushSent > 0
          ? 'Ringing in-app • Push alert sent to $_pushSent device(s)'
          : 'Ringing in-app • Waiting for resident to answer...';
    });
    _startClock();
    _startPolling();
  }

  Future<void> _acceptIncomingCall() async {
    if (_phase != _CallPhase.incoming || !mounted) return;
    stopVoiceRingtone();

    if (!isWebRtcVoiceSupported()) {
      setState(() {
        _phase = _CallPhase.failed;
        _statusNote =
            'Your browser does not support WebRTC microphone audio. Please call Manila DRRMO directly.';
      });
      return;
    }

    final rawOffer = widget.incomingCall?['offer'];
    if (rawOffer is! Map) {
      setState(() {
        _phase = _CallPhase.failed;
        _statusNote = 'Call offer is missing or expired.';
      });
      return;
    }

    _isAnswering = true;
    setState(() {
      _phase = _CallPhase.connecting;
      _statusNote = 'Opening microphone & connecting audio...';
    });

    try {
      final iceServers = await _auth.fetchVoiceCallIceConfig();
      if (!mounted) {
        rtcHangup();
        return;
      }

      final offer = Map<String, dynamic>.from(rawOffer);
      final ansRes = await rtcAcceptCallee(offer, iceServers: iceServers);
      if (!mounted) {
        rtcHangup();
        return;
      }

      if (ansRes['ok'] != true || ansRes['answer'] is! Map) {
        setState(() {
          _phase = _CallPhase.failed;
          _statusNote = (ansRes['error'] ??
                  'Microphone permission denied. Allow mic access to answer.')
              .toString();
        });
        return;
      }

      final callerCandidates =
          (widget.incomingCall?['callerCandidates'] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
      if (callerCandidates.isNotEmpty) {
        await rtcAddRemoteIce(callerCandidates);
      }

      final answer = Map<String, dynamic>.from(ansRes['answer'] as Map);
      final initialIce = (ansRes['candidates'] as List<dynamic>? ?? [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

      final postRes = await _auth.answerVoiceCall(
        callId: _callId ?? '',
        answer: answer,
        candidates: initialIce,
      );

      if (!mounted) {
        rtcHangup();
        return;
      }

      if (!postRes.ok || postRes.call == null) {
        rtcHangup();
        setState(() {
          _phase = _CallPhase.ended;
          _endedOnServer = true;
          _statusNote = postRes.error ?? 'Call is no longer active.';
        });
        return;
      }

      final latestCallerIce =
          (postRes.call!['callerCandidates'] as List<dynamic>? ?? [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
      if (latestCallerIce.isNotEmpty) {
        await rtcAddRemoteIce(latestCallerIce);
      }

      setState(() {
        _phase = _CallPhase.connecting;
        _statusNote = 'Establishing direct voice audio...';
      });
    } finally {
      _isAnswering = false;
    }
    _pollSignalingTick();
  }

  Future<void> _pollSignalingTick() async {
    if (!mounted ||
        _isPolling ||
        _isAnswering ||
        _callId == null ||
        _callId!.isEmpty) {
      return;
    }
    if (_phase == _CallPhase.ended || _phase == _CallPhase.failed) return;
    _isPolling = true;
    try {
      final auth = context.read<AuthProvider>();

      // 1. Flush any newly gathered trickle ICE candidates to server
      if (_phase != _CallPhase.incoming && _phase != _CallPhase.initializing) {
        final localIce = rtcDrainLocalIce();
        if (localIce.isNotEmpty) {
          await auth.sendVoiceCallIce(
            callId: _callId!,
            candidates: localIce,
            adminCode: widget.adminCode,
          );
        }
      }

      // 2. Fetch latest call record from signaling server
      final call = await auth.fetchVoiceCall(
        _callId!,
        adminCode: widget.adminCode,
      );
      if (!mounted || call == null) return;

      final status = (call['status'] ?? '').toString().toLowerCase();
      if (status == 'declined' || status == 'ended' || status == 'missed') {
        _pollTimer?.cancel();
        _clockTimer?.cancel();
        stopVoiceRingtone();
        rtcHangup();
        _endedOnServer = true;
        setState(() {
          _phase = _CallPhase.ended;
          _statusNote = status == 'declined'
              ? '${widget.peerTitle} declined the call.'
              : (status == 'missed'
                  ? 'Call timed out with no answer.'
                  : 'Call ended.');
        });
        return;
      }

      if (widget.isCaller) {
        // Apply resident's SDP answer once available
        if (!_answerApplied && call['answer'] is Map) {
          final ans = Map<String, dynamic>.from(call['answer'] as Map);
          final applied = await rtcApplyRemoteAnswer(ans);
          if (applied) {
            _answerApplied = true;
            _answeredBy = (call['answeredBy'] ?? '').toString().trim();
            if (mounted && _phase == _CallPhase.ringing) {
              setState(() {
                _phase = _CallPhase.connecting;
                _statusNote = _answeredBy != null && _answeredBy!.isNotEmpty
                    ? '$_answeredBy answered — connecting audio...'
                    : 'Answered — connecting live audio...';
              });
            }
          }
        }
        final remoteIce = (call['calleeCandidates'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (remoteIce.isNotEmpty) {
          await rtcAddRemoteIce(remoteIce);
        }
      } else if (_phase != _CallPhase.incoming) {
        final remoteIce = (call['callerCandidates'] as List<dynamic>? ?? [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
        if (remoteIce.isNotEmpty) {
          await rtcAddRemoteIce(remoteIce);
        }
      }

      // 3. Check live WebRTC peer connection state
      if (_phase == _CallPhase.connecting || _phase == _CallPhase.connected) {
        final rtcState = rtcGetState();
        final conn = (rtcState['connectionState'] ?? '').toString();
        final ice = (rtcState['iceConnectionState'] ?? '').toString();

        if (conn == 'connected' ||
            ice == 'connected' ||
            ice == 'completed') {
          _iceFailedChecks = 0;
          if (_phase != _CallPhase.connected && mounted) {
            setState(() {
              _phase = _CallPhase.connected;
              _statusNote = _answeredBy != null && _answeredBy!.isNotEmpty
                  ? 'Live Voice Connected with $_answeredBy'
                  : 'Live 2-Way Voice Connected';
            });
          }
        } else if (conn == 'failed' || ice == 'failed') {
          _iceFailedChecks += 1;
          if (_iceFailedChecks >= 2 && mounted) {
            await _finishCall(
              reason: 'ended',
              finalPhase: _CallPhase.failed,
              note:
                  'Audio connection blocked by network firewall. Try Wi-Fi or use Cellular Call fallback.',
            );
          }
        }
      }
    } finally {
      _isPolling = false;
    }
  }

  Future<void> _finishCall({
    required String reason,
    required _CallPhase finalPhase,
    required String note,
  }) async {
    _pollTimer?.cancel();
    _clockTimer?.cancel();
    stopVoiceRingtone();
    rtcHangup();
    if (!_endedOnServer && _callId != null && _callId!.isNotEmpty) {
      _endedOnServer = true;
      final auth = context.read<AuthProvider>();
      await auth.endVoiceCall(
        _callId!,
        reason: reason,
        adminCode: widget.adminCode,
      );
    }
    if (mounted) {
      setState(() {
        _phase = finalPhase;
        _statusNote = note;
      });
    }
  }

  void _toggleMute() {
    final next = rtcSetMuted(!_muted);
    setState(() => _muted = next);
  }

  void _toggleSpeakerLevel() {
    final next = rtcSetLowSpeaker(!_lowSpeaker);
    setState(() => _lowSpeaker = next);
  }

  String _formatDuration(int totalSeconds) {
    final m = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final s = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isFil = context.read<SettingsProvider>().isFilipino;
    final Color accent;
    final IconData statusIcon;
    final String headline;

    switch (_phase) {
      case _CallPhase.initializing:
        accent = AppTheme.primaryAccent;
        statusIcon = Icons.mic_rounded;
        headline = isFil ? 'Inihahanda ang Tawag...' : 'Preparing Voice Call...';
        break;
      case _CallPhase.incoming:
        accent = AppTheme.safeGreen;
        statusIcon = Icons.ring_volume_rounded;
        headline = isFil ? 'Papasok na Tawag' : 'Incoming Rescue Call';
        break;
      case _CallPhase.ringing:
        accent = Colors.tealAccent.shade400;
        statusIcon = Icons.wifi_calling_3_rounded;
        headline = isFil ? 'Tumatawag...' : 'Ringing...';
        break;
      case _CallPhase.connecting:
        accent = Colors.amber.shade300;
        statusIcon = Icons.graphic_eq_rounded;
        headline = isFil ? 'Kumokonekta...' : 'Connecting Audio...';
        break;
      case _CallPhase.connected:
        accent = AppTheme.safeGreen;
        statusIcon = Icons.record_voice_over_rounded;
        headline = _formatDuration(_callSeconds);
        break;
      case _CallPhase.ended:
        accent = Colors.blueGrey.shade300;
        statusIcon = Icons.call_end_rounded;
        headline = isFil ? 'Tapos na ang Tawag' : 'Call Ended';
        break;
      case _CallPhase.failed:
        accent = Colors.red.shade300;
        statusIcon = Icons.mic_off_rounded;
        headline = isFil ? 'Hindi Makakonekta' : 'Call Unavailable';
        break;
    }

    final isLive = _phase == _CallPhase.ringing ||
        _phase == _CallPhase.connecting ||
        _phase == _CallPhase.connected;
    final isTerminal =
        _phase == _CallPhase.ended || _phase == _CallPhase.failed;

    return Dialog(
      backgroundColor: const Color(0xFF0F1E34),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: accent.withAlpha(110), width: 1.4),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: accent.withAlpha(32),
                  borderRadius: BorderRadius.circular(99),
                  border: Border.all(color: accent.withAlpha(90)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.wifi_calling_3_rounded, size: 13, color: accent),
                    const SizedBox(width: 5),
                    Text(
                      'IN-APP VOICE (FREE • WEBRTC)',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.4,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Container(
                width: 78,
                height: 78,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: accent.withAlpha(36),
                  border: Border.all(color: accent.withAlpha(140), width: 2),
                ),
                child: Icon(statusIcon, size: 36, color: accent),
              ),
              const SizedBox(height: 14),
              Text(
                widget.peerTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                headline,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: _phase == _CallPhase.connected ? 22 : 15,
                  fontWeight: FontWeight.w800,
                  color: accent,
                  letterSpacing: _phase == _CallPhase.connected ? 1.2 : 0,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _statusNote,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Colors.white70,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 22),

              // Controls by Phase
              if (_phase == _CallPhase.incoming)
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.dangerRed,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                        ),
                        icon: const Icon(Icons.call_end_rounded, size: 20),
                        label: Text(
                          isFil ? 'Tanggihan' : 'Decline',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        onPressed: () async {
                          await _finishCall(
                            reason: 'declined',
                            finalPhase: _CallPhase.ended,
                            note: 'Call declined.',
                          );
                          if (context.mounted) Navigator.pop(context);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppTheme.safeGreen,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 20),
                        label: Text(
                          isFil ? 'Sagutin' : 'Answer',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        onPressed: _acceptIncomingCall,
                      ),
                    ),
                  ],
                )
              else if (isLive || _phase == _CallPhase.initializing)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isLive) ...[
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _muted
                                    ? Colors.amber.shade200
                                    : Colors.white,
                                side: BorderSide(
                                  color: _muted
                                      ? Colors.amber.shade300
                                      : Colors.white38,
                                ),
                                minimumSize: const Size(0, 44),
                              ),
                              icon: Icon(
                                _muted
                                    ? Icons.mic_off_rounded
                                    : Icons.mic_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _muted
                                    ? (isFil ? 'Naka-Mute' : 'Unmute')
                                    : (isFil ? 'I-Mute' : 'Mute'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: _toggleMute,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: _lowSpeaker
                                    ? Colors.tealAccent
                                    : Colors.white,
                                side: BorderSide(
                                  color: _lowSpeaker
                                      ? Colors.tealAccent
                                      : Colors.white38,
                                ),
                                minimumSize: const Size(0, 44),
                              ),
                              icon: Icon(
                                _lowSpeaker
                                    ? Icons.volume_down_rounded
                                    : Icons.volume_up_rounded,
                                size: 18,
                              ),
                              label: Text(
                                _lowSpeaker
                                    ? (isFil ? 'Mahina' : 'Low Vol')
                                    : (isFil ? 'Malakas' : 'Speaker'),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: _toggleSpeakerLevel,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                    ],
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.dangerRed,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 48),
                      ),
                      icon: const Icon(Icons.call_end_rounded, size: 20),
                      label: Text(
                        isFil ? 'Tapusin ang Tawag' : 'End Call',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      onPressed: () async {
                        await _finishCall(
                          reason: 'ended',
                          finalPhase: _CallPhase.ended,
                          note: 'Call ended.',
                        );
                        if (context.mounted) Navigator.pop(context);
                      },
                    ),
                  ],
                )
              else if (isTerminal)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.isCaller &&
                        widget.peerPhone != null &&
                        widget.peerPhone!.isNotEmpty) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.tealAccent,
                          side: BorderSide(
                            color: Colors.tealAccent.withAlpha(120),
                          ),
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(Icons.call_rounded, size: 17),
                        label: Text(
                          'Cellular Fallback (${widget.peerPhone})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        onPressed: () {
                          final hostContext = Navigator.of(context).context;
                          final emergency = context.read<EmergencyProvider>();
                          final phone = widget.peerPhone!;
                          final title = widget.peerTitle;
                          Navigator.pop(context);
                          if (hostContext.mounted) {
                            ActionFeedback.callWithFeedback(
                              hostContext,
                              emergency,
                              phone,
                              title,
                            );
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white12,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 44),
                      ),
                      onPressed: () => Navigator.pop(context),
                      child: Text(
                        isFil ? 'Isara' : 'Close',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
