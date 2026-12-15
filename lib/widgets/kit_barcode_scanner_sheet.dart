import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../data/default_kit_items.dart';
import '../data/ph_barcode_catalog.dart';
import '../models/kit_item.dart';
import '../providers/kit_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/app_strings.dart';
import '../utils/app_theme.dart';
import '../utils/pwa_bridge.dart';

/// Fast Go-Bag Barcode Scanner & 1-Tap Quick-Pack Sheet.
/// Supports real rear-camera barcode scanning (Chrome/Android/Edge BarcodeDetector)
/// plus instant manual barcode/brand lookup and 1-tap Philippine grocery presets.
class KitBarcodeScannerSheet extends StatefulWidget {
  const KitBarcodeScannerSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const KitBarcodeScannerSheet(),
    );
  }

  @override
  State<KitBarcodeScannerSheet> createState() => _KitBarcodeScannerSheetState();
}

class _KitBarcodeScannerSheetState extends State<KitBarcodeScannerSheet> {
  final TextEditingController _codeCtrl = TextEditingController();
  final TextEditingController _customNameCtrl = TextEditingController();
  bool _isScanning = false;
  String? _statusMessage;
  bool _statusIsError = false;
  ScannedKitProduct? _resolved;
  KitCategory _selectedCategory = KitCategory.waterAndFood;
  int _addQty = 1;
  int _packedThisSession = 0;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _customNameCtrl.dispose();
    super.dispose();
  }

  void _lookupInput(String raw, bool isFil) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _resolved = null;
        _statusMessage = null;
      });
      return;
    }
    final match = PhBarcodeCatalog.lookup(trimmed);
    setState(() {
      _resolved = match;
      _addQty = 1;
      if (match != null) {
        _selectedCategory = match.category;
        _customNameCtrl.text = match.localizedName(isFil);
        _statusIsError = false;
        _statusMessage = match.isExactMatch
            ? (isFil
                ? 'Nakilala ang item! I-tap ang "Idagdag sa Go-Bag" sa ibaba.'
                : 'Product recognized! Tap "Pack into Go-Bag" below.')
            : (isFil
                ? 'Na-detect ang barcode (${match.barcode}). Pumili ng kategorya o ilagay ang pangalan.'
                : 'Barcode detected (${match.barcode}). Confirm name & category to pack.');
      } else {
        _statusIsError = false;
        _statusMessage = isFil
            ? 'Mag-type ng barcode (hal. 4800010075014) o pangalan ng brand (tuna, wilkins, biogesic).'
            : 'Type any barcode (e.g. 4800010075014) or brand name (tuna, wilkins, biogesic).';
      }
    });
  }

  Future<void> _launchCameraScanner(bool isFil) async {
    if (_isScanning) return;
    setState(() {
      _isScanning = true;
      _statusMessage = null;
      _statusIsError = false;
    });

    final result = await scanBarcodeWithCamera(
      title: isFil ? 'I-scan ang Barcode ng Gamit' : 'Scan Go-Bag Item Barcode',
      hint: isFil
          ? 'Itutok ang camera sa barcode ng de-lata, tubig, o gamot'
          : 'Point camera at any grocery, water, or pharmacy barcode',
      cancelLabel: isFil ? 'Kanselahin / Mag-type' : 'Cancel / Type Manually',
    );

    if (!mounted) return;
    setState(() => _isScanning = false);

    if (result.ok && result.code.isNotEmpty) {
      _codeCtrl.text = result.code;
      _lookupInput(result.code, isFil);
      return;
    }

    if (result.error == 'cancelled') return;

    final String msg;
    switch (result.error) {
      case 'permission_denied':
        msg = isFil
            ? 'Hindi pinayagan ang camera. I-allow ang camera sa browser o gamitin ang 1-Tap Quick-Pack sa ibaba.'
            : 'Camera permission was blocked. Allow camera access or use 1-Tap Quick-Pack below.';
        break;
      case 'unsupported_detector':
        msg = isFil
            ? 'Hindi suportado ng browser na ito ang live barcode camera (hal. iOS Safari). Mag-type ng barcode/brand o gamitin ang 1-Tap Quick-Pack!'
            : 'Live barcode camera is not supported in this browser (e.g., iOS Safari). Type a barcode/brand or use 1-Tap Quick-Pack below!';
        break;
      default:
        msg = isFil
            ? 'Walang nakitang camera sa device na ito. Gamitin ang 1-Tap Quick-Pack o mag-type ng barcode sa ibaba.'
            : 'No camera detected on this device. Use 1-Tap Quick-Pack or enter a barcode below.';
        break;
    }
    setState(() {
      _statusIsError = true;
      _statusMessage = msg;
    });
  }

  void _commitResolvedProduct(KitProvider kit, bool isFil) {
    final prod = _resolved;
    if (prod == null) return;
    final name = _customNameCtrl.text.trim().isEmpty
        ? prod.localizedName(isFil)
        : _customNameCtrl.text.trim();
    final res = kit.quickPackOrAddFromScan(
      matchedItemId: prod.matchedItemId,
      name: name,
      category: _selectedCategory,
      unit: prod.unit,
      addQty: _addQty,
      defaultTarget: prod.defaultTarget,
      shelfLifeDays: prod.shelfLifeDays,
      notes: prod.barcode.isNotEmpty ? 'Barcode: ${prod.barcode}' : '',
    );
    setState(() {
      _packedThisSession++;
      _resolved = null;
      _codeCtrl.clear();
      _customNameCtrl.clear();
      _statusIsError = false;
      _statusMessage = isFil
          ? 'Naidagdag +$_addQty sa "${localizedKitItemName(res.item, true)}" (${res.item.quantity}/${res.item.targetQuantity} ${res.item.unit})!'
          : 'Packed +$_addQty into "${res.item.name}" (${res.item.quantity}/${res.item.targetQuantity} ${res.item.unit})!';
    });
  }

  void _quickPackPreset(KitProvider kit, QuickPackPreset preset, bool isFil) {
    final res = kit.quickPackOrAddFromScan(
      matchedItemId: preset.matchedItemId,
      name: preset.localizedLabel(isFil),
      category: preset.category,
      unit: preset.unit,
      addQty: preset.addQty,
      shelfLifeDays: preset.shelfLifeDays,
    );
    setState(() {
      _packedThisSession++;
      _statusIsError = false;
      _statusMessage = isFil
          ? 'Na-pack ang ${preset.localizedLabel(true)} (${res.item.quantity}/${res.item.targetQuantity} ${res.item.unit})!'
          : 'Packed ${preset.localizedLabel(false)} (${res.item.quantity}/${res.item.targetQuantity} ${res.item.unit})!';
    });
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.watch<KitProvider>();
    final settings = context.watch<SettingsProvider>();
    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;
    final s = AppStrings(isFil);
    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final cameraSupported = supportsCameraBarcodeScanner();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          4,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 18,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(9),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryAccent
                              .withAlpha(isDark ? 55 : 22),
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Icon(
                          Icons.qr_code_scanner_rounded,
                          color: isDark
                              ? Colors.lightBlue.shade200
                              : AppTheme.primaryNavy,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isFil
                                  ? 'Go-Bag Scanner at Mabilisang Input'
                                  : 'Go-Bag Scanner & Quick-Pack',
                              style: TextStyle(
                                fontSize: 16.5,
                                fontWeight: FontWeight.w800,
                                color: headingColor,
                              ),
                            ),
                            Text(
                              isFil
                                  ? 'I-scan ang barcode o 1-tap para magdagdag agad'
                                  : 'Scan product barcodes or 1-tap essentials to pack fast',
                              style: TextStyle(fontSize: 12.5, color: subtleText),
                            ),
                          ],
                        ),
                      ),
                      if (_packedThisSession > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.safeGreen.withAlpha(isDark ? 55 : 24),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            '+$_packedThisSession',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: isDark
                                  ? Colors.green.shade200
                                  : AppTheme.safeGreen,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Primary Camera Barcode Scanner Button
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.primaryNavy,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 48),
                      ),
                      icon: _isScanning
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.camera_alt_rounded, size: 20),
                      label: Text(
                        isFil
                            ? (cameraSupported
                                ? 'Buksan ang Camera Barcode Scanner'
                                : 'Subukan ang Camera Scanner')
                            : (cameraSupported
                                ? 'Open Live Camera Barcode Scanner'
                                : 'Launch Camera Barcode Scanner'),
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      onPressed: _isScanning
                          ? null
                          : () => _launchCameraScanner(isFil),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Manual Barcode or PH Brand Instant Lookup
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeCtrl,
                          style: const TextStyle(fontSize: 14),
                          textInputAction: TextInputAction.search,
                          onSubmitted: (v) => _lookupInput(v, isFil),
                          onChanged: (v) {
                            if (v.trim().length >= 3) {
                              _lookupInput(v, isFil);
                            } else if (_resolved != null) {
                              setState(() => _resolved = null);
                            }
                          },
                          decoration: InputDecoration(
                            isDense: true,
                            prefixIcon:
                                const Icon(Icons.qr_code_2_rounded, size: 19),
                            hintText: isFil
                                ? 'Barcode (480...) o brand (tuna, wilkins, biogesic)'
                                : 'Barcode (480...) or brand (tuna, wilkins, biogesic)',
                            suffixIcon: _codeCtrl.text.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear, size: 18),
                                    onPressed: () {
                                      _codeCtrl.clear();
                                      setState(() {
                                        _resolved = null;
                                        _statusMessage = null;
                                      });
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),

                  if (_statusMessage != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: (_statusIsError
                                ? AppTheme.warningAmber
                                : AppTheme.safeGreen)
                            .withAlpha(isDark ? 42 : 18),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: (_statusIsError
                                  ? AppTheme.warningAmber
                                  : AppTheme.safeGreen)
                              .withAlpha(110),
                        ),
                      ),
                      child: Text(
                        _statusMessage!,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _statusIsError
                              ? (isDark
                                  ? Colors.amber.shade200
                                  : const Color(0xFF92400E))
                              : (isDark
                                  ? Colors.green.shade200
                                  : AppTheme.safeGreen),
                        ),
                      ),
                    ),
                  ],

                  // Resolved Scanned Product Confirmation Card
                  if (_resolved != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.darkElevated
                            : const Color(0xFFF0F9FF),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: AppTheme.primaryAccent.withAlpha(130),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                _resolved!.isExactMatch
                                    ? Icons.verified_rounded
                                    : Icons.qr_code_2_rounded,
                                size: 18,
                                color: AppTheme.safeGreen,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _resolved!.isExactMatch
                                      ? (isFil
                                          ? 'Nakilala sa PH Catalog (${_resolved!.barcode})'
                                          : 'Matched PH Supply (${_resolved!.barcode})')
                                      : (_resolved!.isPhilippineGs1
                                          ? (isFil
                                              ? 'Philippine GS1 Barcode (${_resolved!.barcode})'
                                              : 'Philippine GS1 Product (${_resolved!.barcode})')
                                          : 'Barcode ${_resolved!.barcode}'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.lightBlue.shade200
                                        : AppTheme.primaryNavy,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (!_resolved!.isExactMatch) ...[
                            const SizedBox(height: 8),
                            Text(
                              isFil
                                  ? '1-Tap Itugma sa Go-Bag Item:'
                                  : '1-Tap Quick-Link to Go-Bag Essential:',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: subtleText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: PhBarcodeCatalog.quickPresets
                                  .take(6)
                                  .map(
                                    (preset) => ActionChip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(
                                        preset.localizedLabel(isFil),
                                        style: const TextStyle(fontSize: 11.5),
                                      ),
                                      onPressed: () {
                                        final res = kit.quickPackOrAddFromScan(
                                          matchedItemId: preset.matchedItemId,
                                          name: preset.localizedLabel(isFil),
                                          category: preset.category,
                                          unit: preset.unit,
                                          addQty: _addQty,
                                          shelfLifeDays: preset.shelfLifeDays,
                                          notes:
                                              'Barcode: ${_resolved!.barcode}',
                                        );
                                        setState(() {
                                          _packedThisSession++;
                                          _resolved = null;
                                          _codeCtrl.clear();
                                          _customNameCtrl.clear();
                                          _statusIsError = false;
                                          _statusMessage = isFil
                                              ? 'Na-pack +$_addQty sa "${localizedKitItemName(res.item, true)}" (${res.item.quantity}/${res.item.targetQuantity} ${res.item.unit})!'
                                              : 'Packed +$_addQty into "${res.item.name}" (${res.item.quantity}/${res.item.targetQuantity} ${res.item.unit})!';
                                        });
                                      },
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          const SizedBox(height: 8),
                          TextField(
                            controller: _customNameCtrl,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              labelText: isFil ? 'Pangalan ng Gamit' : 'Item Name',
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: DropdownButtonFormField<KitCategory>(
                                  key: ValueKey(_selectedCategory),
                                  initialValue: _selectedCategory,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    isDense: true,
                                    labelText: isFil ? 'Kategorya' : 'Category',
                                  ),
                                  items: KitCategory.values
                                      .map(
                                        (cat) => DropdownMenuItem(
                                          value: cat,
                                          child: Text(
                                            s.categoryName(cat),
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(fontSize: 13),
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: (cat) {
                                    if (cat != null) {
                                      setState(() => _selectedCategory = cat);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: 8),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(
                                      Icons.remove_circle_outline,
                                      size: 20,
                                    ),
                                    onPressed: _addQty > 1
                                        ? () => setState(() => _addQty--)
                                        : null,
                                  ),
                                  Text(
                                    '+$_addQty',
                                    style: const TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                      Icons.add_circle_outline,
                                      size: 20,
                                    ),
                                    onPressed: () =>
                                        setState(() => _addQty++),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppTheme.safeGreen,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 44),
                              ),
                              icon: const Icon(Icons.check_rounded, size: 18),
                              label: Text(
                                isFil
                                    ? 'Idagdag sa Go-Bag (+$_addQty ${_resolved!.unit})'
                                    : 'Pack into Go-Bag (+$_addQty ${_resolved!.unit})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              onPressed: () =>
                                  _commitResolvedProduct(kit, isFil),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 16),
                  Text(
                    isFil
                        ? '1-Tap Mabilisang Pag-impake (PH Essentials)'
                        : '1-Tap Quick-Pack Essentials (No Typing Needed)',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: PhBarcodeCatalog.quickPresets.map((preset) {
                      return ActionChip(
                        avatar: Icon(
                          Icons.add_circle_outline_rounded,
                          size: 16,
                          color: isDark
                              ? Colors.lightBlue.shade200
                              : AppTheme.primaryNavy,
                        ),
                        label: Text(
                          preset.localizedLabel(isFil),
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: () => _quickPackPreset(kit, preset, isFil),
                      );
                    }).toList(),
                  ),

                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(isFil ? 'Tapos Na' : 'Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
