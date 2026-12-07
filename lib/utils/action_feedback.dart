import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../providers/emergency_provider.dart';
import '../providers/settings_provider.dart';
import 'app_theme.dart';

class ActionFeedback {
  static bool get _isDesktopWeb {
    if (!kIsWeb) return false;
    return defaultTargetPlatform != TargetPlatform.android &&
        defaultTargetPlatform != TargetPlatform.iOS;
  }

  static Future<void> callWithFeedback(
    BuildContext context,
    EmergencyProvider emergency,
    String phoneNumber,
    String label,
  ) async {
    final isFil = _readIsFil(context);
    if (_isDesktopWeb) {
      if (!context.mounted) return;
      _showFallbackDialog(
        context: context,
        title: isFil ? 'Tawagan: $label' : 'Call $label',
        detailLabel: isFil ? 'Numero ng Telepono' : 'Contact Number',
        valueToCopy: phoneNumber,
        explanation: isFil
            ? 'Para tumawag diretso mula sa laptop, i-connect ang telepono sa Windows Phone Link (i-set bilang default TEL app) o macOS Continuity — o kopyahin ang numero:'
            : 'To call directly from this laptop, pair your phone with Windows Phone Link (default TEL app) or macOS Continuity — or copy the number to dial:',
        isFil: isFil,
        retryActionLabel: isFil ? 'Phone Link / Call App' : 'Phone Link / Call App',
        onRetryLaunch: () => emergency.makePhoneCall(phoneNumber),
      );
      return;
    }

    final launched = await emergency.makePhoneCall(phoneNumber);
    if (!launched && context.mounted) {
      _showFallbackDialog(
        context: context,
        title: isFil ? 'Tawagan: $label' : 'Dial $label',
        detailLabel: isFil ? 'Numero ng Hotline' : 'Hotline Number',
        valueToCopy: phoneNumber,
        explanation: isFil
            ? 'Hindi mabuksan ng browser ang phone dialer. Kopyahin ang numero sa ibaba para i-dial:'
            : 'Your current device or browser cannot launch a direct cellular call. Copy the number below to dial manually:',
        isFil: isFil,
      );
    }
  }

  static Future<void> smsWithFeedback(
    BuildContext context,
    EmergencyProvider emergency,
    String phoneNumber,
    String message,
  ) async {
    final isFil = _readIsFil(context);
    if (_isDesktopWeb) {
      if (!context.mounted) return;
      _showFallbackDialog(
        context: context,
        title: isFil ? 'Emergency SMS ($phoneNumber)' : 'Send SMS ($phoneNumber)',
        detailLabel: isFil ? 'Padadalhan: $phoneNumber' : 'Recipient: $phoneNumber',
        valueToCopy: message,
        explanation: isFil
            ? 'Mag-text mula sa laptop gamit ang Windows Phone Link / SMS App, o buksan ang Google Messages Web (awtomatikong kokopyahin ang mensahe):'
            : 'Send from your laptop via Windows Phone Link / SMS App, or open Google Messages Web (automatically copies the message below):',
        isFil: isFil,
        retryActionLabel: isFil ? 'Phone Link / SMS App' : 'Phone Link / SMS App',
        onRetryLaunch: () => emergency.sendEmergencySms(
          phoneNumber: phoneNumber,
          message: message,
        ),
        secondaryActionLabel: isFil ? 'Messages Web' : 'Messages Web',
        onSecondaryAction: () async {
          await Clipboard.setData(ClipboardData(text: message));
          final webUri = Uri.parse('https://messages.google.com/web');
          try {
            await launchUrl(webUri, mode: LaunchMode.externalApplication);
          } catch (_) {}
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                backgroundColor: AppTheme.safeGreen,
                content: Text(
                  isFil
                      ? 'Nakopya ang mensahe! I-paste at ipadala kay $phoneNumber sa Google Messages Web.'
                      : 'Message copied! Paste & send to $phoneNumber in Google Messages Web.',
                ),
              ),
            );
          }
        },
      );
      return;
    }

    final launched = await emergency.sendEmergencySms(
      phoneNumber: phoneNumber,
      message: message,
    );
    if (!launched && context.mounted) {
      _showFallbackDialog(
        context: context,
        title: 'Emergency SMS Text',
        detailLabel: isFil ? 'Padadalhan: $phoneNumber' : 'Recipient: $phoneNumber',
        valueToCopy: message,
        explanation: isFil
            ? 'Hindi mabuksan ng browser ang SMS app. Kopyahin ang emergency message sa ibaba:'
            : 'Your browser cannot open an SMS app directly. Copy the emergency message below to send via Messenger or SMS:',
        isFil: isFil,
      );
    }
  }

  static Future<void> openMapWithFeedback(
    BuildContext context,
    EmergencyProvider emergency,
    double lat,
    double lng,
    String label,
  ) async {
    final isFil = _readIsFil(context);
    final launched = await emergency.openMapLocation(lat, lng, label);
    if (!launched && context.mounted) {
      final coords = '$lat, $lng';
      _showFallbackDialog(
        context: context,
        title: label,
        detailLabel: isFil ? 'Offline GPS Coordinates' : 'Offline GPS Coordinates',
        valueToCopy: coords,
        explanation: isFil
            ? 'Hindi mabuksan ang external maps (maaaring offline). Gamitin ang mapa sa app o kopyahin ang GPS coordinates:'
            : 'External maps could not be opened (you may be offline). Use the in-app map or copy the GPS coordinates:',
        isFil: isFil,
      );
    }
  }

  static bool _readIsFil(BuildContext context) {
    try {
      return context.read<SettingsProvider>().isFilipino;
    } catch (_) {
      return false;
    }
  }

  static void _showFallbackDialog({
    required BuildContext context,
    required String title,
    required String detailLabel,
    required String valueToCopy,
    required String explanation,
    required bool isFil,
    String? retryActionLabel,
    Future<bool> Function()? onRetryLaunch,
    String? secondaryActionLabel,
    Future<void> Function()? onSecondaryAction,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bodyColor = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final boxBg = isDark ? AppTheme.darkElevated : AppTheme.surfaceBg;
    final boxBorder = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;
    final valueColor = isDark ? Colors.white : AppTheme.darkSlate;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          title,
          style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  explanation,
                  style: TextStyle(fontSize: 13, color: bodyColor, height: 1.4),
                ),
                const SizedBox(height: 12),
                Text(
                  detailLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: bodyColor,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: boxBg,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: boxBorder),
                  ),
                  child: SelectableText(
                    valueToCopy,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                      color: valueColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isFil ? 'Isara' : 'Close'),
          ),
          if (secondaryActionLabel != null && onSecondaryAction != null)
            OutlinedButton.icon(
              icon: const Icon(Icons.open_in_new_rounded, size: 15),
              onPressed: () async {
                Navigator.pop(ctx);
                await onSecondaryAction();
              },
              label: Text(secondaryActionLabel),
            ),
          if (retryActionLabel != null && onRetryLaunch != null)
            OutlinedButton.icon(
              icon: const Icon(Icons.phonelink_ring_rounded, size: 15),
              onPressed: () async {
                Navigator.pop(ctx);
                await onRetryLaunch();
              },
              label: Text(retryActionLabel),
            ),
          FilledButton.icon(
            icon: const Icon(Icons.copy_rounded, size: 16),
            label: Text(isFil ? 'Kopyahin' : 'Copy'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: valueToCopy));
              Navigator.pop(ctx);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: AppTheme.safeGreen,
                    content: Text(
                      isFil ? 'Nakopya sa clipboard!' : 'Copied to clipboard!',
                    ),
                  ),
                );
              }
            },
          ),
        ],
      ),
    );
  }
}
