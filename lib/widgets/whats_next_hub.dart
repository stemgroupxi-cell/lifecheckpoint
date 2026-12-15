import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import '../data/default_kit_items.dart';
import '../data/kit_budget_catalog.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/kit_provider.dart';
import '../providers/settings_provider.dart';
import '../screens/account_sync_screen.dart';
import '../utils/app_theme.dart';

/// Standout "What's Next?" Post-Reminder Action Hub:
/// Closes the loop after expiration/missing Go-Bag alerts with 3 real actions:
/// 1. Eat & Rotate (Zero-Waste FIFO) for near-expiry food/water
/// 2. Budget-Matched Restock Shopping List (₱)
/// 3. Request Manila LGU / Barangay Kit Replenishment Support (RA 10121 Sec. 21)
class WhatsNextHubCard extends StatefulWidget {
  const WhatsNextHubCard({super.key});

  @override
  State<WhatsNextHubCard> createState() => _WhatsNextHubCardState();
}

class _WhatsNextHubCardState extends State<WhatsNextHubCard> {
  static const List<String> _manilaDistricts = [
    'Tondo',
    'Sampaloc',
    'Ermita / Malate',
    'Paco / San Andres',
    'Santa Cruz / Quiapo',
    'Binondo / San Nicolas',
    'Santa Mesa / Pandacan',
    'Port Area / Intramuros',
  ];

  List<Map<String, dynamic>> _requests = const [];
  bool _loadingRequests = false;
  bool _loadedOnce = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loadedOnce) {
      _loadedOnce = true;
      _loadRequests();
    }
  }

  Future<void> _loadRequests() async {
    final auth = context.read<AuthProvider>();
    if (!auth.isAuthenticated || auth.isAdmin) return;
    setState(() => _loadingRequests = true);
    final list = await auth.fetchHouseholdKitAssistance();
    if (!mounted) return;
    setState(() {
      _requests = list;
      _loadingRequests = false;
    });
  }

  Color _statusColor(String status, bool isDark) {
    switch (status) {
      case 'ready_for_pickup':
        return isDark ? Colors.tealAccent : Colors.teal.shade700;
      case 'approved':
        return isDark ? Colors.lightBlue.shade200 : AppTheme.primaryAccent;
      case 'fulfilled':
        return AppTheme.safeGreen;
      case 'declined':
        return AppTheme.dangerRed;
      default:
        return AppTheme.warningAmber;
    }
  }

  String _statusLabel(String status, bool isFil) {
    switch (status) {
      case 'ready_for_pickup':
        return isFil ? 'Handa nang Kunin' : 'Ready for Pickup';
      case 'approved':
        return isFil ? 'Aprubado' : 'Approved';
      case 'fulfilled':
        return isFil ? 'Naibigay Na' : 'Fulfilled';
      case 'declined':
        return isFil ? 'Tinanggihan' : 'Declined';
      default:
        return isFil ? 'Naghihintay (Pending)' : 'Pending Review';
    }
  }

  void _openLguAssistanceSheet(
    BuildContext context,
    KitProvider kit,
    AuthProvider auth,
    bool isDark,
    bool isFil,
  ) {
    if (!auth.isAuthenticated) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            isFil
                ? 'Mag-sign In para sa Barangay Kit Request'
                : 'Sign In for Barangay / LGU Kit Support',
          ),
          content: Text(
            isFil
                ? 'Kailangan naka-sign in ang iyong household upang matanggap ng Manila DRRMO / Barangay ang iyong request at makapagpadala ng abiso kung kailan kukunin ang suplay.'
                : 'Sign in with your household account so Manila DRRMO / your Barangay DRRM Committee can verify your request and send pickup instructions.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isFil ? 'Mamaya Na' : 'Later'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AccountSyncScreen()),
                );
              },
              child: Text(isFil ? 'Mag-sign In' : 'Sign In'),
            ),
          ],
        ),
      );
      return;
    }

    final emergency = context.read<EmergencyProvider>();
    final defaultItems = <String>{
      ...kit.expiredItems.map((e) => e.name),
      ...kit.missingItems.take(6).map((e) => e.name),
    };
    if (defaultItems.isEmpty) {
      defaultItems.addAll([
        'Drinking Water (1L bottles)',
        'Easy-Open Canned Goods',
        'First Aid & Paracetamol',
      ]);
    }
    final availableOptions = <String>{
      ...defaultItems,
      ...kit.allItems.take(10).map((e) => e.name),
    }.toList();
    final selectedItems = Set<String>.from(defaultItems);

    String selectedDistrict = _manilaDistricts.first;
    final barangayCtrl = TextEditingController(
      text: emergency.emergencyPlan.homeAddress.trim(),
    );
    final rawPhone = (auth.phoneNumber ?? '').replaceAll(RegExp(r'\D'), '');
    final phoneCtrl = TextEditingController(
      text: rawPhone.length > 11 ? rawPhone.substring(0, 11) : rawPhone,
    );
    final notesCtrl = TextEditingController(
      text: kit.householdProfile.seniors > 0 || kit.householdProfile.infants > 0
          ? (isFil
              ? 'May kasamang senior/sanggol sa aming pamilya (${kit.householdProfile.totalPeople} miyembro).'
              : 'Household of ${kit.householdProfile.totalPeople} including senior/infant member(s).')
          : '',
    );
    String? formError;
    bool submitting = false;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              18,
              4,
              18,
              MediaQuery.viewInsetsOf(ctx).bottom + 18,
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
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryAccent
                                  .withAlpha(isDark ? 55 : 22),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              Icons.account_balance_rounded,
                              color: isDark
                                  ? Colors.lightBlue.shade200
                                  : AppTheme.primaryNavy,
                              size: 21,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isFil
                                      ? 'Humiling ng Suplay sa Manila LGU / Barangay'
                                      : 'Request Manila LGU / Barangay Kit Support',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  isFil
                                      ? 'RA 10121 Sec. 21 (5% LDRRMF) • Manila DRRMO & BDRRMC'
                                      : 'RA 10121 Sec. 21 (5% LDRRMF) • Manila DRRMO & BDRRMC',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: isDark
                                        ? Colors.white70
                                        : AppTheme.mutedSlate,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey(selectedDistrict),
                        initialValue: selectedDistrict,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText:
                              isFil ? 'Distrito sa Maynila' : 'Manila District',
                          prefixIcon:
                              const Icon(Icons.location_city_outlined, size: 19),
                        ),
                        items: _manilaDistricts
                            .map(
                              (d) => DropdownMenuItem(value: d, child: Text(d)),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setSheetState(() => selectedDistrict = v);
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: barangayCtrl,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: isFil
                              ? 'Barangay at Tirahan *'
                              : 'Barangay & Address *',
                          hintText: 'e.g. Brgy. 659, Ermita, Manila',
                          prefixIcon:
                              const Icon(Icons.home_outlined, size: 19),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phoneCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(11),
                        ],
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: isFil
                              ? 'Mobile Number (11 digits)'
                              : 'Callback Mobile (11 digits)',
                          hintText: '09171234567',
                          prefixIcon:
                              const Icon(Icons.phone_outlined, size: 19),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isFil
                            ? 'Mga Kailangang Suplay (${selectedItems.length} napili):'
                            : 'Supplies Needed (${selectedItems.length} selected):',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: availableOptions.map((itemName) {
                          final matched = kit.allItems
                              .where((k) => k.name == itemName)
                              .toList();
                          final display = matched.isNotEmpty
                              ? localizedKitItemName(matched.first, isFil)
                              : itemName;
                          final sel = selectedItems.contains(itemName);
                          return FilterChip(
                            selected: sel,
                            label: Text(
                              display,
                              style: const TextStyle(fontSize: 12),
                            ),
                            onSelected: (v) {
                              setSheetState(() {
                                if (v) {
                                  selectedItems.add(itemName);
                                } else {
                                  selectedItems.remove(itemName);
                                }
                              });
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 2,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: isFil
                              ? 'Karagdagang Detalye (hal. senior, PWD, low-income)'
                              : 'Household Context (e.g. senior, infant, PWD, budget tier)',
                        ),
                      ),
                      if (formError != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          formError!,
                          style: const TextStyle(
                            color: AppTheme.dangerRed,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppTheme.primaryNavy,
                            foregroundColor: Colors.white,
                            minimumSize: const Size(0, 48),
                          ),
                          icon: submitting
                              ? const SizedBox(
                                  width: 17,
                                  height: 17,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.send_rounded, size: 18),
                          label: Text(
                            isFil
                                ? 'Ipadala sa Manila DRRMO / Barangay'
                                : 'Submit to Manila DRRMO / Barangay',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onPressed: submitting
                              ? null
                              : () async {
                                  final brgy = barangayCtrl.text.trim();
                                  final phone = phoneCtrl.text.trim();
                                  if (brgy.length < 2) {
                                    setSheetState(() {
                                      formError = isFil
                                          ? 'Pakilagay ang iyong Barangay sa Maynila.'
                                          : 'Please enter your Manila Barangay.';
                                    });
                                    return;
                                  }
                                  if (phone.isNotEmpty &&
                                      !RegExp(r'^09\d{9}$').hasMatch(phone)) {
                                    setSheetState(() {
                                      formError = isFil
                                          ? 'Maglagay ng 11-digit PH mobile (09XXXXXXXXX).'
                                          : 'Enter a valid 11-digit PH mobile (09XXXXXXXXX).';
                                    });
                                    return;
                                  }
                                  if (selectedItems.isEmpty) {
                                    setSheetState(() {
                                      formError = isFil
                                          ? 'Pumili ng kahit isang gamit na kailangan.'
                                          : 'Select at least one needed supply.';
                                    });
                                    return;
                                  }
                                  setSheetState(() {
                                    submitting = true;
                                    formError = null;
                                  });
                                  final res =
                                      await auth.submitKitAssistanceRequest(
                                    district: selectedDistrict,
                                    barangay: brgy,
                                    contactPhone: phone,
                                    budgetTier: kit.budgetTier.name,
                                    requestedItems: selectedItems.toList(),
                                    notes: notesCtrl.text.trim(),
                                  );
                                  if (!ctx.mounted) return;
                                  if (!res.ok) {
                                    setSheetState(() {
                                      submitting = false;
                                      formError = res.error;
                                    });
                                    return;
                                  }
                                  Navigator.pop(ctx);
                                  if (res.request != null && mounted) {
                                    setState(() {
                                      _requests = [res.request!, ..._requests];
                                    });
                                  }
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        backgroundColor: AppTheme.safeGreen,
                                        content: Text(
                                          res.queuedOffline
                                              ? (isFil
                                                  ? 'Nai-save offline! Ipapadala sa Manila DRRMO pagbalik ng signal.'
                                                  : 'Saved offline! Will send to Manila DRRMO when signal returns.')
                                              : (isFil
                                                  ? 'Naipadala ang request sa Manila DRRMO / Barangay!'
                                                  : 'Request sent to Manila DRRMO / Barangay portal!'),
                                        ),
                                      ),
                                    );
                                  }
                                },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 350), () {
        barangayCtrl.dispose();
        phoneCtrl.dispose();
        notesCtrl.dispose();
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.watch<KitProvider>();
    final auth = context.watch<AuthProvider>();
    final settings = context.watch<SettingsProvider>();
    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;
    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;

    final soonCount = kit.expiringSoonItemsCount;
    final expiredCount = kit.expiredItemsCount;
    final remainingPhp = kit.estimatedRemainingCostPhp;

    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: AppTheme.primaryAccent.withAlpha(isDark ? 110 : 80),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryAccent.withAlpha(isDark ? 72 : 22),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.auto_awesome_rounded,
                    size: 20,
                    color: isDark
                        ? const Color(0xFF93C5FD)
                        : AppTheme.primaryNavy,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isFil
                            ? 'Ano ang Susunod na Gagawin? (Action Hub)'
                            : "What's Next? Close the Go-Bag Loop",
                        style: TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: headingColor,
                        ),
                      ),
                      Text(
                        isFil
                            ? '3 konkretong hakbang pagkatapos ng paalala — walang sayang na pagkain'
                            : '3 actionable steps after alerts — zero food waste & LGU coordination',
                        style: TextStyle(fontSize: 12.5, color: subtleText),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Step 1: Eat & Rotate (Zero-Waste FIFO)
            _buildActionRow(
              isDark: isDark,
              icon: Icons.restaurant_rounded,
              accent: AppTheme.safeGreen,
              title: isFil
                  ? '1. Kainin at Palitan (Eat & Rotate — Walang Sayang)'
                  : '1. Eat & Rotate Near-Expiry Food (Zero Waste)',
              subtitle: soonCount > 0
                  ? (isFil
                      ? 'May $soonCount gamit na malapit ma-expire — lutuin sa bahay at mag-log ng bago (+1 taon).'
                      : '$soonCount item(s) expiring soon — consume at home before expiry & log fresh stock (+1 yr).')
                  : (isFil
                      ? 'Gamitin muna sa bahay ang pinakalumang de-lata/tubig bago ito mapaso.'
                      : 'Always consume oldest Go-Bag cans/water at home first before buying fresh replacements.'),
              buttonLabel: soonCount > 0
                  ? (isFil ? 'I-rotate Lahat' : 'Rotate All')
                  : null,
              onPressed: soonCount > 0
                  ? () {
                      final items = List.of(kit.expiringSoonItems);
                      for (final item in items) {
                        kit.consumeAndRotateItem(item.id, shelfLifeDays: 365);
                      }
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          backgroundColor: AppTheme.safeGreen,
                          content: Text(
                            isFil
                                ? 'Na-rotate ang ${items.length} gamit (+1 taon shelf life)!'
                                : 'Rotated ${items.length} item(s) with fresh +1 yr shelf life!',
                          ),
                        ),
                      );
                    }
                  : null,
            ),
            const SizedBox(height: 8),

            // Step 2: Budget-Matched Restock List
            _buildActionRow(
              isDark: isDark,
              icon: Icons.shopping_cart_checkout_rounded,
              accent: const Color(0xFF0284C7),
              title: isFil
                  ? '2. Listahan Ayon sa Budget (${kit.budgetTier.shortBadge(true)} • ${KitBudgetCatalog.formatPhp(remainingPhp)})'
                  : '2. Budget-Matched Restock (${kit.budgetTier.shortBadge(false)} • ${KitBudgetCatalog.formatPhp(remainingPhp)})',
              subtitle: isFil
                  ? 'Kopyahin ang listahan ng kulang at pasong gamit na may tinatayang presyo sa palengke/botika.'
                  : 'Copy missing & expired items with estimated Manila Peso (₱) cost for your household income tier.',
              buttonLabel: isFil ? 'Kopyahin' : 'Copy List',
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(
                    text: kit.generateRestockSummaryText(isFil: isFil),
                  ),
                );
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    backgroundColor: AppTheme.safeGreen,
                    content: Text(
                      isFil
                          ? 'Nakopya ang budget restock list (${KitBudgetCatalog.formatPhp(remainingPhp)})!'
                          : 'Budget restock list copied (${KitBudgetCatalog.formatPhp(remainingPhp)} est.)!',
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),

            // Step 3: Manila LGU / Barangay Kit Replenishment Request (RA 10121)
            _buildActionRow(
              isDark: isDark,
              icon: Icons.account_balance_rounded,
              accent: AppTheme.primaryNavy,
              title: isFil
                  ? '3. Humiling sa Barangay / Manila DRRMO (RA 10121)'
                  : '3. Request Barangay / Manila DRRMO Kit Support',
              subtitle: expiredCount > 0 || remainingPhp > 0
                  ? (isFil
                      ? 'Para sa mga pamilyang kapos sa budget, senior, o binabaha — direktang request sa Barangay / Manila DRRMO.'
                      : 'Need help replacing supplies? Coordinate directly with Manila DRRMO / BDRRMC under the 5% LDRRMF.')
                  : (isFil
                      ? 'Maaaring magpadala ng request sa Manila DRRMO / Barangay kapag kailangan ng replenishment.'
                      : 'Coordinate directly with Manila DRRMO & your Barangay DRRM Committee when replenishment support is needed.'),
              buttonLabel: isFil ? 'Humiling' : 'Request LGU',
              onPressed: () =>
                  _openLguAssistanceSheet(context, kit, auth, isDark, isFil),
            ),

            // Live Request Status Tracker for Signed-In Residents
            if (auth.isAuthenticated && !auth.isAdmin) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Text(
                    isFil
                        ? 'Iyong mga Barangay / LGU Request (${_requests.length})'
                        : 'Your Barangay / LGU Requests (${_requests.length})',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: headingColor,
                    ),
                  ),
                  const Spacer(),
                  if (_loadingRequests)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    InkWell(
                      onTap: _loadRequests,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        child: Text(
                          isFil ? 'I-refresh' : 'Refresh',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: isDark
                                ? Colors.lightBlue.shade200
                                : AppTheme.primaryAccent,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              if (_requests.isNotEmpty) ...[
                const SizedBox(height: 6),
                ..._requests.take(3).map((req) {
                  final status = (req['status'] ?? 'pending').toString();
                  final statusCol = _statusColor(status, isDark);
                  final reply = (req['lguReply'] ?? '').toString().trim();
                  final brgy = (req['barangay'] ?? '').toString();
                  final district = (req['district'] ?? '').toString();
                  final createdAt =
                      DateTime.tryParse((req['createdAt'] ?? '').toString());
                  final items = (req['requestedItems'] as List<dynamic>? ?? [])
                      .map((e) => e.toString())
                      .toList();
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: statusCol.withAlpha(120)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '$brgy • $district',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: headingColor,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: statusCol.withAlpha(isDark ? 45 : 22),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                _statusLabel(status, isFil),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: statusCol,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (items.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            items.take(4).join(', ') +
                                (items.length > 4
                                    ? ' +${items.length - 4}'
                                    : ''),
                            style: TextStyle(fontSize: 12, color: subtleText),
                          ),
                        ],
                        if (reply.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: statusCol.withAlpha(isDark ? 34 : 16),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              '${isFil ? 'Tugon ng Manila DRRMO' : 'Manila DRRMO Reply'}: $reply',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: headingColor,
                              ),
                            ),
                          ),
                        ],
                        if (createdAt != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            DateFormat('MMM d, h:mm a')
                                .format(createdAt.toLocal()),
                            style: TextStyle(
                              fontSize: 11,
                              color: subtleText.withAlpha(180),
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActionRow({
    required bool isDark,
    required IconData icon,
    required Color accent,
    required String title,
    required String subtitle,
    String? buttonLabel,
    VoidCallback? onPressed,
  }) {
    final Color iconColor;
    final Color buttonBg;
    if (isDark) {
      if (accent == AppTheme.primaryNavy) {
        iconColor = const Color(0xFF93C5FD);
        buttonBg = AppTheme.primaryAccent;
      } else if (accent == AppTheme.safeGreen) {
        iconColor = const Color(0xFF4ADE80);
        buttonBg = const Color(0xFF16A34A);
      } else {
        iconColor = const Color(0xFF38BDF8);
        buttonBg = accent;
      }
    } else {
      iconColor = accent;
      buttonBg = accent;
    }
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: iconColor.withAlpha(isDark ? 36 : 20),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 18, color: iconColor),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: isDark ? Colors.white : AppTheme.darkSlate,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.white70 : AppTheme.mutedSlate,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (buttonLabel != null && onPressed != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: buttonBg,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  textStyle: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: onPressed,
                child: Text(buttonLabel),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
