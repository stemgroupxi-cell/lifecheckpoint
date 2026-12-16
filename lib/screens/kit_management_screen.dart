import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../data/default_kit_items.dart';
import '../data/kit_budget_catalog.dart';
import '../models/household_profile.dart';
import '../models/kit_item.dart';
import '../providers/kit_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/app_strings.dart';
import '../utils/app_theme.dart';
import '../widgets/kit_barcode_scanner_sheet.dart';
import '../widgets/responsive_container.dart';
import 'notifications_screen.dart';

class KitManagementScreen extends StatefulWidget {
  const KitManagementScreen({super.key});

  @override
  State<KitManagementScreen> createState() => _KitManagementScreenState();
}

class _KitManagementScreenState extends State<KitManagementScreen> {
  final TextEditingController _searchController = TextEditingController();
  bool _showFilters = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch(KitProvider kit) {
    _searchController.clear();
    kit.setSearchQuery('');
  }

  String _sortLabel(KitSortOrder order, bool isFil) {
    switch (order) {
      case KitSortOrder.urgentFirst:
        return isFil ? 'Unahin ang Agaran' : 'Urgent First';
      case KitSortOrder.byCategory:
        return isFil ? 'Ayon sa Kategorya' : 'By Category';
      case KitSortOrder.byExpiry:
        return isFil ? 'Pinakamalapit Ma-expire' : 'Soonest Expiry';
    }
  }

  @override
  Widget build(BuildContext context) {
    final kit = context.watch<KitProvider>();
    final settings = context.watch<SettingsProvider>();
    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;
    final s = AppStrings(isFil);

    final accentTone = isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;
    final headingColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;

    final expiredCount = kit.expiredItemsCount;
    final expiringCount = kit.expiringSoonItemsCount;
    final expiryAlertCount = expiredCount + expiringCount;
    bool isInMyBag(KitItem item) =>
        item.quantity > 0 ||
        item.isComplete ||
        item.isExpired ||
        item.isExpiringWithin(kit.expiryAlertDays);
    final isSuggestedTab = kit.filterStatus == ItemFilterStatus.missing;
    final myBagTotalCount = kit.allItems.where(isInMyBag).length;
    final suggestedTotalCount =
        kit.allItems.where((i) => !isInMyBag(i)).length;
    final filtered = kit.filteredItems;
    final visibleItems = isSuggestedTab
        ? filtered.where((i) => !isInMyBag(i)).toList()
        : filtered.where(isInMyBag).toList();
    final hasActiveFilters = kit.searchQuery.trim().isNotEmpty ||
        kit.selectedCategory != null ||
        kit.sortOrder != KitSortOrder.urgentFirst;

    return Scaffold(
      appBar: AppBar(
        title: Text(isFil ? 'Checklist ng Go-Bag' : 'Go-Bag Checklist'),
        actions: [
          IconButton(
            icon: const Icon(Icons.shopping_cart_outlined),
            tooltip: isFil
                ? 'Listahan ng Bibilhin (₱)'
                : 'Budget Shopping List (₱)',
            onPressed: () => _showShoppingListSheet(context, kit, isDark, isFil),
          ),
          IconButton(
            icon: expiryAlertCount > 0
                ? Badge(
                    label: Text('$expiryAlertCount'),
                    backgroundColor: AppTheme.dangerRed,
                    child: const Icon(Icons.notifications_outlined),
                  )
                : const Icon(Icons.notifications_outlined),
            tooltip: isFil
                ? 'Paalala, Eat & Rotate at LGU Support'
                : "Alerts, Eat & Rotate & LGU Support",
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const NotificationsScreen()),
              );
            },
          ),
          PopupMenuButton<String>(
            tooltip: isFil ? 'Iba pang Opsyon' : 'More Options',
            onSelected: (val) {
              if (val == 'customize') {
                _showSmartRecommenderDialog(context, kit, isDark, isFil);
              } else if (val == 'reset') {
                _showResetDialog(context, kit, isFil);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem<String>(
                value: 'customize',
                child: Row(
                  children: [
                    const Icon(Icons.tune_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      isFil
                          ? 'Pamilya at Budget Tier'
                          : 'Family Size & Budget Tier',
                    ),
                  ],
                ),
              ),
              PopupMenuItem<String>(
                value: 'reset',
                child: Row(
                  children: [
                    const Icon(Icons.restart_alt_rounded, size: 18),
                    const SizedBox(width: 8),
                    Text(
                      isFil
                          ? 'I-reset o Demo Kit'
                          : 'Reset / Load Demo Kit',
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          // Streamlined, clutter-free Header so Item #1 appears immediately on mobile
          SliverToBoxAdapter(
            child: Container(
              color: isDark ? AppTheme.darkCard : Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              child: ResponsiveContainer(
                maxWidth: 960,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Row 1: Compact Progress Bar
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isFil
                                ? '${kit.packedItemsCount} sa ${kit.totalItemsCount} handa (${kit.readinessPercentage.toStringAsFixed(0)}%)'
                                : '${kit.packedItemsCount} of ${kit.totalItemsCount} packed (${kit.readinessPercentage.toStringAsFixed(0)}%)',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: headingColor,
                            ),
                          ),
                        ),
                        Text(
                          kit.estimatedRemainingCostPhp > 0
                              ? (isFil
                                  ? '~${KitBudgetCatalog.formatPhp(kit.estimatedRemainingCostPhp)} kulang'
                                  : '~${KitBudgetCatalog.formatPhp(kit.estimatedRemainingCostPhp)} left')
                              : (isFil ? 'Kumpleto!' : 'Stocked!'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? Colors.green.shade200
                                : AppTheme.safeGreen,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: (kit.readinessPercentage / 100).clamp(0.0, 1.0),
                        minHeight: 7,
                        backgroundColor: isDark
                            ? AppTheme.darkElevated
                            : AppTheme.lightBorder,
                        color: kit.readinessPercentage >= 85
                            ? AppTheme.safeGreen
                            : (kit.readinessPercentage >= 50
                                ? AppTheme.warningAmber
                                : AppTheme.dangerRed),
                      ),
                    ),
                    const SizedBox(height: 10),

                    // Row 2: Two clear context pills — Budget Tier (1-tap edit) + What's Next / LGU Support
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: () => _showSmartRecommenderDialog(
                            context,
                            kit,
                            isDark,
                            isFil,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.safeGreen
                                  .withAlpha(isDark ? 36 : 16),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: AppTheme.safeGreen
                                    .withAlpha(isDark ? 105 : 70),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 15,
                                  color: isDark
                                      ? const Color(0xFF4ADE80)
                                      : AppTheme.safeGreen,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isFil
                                      ? '${kit.householdProfile.totalPeople} tao • ${kit.budgetTier.shortBadge(true)}'
                                      : '${kit.householdProfile.totalPeople}p • ${kit.budgetTier.localizedName(false)}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: isDark
                                        ? Colors.green.shade100
                                        : const Color(0xFF065F46),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.arrow_drop_down_rounded,
                                  size: 16,
                                  color: isDark
                                      ? Colors.green.shade200
                                      : AppTheme.safeGreen,
                                ),
                              ],
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const NotificationsScreen(),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryAccent
                                  .withAlpha(isDark ? 42 : 16),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: AppTheme.primaryAccent
                                    .withAlpha(isDark ? 115 : 70),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.auto_awesome_rounded,
                                  size: 15,
                                  color: isDark
                                      ? const Color(0xFF93C5FD)
                                      : AppTheme.primaryNavy,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isFil
                                      ? 'Susunod / LGU Support'
                                      : "What's Next / LGU",
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: accentTone,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 15,
                                  color: accentTone,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Urgent Inline Expiration Alert Strip
                    if (expiryAlertCount > 0) ...[
                      const SizedBox(height: 8),
                      _buildExpiryAlertStrip(
                        context: context,
                        expiredCount: expiredCount,
                        expiringCount: expiringCount,
                        alertDays: kit.expiryAlertDays,
                        isDark: isDark,
                        isFil: isFil,
                      ),
                    ],

                    const SizedBox(height: 10),

                    // Row 3: Primary Fast-Input Bar (Scan + Add + Collapsible Filter toggle)
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: isDark
                                  ? AppTheme.primaryAccent
                                  : AppTheme.primaryNavy,
                              foregroundColor: Colors.white,
                              minimumSize: const Size(0, 42),
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                            ),
                            icon: const Icon(
                              Icons.qr_code_scanner_rounded,
                              size: 18,
                            ),
                            label: Text(
                              isFil ? 'I-scan' : 'Scan Item',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            onPressed: () =>
                                KitBarcodeScannerSheet.show(context),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonalIcon(
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 42),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: Text(
                            isFil ? 'Dagdag' : 'Add',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          onPressed: () => _showAddEditItemDialog(
                            context,
                            kit,
                            isDark,
                            isFil,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: isFil
                              ? 'Maghanap, Ayusin at Kategorya'
                              : 'Search, Sort & Category',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                setState(() => _showFilters = !_showFilters),
                            child: Container(
                              height: 42,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                              decoration: BoxDecoration(
                                color: (_showFilters || hasActiveFilters)
                                    ? AppTheme.primaryAccent
                                        .withAlpha(isDark ? 55 : 22)
                                    : (isDark
                                        ? AppTheme.darkElevated
                                        : AppTheme.surfaceBg),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: (_showFilters || hasActiveFilters)
                                      ? AppTheme.primaryAccent
                                      : (isDark
                                          ? AppTheme.darkBorder
                                          : AppTheme.lightBorder),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _showFilters
                                        ? Icons.filter_list_off_rounded
                                        : Icons.search_rounded,
                                    size: 18,
                                    color: (_showFilters || hasActiveFilters)
                                        ? accentTone
                                        : headingColor,
                                  ),
                                  if (hasActiveFilters) ...[
                                    const SizedBox(width: 4),
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: const BoxDecoration(
                                        color: AppTheme.primaryAccent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),

                    // Collapsible Search, Sort & Category Drawer (only shown when user taps Search/Filter)
                    if (_showFilters || hasActiveFilters) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _searchController,
                              style: const TextStyle(fontSize: 14),
                              decoration: InputDecoration(
                                isDense: true,
                                hintText: isFil
                                    ? 'Maghanap (tubig, gamot, flashlight)...'
                                    : 'Search supplies (water, medicine, radio)...',
                                prefixIcon:
                                    const Icon(Icons.search_rounded, size: 19),
                                suffixIcon: kit.searchQuery.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.clear_rounded,
                                          size: 18,
                                        ),
                                        tooltip: 'Clear search',
                                        onPressed: () => _clearSearch(kit),
                                      )
                                    : null,
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 10,
                                  horizontal: 12,
                                ),
                              ),
                              onChanged: (val) => kit.setSearchQuery(val),
                            ),
                          ),
                          const SizedBox(width: 8),
                          PopupMenuButton<KitSortOrder>(
                            tooltip:
                                isFil ? 'Ayusin ang listahan' : 'Sort items',
                            onSelected: kit.setSortOrder,
                            itemBuilder: (_) => KitSortOrder.values
                                .map(
                                  (order) => PopupMenuItem<KitSortOrder>(
                                    value: order,
                                    child: Row(
                                      children: [
                                        Icon(
                                          kit.sortOrder == order
                                              ? Icons.check_rounded
                                              : Icons.sort_rounded,
                                          size: 17,
                                          color: kit.sortOrder == order
                                              ? AppTheme.safeGreen
                                              : subtleText,
                                        ),
                                        const SizedBox(width: 8),
                                        Text(_sortLabel(order, isFil)),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                            child: Container(
                              height: 44,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 11),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? AppTheme.darkElevated
                                    : AppTheme.surfaceBg,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isDark
                                      ? AppTheme.darkBorder
                                      : AppTheme.lightBorder,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.sort_rounded,
                                    size: 18,
                                    color: headingColor,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isFil ? 'Ayos' : 'Sort',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: headingColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        height: 42,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppTheme.darkElevated
                              : AppTheme.surfaceBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isDark
                                ? AppTheme.darkBorder
                                : AppTheme.lightBorder,
                          ),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<KitCategory?>(
                            value: kit.selectedCategory,
                            isExpanded: true,
                            dropdownColor:
                                isDark ? AppTheme.darkCard : Colors.white,
                            hint: Text(
                              isFil ? 'Lahat ng Kategorya' : 'All Categories',
                              style: const TextStyle(fontSize: 13.5),
                            ),
                            items: [
                              DropdownMenuItem<KitCategory?>(
                                value: null,
                                child: Text(
                                  isFil
                                      ? 'Lahat ng Kategorya'
                                      : 'All Categories',
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13.5),
                                ),
                              ),
                              ...KitCategory.values.map(
                                (cat) => DropdownMenuItem<KitCategory?>(
                                  value: cat,
                                  child: Text(
                                    s.categoryName(cat),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 13.5),
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (cat) => kit.setSelectedCategory(cat),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),

                    // Row 4: Two Clear Tabs — "My Go-Bag" (starts empty) vs. "Suggested" (72-hr Manila checklist)
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.darkElevated
                            : AppTheme.surfaceBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark
                              ? AppTheme.darkBorder
                              : AppTheme.lightBorder,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () =>
                                  kit.setFilterStatus(ItemFilterStatus.all),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: !isSuggestedTab
                                      ? (isDark
                                          ? AppTheme.primaryAccent
                                          : AppTheme.primaryNavy)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.backpack_rounded,
                                      size: 16,
                                      color: !isSuggestedTab
                                          ? Colors.white
                                          : subtleText,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        isFil
                                            ? 'Go-Bag Ko ($myBagTotalCount)'
                                            : 'My Go-Bag ($myBagTotalCount)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: !isSuggestedTab
                                              ? Colors.white
                                              : headingColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () =>
                                  kit.setFilterStatus(ItemFilterStatus.missing),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                  horizontal: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: isSuggestedTab
                                      ? (isDark
                                          ? AppTheme.primaryAccent
                                          : AppTheme.primaryNavy)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(9),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.checklist_rounded,
                                      size: 16,
                                      color: isSuggestedTab
                                          ? Colors.white
                                          : subtleText,
                                    ),
                                    const SizedBox(width: 6),
                                    Flexible(
                                      child: Text(
                                        isFil
                                            ? 'Mungkahi ($suggestedTotalCount)'
                                            : 'Suggested ($suggestedTotalCount)',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: isSuggestedTab
                                              ? Colors.white
                                              : headingColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Optional alert sub-chips ONLY inside "My Go-Bag" when items are expiring/expired
                    if (!isSuggestedTab &&
                        (expiringCount > 0 || expiredCount > 0)) ...[
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildStatusFilterChip(
                              isDark: isDark,
                              label:
                                  '${isFil ? 'Lahat' : 'All'} ($myBagTotalCount)',
                              isSelected:
                                  kit.filterStatus == ItemFilterStatus.all ||
                                      kit.filterStatus ==
                                          ItemFilterStatus.packed,
                              onSelected: () =>
                                  kit.setFilterStatus(ItemFilterStatus.all),
                            ),
                            if (expiringCount > 0) ...[
                              const SizedBox(width: 6),
                              _buildStatusFilterChip(
                                isDark: isDark,
                                label:
                                    '${isFil ? 'Malapit' : 'Expiring'} ($expiringCount)',
                                isSelected: kit.filterStatus ==
                                    ItemFilterStatus.expiringSoon,
                                selectedColor: AppTheme.warningAmber,
                                onSelected: () => kit.setFilterStatus(
                                    ItemFilterStatus.expiringSoon),
                              ),
                            ],
                            if (expiredCount > 0) ...[
                              const SizedBox(width: 6),
                              _buildStatusFilterChip(
                                isDark: isDark,
                                label:
                                    '${isFil ? 'Paso Na' : 'Expired'} ($expiredCount)',
                                isSelected: kit.filterStatus ==
                                    ItemFilterStatus.expired,
                                selectedColor: AppTheme.dangerRed,
                                onSelected: () => kit
                                    .setFilterStatus(ItemFilterStatus.expired),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          const SliverToBoxAdapter(child: Divider(height: 1)),

          // Items List or Tab-Aware Empty State
          if (visibleItems.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: !isSuggestedTab &&
                      myBagTotalCount == 0 &&
                      !hasActiveFilters
                  ? _buildEmptyMyBagState(
                      context,
                      kit,
                      suggestedTotalCount,
                      isDark,
                      isFil,
                      headingColor,
                      subtleText,
                    )
                  : (isSuggestedTab &&
                          suggestedTotalCount == 0 &&
                          !hasActiveFilters
                      ? _buildAllSuggestedPackedState(
                          kit,
                          isDark,
                          isFil,
                          headingColor,
                          subtleText,
                        )
                      : _buildEmptyState(kit, subtleText, isFil)),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 112),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    if (isSuggestedTab && index == 0) {
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 960),
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Text(
                              isFil
                                  ? 'Opisyal na 72-oras na Manila DRRMO checklist — i-tap ang "+ Ilagay" sa mga gamit na nakahanda na sa bahay.'
                                  : 'Official 72-hr Manila DRRMO recommendations — tap "+ Pack" to move items into My Go-Bag.',
                              style: TextStyle(
                                fontSize: 12.5,
                                color: subtleText,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    final item =
                        visibleItems[isSuggestedTab ? index - 1 : index];
                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 960),
                        child: isSuggestedTab
                            ? _buildSuggestedCard(
                                context,
                                item,
                                kit,
                                s,
                                isDark,
                                isFil,
                              )
                            : _buildItemCard(
                                context,
                                item,
                                kit,
                                s,
                                isDark,
                                isFil,
                              ),
                      ),
                    );
                  },
                  childCount: visibleItems.length + (isSuggestedTab ? 1 : 0),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildEmptyMyBagState(
    BuildContext context,
    KitProvider kit,
    int suggestedCount,
    bool isDark,
    bool isFil,
    Color headingColor,
    Color subtleText,
  ) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 96),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppTheme.primaryAccent.withAlpha(isDark ? 45 : 18),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.backpack_outlined,
                  size: 40,
                  color: isDark
                      ? const Color(0xFF93C5FD)
                      : AppTheme.primaryNavy,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                isFil
                    ? 'Wala pang laman ang iyong Go-Bag'
                    : 'Your Go-Bag is empty',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: headingColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isFil
                    ? 'I-scan ang barcode ng mga suplay, magdagdag nang mano-mano, o pumili sa opisyal na 72-oras na Manila DRRMO checklist.'
                    : 'Scan product barcodes, add your own supplies, or pick from the official 72-hour Manila DRRMO Suggested Checklist.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: subtleText,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: isDark
                        ? AppTheme.primaryAccent
                        : AppTheme.primaryNavy,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(0, 46),
                  ),
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 19),
                  label: Text(
                    isFil ? 'I-scan ang Barcode ng Gamit' : 'Scan Item Barcode',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onPressed: () => KitBarcodeScannerSheet.show(context),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(
                        isFil ? 'Magdagdag' : 'Add Item',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => _showAddEditItemDialog(
                        context,
                        kit,
                        isDark,
                        isFil,
                      ),
                    ),
                  ),
                  if (suggestedCount > 0) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(Icons.checklist_rounded, size: 18),
                        label: Text(
                          isFil
                              ? 'Mungkahi ($suggestedCount)'
                              : 'Suggested ($suggestedCount)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onPressed: () =>
                            kit.setFilterStatus(ItemFilterStatus.missing),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAllSuggestedPackedState(
    KitProvider kit,
    bool isDark,
    bool isFil,
    Color headingColor,
    Color subtleText,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 48,
              color: AppTheme.safeGreen,
            ),
            const SizedBox(height: 12),
            Text(
              isFil
                  ? 'Nasa Go-Bag mo na lahat ng mungkahi!'
                  : 'All suggested essentials are in your Go-Bag!',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16.5,
                fontWeight: FontWeight.w800,
                color: headingColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              isFil
                  ? 'Tingnan ang "Go-Bag Ko" para i-track ang dami at petsa ng expiration.'
                  : 'Switch to "My Go-Bag" to track quantities and expiration dates.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: subtleText),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              icon: const Icon(Icons.backpack_rounded, size: 18),
              label: Text(isFil ? 'Buksan ang Go-Bag Ko' : 'View My Go-Bag'),
              onPressed: () => kit.setFilterStatus(ItemFilterStatus.all),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuggestedCard(
    BuildContext context,
    KitItem item,
    KitProvider kit,
    AppStrings s,
    bool isDark,
    bool isFil,
  ) {
    final titleColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final displayName = localizedKitItemName(item, isFil);
    final int estCost = KitBudgetCatalog.missingItemCostPhp(item, kit.budgetTier);
    final String? budgetTip = kit.budgetTier == KitBudgetTier.budget
        ? KitBudgetCatalog.budgetTip(item, kit.budgetTier, isFil: isFil)
        : null;

    void packIntoMyBag() {
      kit.togglePacked(item.id);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.safeGreen,
            content: Text(
              isFil
                  ? 'Nailagay sa Go-Bag Ko ang "$displayName"!'
                  : 'Added "$displayName" to My Go-Bag!',
            ),
            action: SnackBarAction(
              label: isFil ? 'IBALIK' : 'UNDO',
              textColor: Colors.white,
              onPressed: () => kit.updateQuantity(item.id, 0),
            ),
          ),
        );
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: packIntoMyBag,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displayName,
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: titleColor,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${s.categoryName(item.category)} • ${item.targetQuantity} ${item.unit}',
                          style: TextStyle(fontSize: 12.5, color: subtleText),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.safeGreen
                                .withAlpha(isDark ? 36 : 16),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            estCost == 0
                                ? (isFil ? '₱0 • Sa Bahay' : '₱0 • Home')
                                : '~${KitBudgetCatalog.formatPhp(estCost)}',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.green.shade200
                                  : const Color(0xFF065F46),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (budgetTip != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        budgetTip,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: isDark
                              ? Colors.green.shade200
                              : const Color(0xFF065F46),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                ),
                icon: const Icon(Icons.add_rounded, size: 17),
                label: Text(
                  isFil ? 'Ilagay' : 'Pack',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: packIntoMyBag,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildExpiryAlertStrip({
    required BuildContext context,
    required int expiredCount,
    required int expiringCount,
    required int alertDays,
    required bool isDark,
    required bool isFil,
  }) {
    final hasExpired = expiredCount > 0;
    final accent = hasExpired ? AppTheme.dangerRed : AppTheme.warningAmber;
    final msg = hasExpired && expiringCount > 0
        ? (isFil
            ? '$expiredCount paso na at $expiringCount malapit ma-expire ($alertDays araw)'
            : '$expiredCount expired & $expiringCount expiring within $alertDays days')
        : hasExpired
            ? (isFil
                ? '$expiredCount gamit ang paso na — palitan agad'
                : '$expiredCount expired item(s) — replace now')
            : (isFil
                ? '$expiringCount gamit ang malapit ma-expire sa $alertDays araw'
                : '$expiringCount item(s) expiring within $alertDays days');

    return Material(
      color: accent.withAlpha(isDark ? 40 : 16),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const NotificationsScreen()),
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withAlpha(isDark ? 110 : 65)),
          ),
          child: Row(
            children: [
              Icon(
                hasExpired
                    ? Icons.error_outline_rounded
                    : Icons.notifications_active_outlined,
                size: 19,
                color: isDark
                    ? (hasExpired ? Colors.red.shade200 : Colors.amber.shade200)
                    : accent,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  msg,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : AppTheme.darkSlate,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                isFil ? 'Paalala →' : 'Alerts →',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: isDark
                      ? (hasExpired
                          ? Colors.red.shade200
                          : Colors.amber.shade200)
                      : accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusFilterChip({
    required bool isDark,
    required String label,
    required bool isSelected,
    Color? selectedColor,
    required VoidCallback onSelected,
  }) {
    final activeColor = selectedColor ?? AppTheme.primaryNavy;
    return ChoiceChip(
      showCheckmark: false,
      label: Text(label),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        color: isSelected
            ? Colors.white
            : (isDark ? Colors.white : AppTheme.darkSlate),
      ),
      selected: isSelected,
      selectedColor: activeColor,
      backgroundColor: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
      side: BorderSide(
        color: isSelected
            ? activeColor
            : (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
      ),
      onSelected: (_) => onSelected(),
    );
  }

  Widget _buildEmptyState(KitProvider kit, Color subtleText, bool isFil) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.backpack_outlined, size: 56, color: subtleText),
            const SizedBox(height: 12),
            Text(
              isFil ? 'Walang Nahanap na Gamit' : 'No Supplies Found',
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              kit.searchQuery.isNotEmpty ||
                      kit.selectedCategory != null ||
                      kit.filterStatus != ItemFilterStatus.all
                  ? (isFil
                      ? 'Walang tumugma sa iyong filter.'
                      : 'No items match your current filter.')
                  : (isFil
                      ? 'Magdagdag ng mahahalagang gamit sa iyong Go-Bag.'
                      : 'Start by adding essential items to your Go-Bag.'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: subtleText),
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: () {
                _clearSearch(kit);
                kit.setSelectedCategory(null);
                kit.setFilterStatus(ItemFilterStatus.all);
              },
              child: Text(isFil ? 'Ipakita Lahat' : 'Show All Items'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItemCard(
    BuildContext context,
    KitItem item,
    KitProvider kit,
    AppStrings s,
    bool isDark,
    bool isFil,
  ) {
    final isExpiring = item.isExpiringWithin(kit.expiryAlertDays);
    Color cardBorder = isDark ? AppTheme.darkBorder : AppTheme.lightBorder;
    if (item.isExpired) {
      cardBorder = AppTheme.dangerRed.withAlpha(170);
    } else if (isExpiring) {
      cardBorder = AppTheme.warningAmber.withAlpha(170);
    }

    final titleColor = isDark ? Colors.white : AppTheme.darkSlate;
    final subtleText = isDark ? Colors.white70 : AppTheme.mutedSlate;
    final displayName = localizedKitItemName(item, isFil);
    final bool hasInventory =
        item.quantity > 0 || item.isComplete || item.isExpired || isExpiring;
    final bool showCostPill = !item.isComplete || item.isExpired;
    final int estCost = KitBudgetCatalog.missingItemCostPhp(item, kit.budgetTier);
    final String? budgetTip = (kit.budgetTier == KitBudgetTier.budget && showCostPill)
        ? KitBudgetCatalog.budgetTip(item, kit.budgetTier, isFil: isFil)
        : null;

    void handleTogglePacked() {
      final wasComplete = item.isComplete;
      final prevQty = kit.togglePacked(item.id);
      if (wasComplete && prevQty > 0) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                isFil
                    ? 'Inalis sa handa ang "$displayName".'
                    : 'Unchecked "$displayName" (qty set to 0).',
              ),
              action: SnackBarAction(
                label: isFil ? 'IBALIK' : 'UNDO',
                onPressed: () => kit.updateQuantity(item.id, prevQty),
              ),
            ),
          );
      }
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: cardBorder,
          width: item.isExpired || isExpiring ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(8, 8, 8, hasInventory ? 10 : 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Checkbox(
                  value: item.isComplete,
                  activeColor: AppTheme.safeGreen,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(5),
                  ),
                  onChanged: (_) => handleTogglePacked(),
                ),
                const SizedBox(width: 2),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: handleTogglePacked,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: titleColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${s.categoryName(item.category)} • ${item.targetQuantity} ${item.unit}',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: subtleText,
                                ),
                              ),
                              if (showCostPill)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.safeGreen
                                        .withAlpha(isDark ? 36 : 16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    estCost == 0
                                        ? (isFil ? '₱0 • Sa Bahay' : '₱0 • Home')
                                        : '~${KitBudgetCatalog.formatPhp(estCost)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.green.shade200
                                          : const Color(0xFF065F46),
                                    ),
                                  ),
                                ),
                              if (item.isPartial)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 1.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.warningAmber
                                        .withAlpha(isDark ? 45 : 22),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    isFil ? 'Kulang Pa' : 'Low',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: isDark
                                          ? Colors.amber.shade200
                                          : AppTheme.warningAmber,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (budgetTip != null) ...[
                            const SizedBox(height: 3),
                            Text(
                              budgetTip,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: isDark
                                    ? Colors.green.shade200
                                    : const Color(0xFF065F46),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  icon:
                      Icon(Icons.more_vert_rounded, size: 20, color: subtleText),
                  onSelected: (val) {
                    if (val == 'edit') {
                      _showAddEditItemDialog(
                        context,
                        kit,
                        isDark,
                        isFil,
                        existingItem: item,
                      );
                    } else if (val == 'replace') {
                      _quickReplaceItem(context, kit, item, isFil);
                    } else if (val == 'delete') {
                      final savedIdx = kit.indexOfItem(item.id);
                      kit.deleteItem(item.id);
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          SnackBar(
                            content: Text(
                              isFil
                                  ? 'Nabura ang "$displayName".'
                                  : 'Deleted "$displayName".',
                            ),
                            action: SnackBarAction(
                              label: 'UNDO',
                              onPressed: () =>
                                  kit.restoreItem(item, atIndex: savedIdx),
                            ),
                          ),
                        );
                    }
                  },
                  itemBuilder: (ctx) => [
                    PopupMenuItem(
                      value: 'edit',
                      child: Row(
                        children: [
                          const Icon(Icons.edit_outlined, size: 18),
                          const SizedBox(width: 8),
                          Text(isFil ? 'I-edit' : 'Edit Item'),
                        ],
                      ),
                    ),
                    if (item.expirationDate != null)
                      PopupMenuItem(
                        value: 'replace',
                        child: Row(
                          children: [
                            const Icon(
                              Icons.autorenew_rounded,
                              size: 18,
                              color: AppTheme.safeGreen,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isFil
                                  ? 'Markahang Pinalitan'
                                  : 'Mark as Replaced',
                            ),
                          ],
                        ),
                      ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Row(
                        children: [
                          const Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: AppTheme.dangerRed,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            isFil ? 'Burahin' : 'Delete',
                            style: const TextStyle(color: AppTheme.dangerRed),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),

            // Progressive disclosure: only show Expiry & Quantity stepper once the user packs/scans this item
            if (hasInventory) ...[
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.only(left: 44, right: 6),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _buildExpiryBadge(
                            context,
                            kit,
                            item,
                            kit.expiryAlertDays,
                            isDark,
                            isFil,
                          ),
                          if (item.isExpired || isExpiring) ...[
                            InkWell(
                              onTap: () {
                                final nextYear = DateTime.now()
                                    .add(const Duration(days: 365));
                                kit.markItemReplaced(item.id, nextYear);
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    backgroundColor: AppTheme.safeGreen,
                                    content: Text(
                                      isFil
                                          ? 'Napalitan ang $displayName (+1 taon)!'
                                          : '$displayName marked restocked (+1 yr)!',
                                    ),
                                  ),
                                );
                              },
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: AppTheme.safeGreen,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isFil ? 'Napalitan (+1 yr)' : 'Restocked (+1 yr)',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: () =>
                                  _quickReplaceItem(context, kit, item, isFil),
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: (item.isExpired
                                          ? AppTheme.dangerRed
                                          : AppTheme.warningAmber)
                                      .withAlpha(isDark ? 65 : 28),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  isFil ? 'Petsa' : 'Pick Date',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: item.isExpired
                                        ? AppTheme.dangerRed
                                        : AppTheme.warningAmber,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      // Compact inline stepper
                      Container(
                        decoration: BoxDecoration(
                          color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color:
                                isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              constraints:
                                  const BoxConstraints(minWidth: 36, minHeight: 36),
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.remove_rounded, size: 18),
                              color: subtleText,
                              onPressed: item.quantity > 0
                                  ? () =>
                                      kit.updateQuantity(item.id, item.quantity - 1)
                                  : null,
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Text(
                                '${item.quantity}/${item.targetQuantity}',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w800,
                                  color: titleColor,
                                ),
                              ),
                            ),
                            IconButton(
                              constraints:
                                  const BoxConstraints(minWidth: 36, minHeight: 36),
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              color: isDark
                                  ? Colors.lightBlue.shade200
                                  : AppTheme.primaryNavy,
                              onPressed: () =>
                                  kit.updateQuantity(item.id, item.quantity + 1),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _pickItemExpiryDate(
    BuildContext context,
    KitProvider kit,
    KitItem item,
    bool isFil,
  ) async {
    final picked = await showDatePicker(
      context: context,
      helpText: isFil
          ? 'Piliin ang Expiration Date (${item.name})'
          : 'Set Expiration Date (${item.name})',
      initialDate:
          item.expirationDate ?? DateTime.now().add(const Duration(days: 180)),
      firstDate: DateTime(2020),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      kit.updateExpirationDate(item.id, picked);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.safeGreen,
            content: Text(
              isFil
                  ? 'Naitakda ang expiry: ${DateFormat('MMM d, yyyy').format(picked)}'
                  : 'Expiry set: ${DateFormat('MMM d, yyyy').format(picked)}',
            ),
          ),
        );
      }
    }
  }

  Widget _buildExpiryBadge(
    BuildContext context,
    KitProvider kit,
    KitItem item,
    int thresholdDays,
    bool isDark,
    bool isFil,
  ) {
    final isPerishableCategory =
        item.category == KitCategory.waterAndFood ||
            item.category == KitCategory.medicalAndFirstAid ||
            item.category == KitCategory.sanitationAndHygiene ||
            item.category == KitCategory.specialNeeds;

    if (item.expirationDate == null) {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _pickItemExpiryDate(context, kit, item, isFil),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
            borderRadius: BorderRadius.circular(8),
            border: isPerishableCategory
                ? Border.all(
                    color: (isDark ? AppTheme.darkBorder : AppTheme.lightBorder),
                  )
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isPerishableCategory) ...[
                Icon(
                  Icons.event_outlined,
                  size: 13,
                  color: isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                isPerishableCategory
                    ? (isFil ? '+ Petsa ng expiry' : '+ Set expiry')
                    : (isFil ? 'Hindi napapanis' : 'No expiry'),
                style: TextStyle(
                  fontSize: 12,
                  color: isPerishableCategory
                      ? (isDark
                          ? Colors.lightBlue.shade200
                          : AppTheme.primaryNavy)
                      : (isDark ? Colors.white60 : AppTheme.mutedSlate),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final formattedDate = DateFormat('MMM d, yyyy').format(item.expirationDate!);
    final days = item.daysUntilExpiration ?? 0;

    if (item.isExpired) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.dangerRed.withAlpha(isDark ? 45 : 20),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          isFil ? 'Paso na ($formattedDate)' : 'Expired ($formattedDate)',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.red.shade200 : AppTheme.dangerRed,
          ),
        ),
      );
    } else if (item.isExpiringWithin(thresholdDays)) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: AppTheme.warningAmber.withAlpha(isDark ? 45 : 20),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(
          isFil ? 'Mapapaso sa $days araw' : 'Expires in $days days',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: isDark ? Colors.amber.shade200 : AppTheme.warningAmber,
          ),
        ),
      );
    } else {
      return InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _pickItemExpiryDate(context, kit, item, isFil),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: AppTheme.safeGreen.withAlpha(isDark ? 40 : 18),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            'Exp: $formattedDate',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: isDark ? Colors.green.shade200 : AppTheme.safeGreen,
            ),
          ),
        ),
      );
    }
  }

  Future<void> _showShoppingListSheet(
    BuildContext context,
    KitProvider kit,
    bool isDark,
    bool isFil,
  ) async {
    final text = kit.generateRestockSummaryText(isFil: isFil).trim();
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.shopping_cart_checkout_rounded,
                        color: AppTheme.safeGreen,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isFil
                              ? 'Listahan ng Bibilhin (Nakopya Na!)'
                              : 'Go-Bag Shopping List (Copied!)',
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    isFil
                        ? 'I-paste ito sa Notes, Messenger, o Viber kapag mamimili sa grocery o botika.'
                        : 'Paste into Notes, Messenger, or Viber when restocking at the grocery or pharmacy.',
                    style: TextStyle(
                      fontSize: 13,
                      color: isDark ? Colors.white70 : AppTheme.mutedSlate,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 280),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color:
                          isDark ? AppTheme.darkElevated : AppTheme.surfaceBg,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color:
                            isDark ? AppTheme.darkBorder : AppTheme.lightBorder,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        text,
                        style: const TextStyle(fontSize: 13, height: 1.45),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.copy_rounded, size: 17),
                          label: Text(isFil ? 'Kopyahin Ulit' : 'Copy Again'),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: text));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Shopping list copied!'),
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: Text(isFil ? 'Tapos' : 'Done'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _quickReplaceItem(
    BuildContext context,
    KitProvider kit,
    KitItem item,
    bool isFil,
  ) async {
    final picked = await showDatePicker(
      context: context,
      helpText: isFil
          ? 'Bagong Expiration Date'
          : 'New Expiration Date for Replaced Supply',
      initialDate: DateTime.now().add(const Duration(days: 365)),
      firstDate: DateTime.now(),
      lastDate: DateTime(2035),
    );
    if (picked != null) {
      kit.markItemReplaced(item.id, picked);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.safeGreen,
            content: Text(
              '${item.name} updated! New expiry: ${DateFormat('MMM d, yyyy').format(picked)}',
            ),
          ),
        );
      }
    }
  }

  void _showAddEditItemDialog(
    BuildContext context,
    KitProvider kit,
    bool isDark,
    bool isFil, {
    KitItem? existingItem,
  }) {
    showDialog(
      context: context,
      builder: (_) => _AddEditItemDialog(
        kit: kit,
        existingItem: existingItem,
        isDark: isDark,
        isFil: isFil,
      ),
    );
  }

  void _showSmartRecommenderDialog(
    BuildContext context,
    KitProvider kit,
    bool isDark,
    bool isFil,
  ) {
    final p = kit.householdProfile;
    int adults = p.adults;
    int children = p.children;
    int infants = p.infants;
    int seniors = p.seniors;
    int pets = p.pets;
    bool isFloodProne = p.isFloodProne;
    bool isEarthquakeZone = p.isEarthquakeZone;
    bool hasChronicMeds = p.hasChronicMedicalNeeds;
    KitBudgetTier budgetTier = p.budgetTier;

    final accentColor =
        isDark ? Colors.lightBlue.shade200 : AppTheme.primaryNavy;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Row(
            children: [
              Icon(Icons.groups_rounded, color: accentColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isFil
                      ? 'I-customize para sa Pamilya'
                      : 'Customize for My Family',
                  style: const TextStyle(fontSize: 18),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isFil
                      ? 'Ilagay ang bilang ng miyembro ng pamilya para awtomatikong ma-adjust ang 72-oras na tubig, pagkain, at gamot.'
                      : 'Set your household size to automatically calculate 72-hour water, food, and special supplies.',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: isDark ? Colors.white70 : AppTheme.mutedSlate,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  isFil
                      ? 'Buwanang Kita / Budget ng Pamilya'
                      : 'Household Income / Kit Budget Tier',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 6),
                ...KitBudgetTier.values.map((tier) {
                  final selected = budgetTier == tier;
                  final tierTotal =
                      KitBudgetCatalog.totalKitCostPhp(kit.allItems, tier);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(11),
                      onTap: () => setState(() => budgetTier = tier),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: selected
                              ? accentColor.withAlpha(isDark ? 45 : 18)
                              : (isDark
                                  ? AppTheme.darkElevated
                                  : AppTheme.surfaceBg),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: selected
                                ? accentColor
                                : (isDark
                                    ? AppTheme.darkBorder
                                    : AppTheme.lightBorder),
                            width: selected ? 1.6 : 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  selected
                                      ? Icons.radio_button_checked_rounded
                                      : Icons.radio_button_off_rounded,
                                  size: 18,
                                  color: selected ? accentColor : null,
                                ),
                                const SizedBox(width: 7),
                                Expanded(
                                  child: Text(
                                    tier.localizedName(isFil),
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.safeGreen
                                        .withAlpha(isDark ? 45 : 20),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '~${KitBudgetCatalog.formatPhp(tierTotal)}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w800,
                                      color: isDark
                                          ? Colors.green.shade200
                                          : AppTheme.safeGreen,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Padding(
                              padding: const EdgeInsets.only(left: 25),
                              child: Text(
                                '${tier.incomeBracket(isFil)} • ${tier.description(isFil)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: isDark
                                      ? Colors.white70
                                      : AppTheme.mutedSlate,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
                const Divider(),
                _buildStepperRow(
                  isFil ? 'Matanda (18–59)' : 'Adults (18–59)',
                  adults,
                  (v) => setState(() => adults = v),
                  min: 1,
                ),
                _buildStepperRow(
                  isFil ? 'Bata (3–17)' : 'Children (3–17)',
                  children,
                  (v) => setState(() => children = v),
                ),
                _buildStepperRow(
                  isFil ? 'Sanggol' : 'Infants / Toddlers',
                  infants,
                  (v) => setState(() => infants = v),
                ),
                _buildStepperRow(
                  isFil ? 'Senior Citizen (60+)' : 'Senior Citizens (60+)',
                  seniors,
                  (v) => setState(() => seniors = v),
                ),
                _buildStepperRow(
                  isFil ? 'Alagang Hayop' : 'Pets',
                  pets,
                  (v) => setState(() => pets = v),
                ),
                const Divider(),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    isFil ? 'Binabaha ang lugar namin' : 'Flood-Prone Area',
                    style: const TextStyle(fontSize: 14),
                  ),
                  value: isFloodProne,
                  onChanged: (v) => setState(() => isFloodProne = v ?? false),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    isFil
                        ? 'Malapit sa Fault / High-Rise'
                        : 'Earthquake / High-Rise Area',
                    style: const TextStyle(fontSize: 14),
                  ),
                  value: isEarthquakeZone,
                  onChanged: (v) =>
                      setState(() => isEarthquakeZone = v ?? false),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    isFil
                        ? 'May Maintenance na Gamot'
                        : 'Daily Maintenance Medicine',
                    style: const TextStyle(fontSize: 14),
                  ),
                  value: hasChronicMeds,
                  onChanged: (v) =>
                      setState(() => hasChronicMeds = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isFil ? 'Kanselahin' : 'Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final profile = HouseholdProfile(
                  adults: adults,
                  children: children,
                  infants: infants,
                  seniors: seniors,
                  pets: pets,
                  isFloodProne: isFloodProne,
                  isEarthquakeZone: isEarthquakeZone,
                  hasChronicMedicalNeeds: hasChronicMeds,
                  budgetTier: budgetTier,
                );
                final res = await kit.applySmartRecommendations(profile);
                if (ctx.mounted) Navigator.pop(ctx);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      backgroundColor: AppTheme.safeGreen,
                      content: Text(
                        isFil
                            ? 'Na-adjust ang Go-Bag para sa ${profile.totalPeople} tao (${budgetTier.localizedName(true)} • ${KitBudgetCatalog.formatPhp(kit.estimatedRemainingCostPhp)} kulang).'
                            : 'Go-Bag tailored for ${profile.totalPeople} people • ${budgetTier.localizedName(false)} (${res.updatedCount} updated, ${res.addedCount} added).',
                      ),
                    ),
                  );
                }
              },
              child: Text(isFil ? 'I-apply' : 'Update Checklist'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepperRow(String label, int val, Function(int) onChanged,
      {int min = 0}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(child: Text(label, style: const TextStyle(fontSize: 14))),
        Row(
          children: [
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(Icons.remove_circle_outline, size: 22),
              onPressed: val > min ? () => onChanged(val - 1) : null,
            ),
            Text(
              '$val',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
            IconButton(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              icon: const Icon(Icons.add_circle_outline, size: 22),
              onPressed: () => onChanged(val + 1),
            ),
          ],
        ),
      ],
    );
  }

  void _showResetDialog(BuildContext context, KitProvider kit, bool isFil) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isFil
              ? 'I-reset o Mag-load ng Demo Kit'
              : 'Reset or Load Demo Checklist',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              isFil
                  ? 'Piliin kung gusto mong magsimula sa 0% na standard Go-Bag checklist, o mag-load ng sample demo data (may halimbawa ng pasong gamit) para sa testing.'
                  : 'Start fresh with a clean 0% Philippine NDRRMC / Red Cross checklist, or load a sample demo kit (with sample expiry alerts) for testing & presentations.',
              style: const TextStyle(fontSize: 13.5, height: 1.4),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 44),
                alignment: Alignment.centerLeft,
              ),
              icon: const Icon(Icons.science_outlined, size: 19),
              label: Text(
                isFil
                    ? 'Mag-load ng Sample Demo Kit'
                    : 'Load Sample Demo Kit (With Alerts)',
              ),
              onPressed: () {
                kit.loadDemoSampleKit();
                Navigator.pop(ctx);
                messenger?.showSnackBar(
                  SnackBar(
                    backgroundColor: AppTheme.primaryNavy,
                    content: Text(
                      isFil
                          ? 'Na-load ang sample demo Go-Bag (may sample expiry alerts).'
                          : 'Loaded sample demo Go-Bag (includes sample expiry alerts).',
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.dangerRed,
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 44),
                alignment: Alignment.centerLeft,
              ),
              icon: const Icon(Icons.restart_alt_rounded, size: 19),
              label: Text(
                isFil
                    ? 'I-reset sa Walang Laman (0%)'
                    : 'Reset to Clean Checklist (0%)',
              ),
              onPressed: () {
                kit.resetToDefault();
                Navigator.pop(ctx);
                messenger?.showSnackBar(
                  SnackBar(
                    content: Text(
                      isFil
                          ? 'Na-reset ang Go-Bag checklist sa 0%.'
                          : 'Go-Bag checklist reset to 0%.',
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isFil ? 'Kanselahin' : 'Cancel'),
          ),
        ],
      ),
    );
  }
}

class _AddEditItemDialog extends StatefulWidget {
  final KitProvider kit;
  final KitItem? existingItem;
  final bool isDark;
  final bool isFil;

  const _AddEditItemDialog({
    required this.kit,
    this.existingItem,
    required this.isDark,
    required this.isFil,
  });

  @override
  State<_AddEditItemDialog> createState() => _AddEditItemDialogState();
}

class _AddEditItemDialogState extends State<_AddEditItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _targetQtyCtrl;
  late final TextEditingController _currentQtyCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _notesCtrl;
  late KitCategory _selectedCat;
  DateTime? _selectedExpDate;

  @override
  void initState() {
    super.initState();
    final e = widget.existingItem;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _targetQtyCtrl =
        TextEditingController(text: (e?.targetQuantity ?? 1).toString());
    _currentQtyCtrl =
        TextEditingController(text: (e?.quantity ?? 1).toString());
    _unitCtrl = TextEditingController(text: e?.unit ?? 'pcs');
    _notesCtrl = TextEditingController(text: e?.notes ?? '');
    _selectedCat = e?.category ?? KitCategory.waterAndFood;
    _selectedExpDate = e?.expirationDate;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetQtyCtrl.dispose();
    _currentQtyCtrl.dispose();
    _unitCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  void _applyExpiryPresetDays(int days) {
    setState(() {
      _selectedExpDate = DateTime.now().add(Duration(days: days));
    });
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.existingItem != null;
    final s = AppStrings(widget.isFil);

    return AlertDialog(
      title: Text(
        isEditing
            ? (widget.isFil ? 'I-edit ang Gamit' : 'Edit Supply Item')
            : (widget.isFil ? 'Magdagdag ng Gamit' : 'Add New Supply Item'),
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextFormField(
                controller: _nameCtrl,
                decoration: InputDecoration(
                  labelText:
                      widget.isFil ? 'Pangalan ng Gamit *' : 'Item Name *',
                  hintText: 'e.g. Bottled Water, Paracetamol',
                ),
                validator: (val) => (val == null || val.trim().isEmpty)
                    ? 'Please enter an item name'
                    : null,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<KitCategory>(
                initialValue: _selectedCat,
                decoration: InputDecoration(
                  labelText: widget.isFil ? 'Kategorya' : 'Category',
                ),
                items: KitCategory.values
                    .map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(s.categoryName(c)),
                      ),
                    )
                    .toList(),
                onChanged: (val) {
                  if (val != null) setState(() => _selectedCat = val);
                },
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _currentQtyCtrl,
                      decoration: InputDecoration(
                        labelText:
                            widget.isFil ? 'Meron Ngayon' : 'Current Qty',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (val) {
                        final parsed = int.tryParse(val ?? '');
                        if (parsed == null || parsed < 0) return 'Min 0';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _targetQtyCtrl,
                      decoration: InputDecoration(
                        labelText: widget.isFil ? 'Kailangan *' : 'Goal Qty *',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (val) {
                        final parsed = int.tryParse(val ?? '');
                        if (parsed == null || parsed < 1) return 'Min 1';
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _unitCtrl,
                decoration: const InputDecoration(
                  labelText: 'Unit (pcs, cans, liters, etc.)',
                ),
              ),
              const SizedBox(height: 10),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  _selectedExpDate == null
                      ? (widget.isFil
                          ? 'Walang Expiration Date'
                          : 'No Expiration Date')
                      : 'Expires: ${DateFormat('MMM d, yyyy').format(_selectedExpDate!)}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_selectedExpDate != null)
                      IconButton(
                        icon: const Icon(Icons.clear_rounded, size: 20),
                        tooltip: 'Clear Expiration Date',
                        onPressed: () =>
                            setState(() => _selectedExpDate = null),
                      ),
                    IconButton(
                      icon: Icon(
                        Icons.calendar_today_rounded,
                        color: widget.isDark
                            ? Colors.lightBlue.shade200
                            : AppTheme.primaryNavy,
                      ),
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _selectedExpDate ??
                              DateTime.now().add(const Duration(days: 90)),
                          firstDate: DateTime(2020),
                          lastDate: DateTime(2035),
                        );
                        if (picked != null) {
                          setState(() => _selectedExpDate = picked);
                        }
                      },
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('+3 mos', style: TextStyle(fontSize: 12)),
                    onPressed: () => _applyExpiryPresetDays(90),
                  ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('+6 mos', style: TextStyle(fontSize: 12)),
                    onPressed: () => _applyExpiryPresetDays(180),
                  ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('+1 yr', style: TextStyle(fontSize: 12)),
                    onPressed: () => _applyExpiryPresetDays(365),
                  ),
                  ActionChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('+2 yrs', style: TextStyle(fontSize: 12)),
                    onPressed: () => _applyExpiryPresetDays(730),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _notesCtrl,
                decoration: const InputDecoration(
                  labelText: 'Storage Notes (Optional)',
                  hintText: 'e.g. Keep dry in waterproof bag',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.isFil ? 'Kanselahin' : 'Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;

            final name = _nameCtrl.text.trim();
            final target = int.tryParse(_targetQtyCtrl.text.trim()) ?? 1;
            final current = int.tryParse(_currentQtyCtrl.text.trim()) ?? 0;
            final unit =
                _unitCtrl.text.trim().isEmpty ? 'pcs' : _unitCtrl.text.trim();
            final notes = _notesCtrl.text.trim();

            if (isEditing) {
              widget.kit.editItem(
                widget.existingItem!.copyWith(
                  name: name,
                  category: _selectedCat,
                  quantity: current,
                  targetQuantity: target,
                  unit: unit,
                  expirationDate: _selectedExpDate,
                  clearExpirationDate: _selectedExpDate == null,
                  isPacked: current >= target,
                  notes: notes,
                ),
              );
            } else {
              widget.kit.addItem(
                KitItem(
                  id: const Uuid().v4(),
                  name: name,
                  category: _selectedCat,
                  quantity: current,
                  targetQuantity: target,
                  unit: unit,
                  expirationDate: _selectedExpDate,
                  notes: notes,
                  isPacked: current >= target,
                ),
              );
            }
            Navigator.pop(context);
          },
          child: Text(
            isEditing
                ? (widget.isFil ? 'I-save' : 'Save')
                : (widget.isFil ? 'Idagdag' : 'Add Item'),
          ),
        ),
      ],
    );
  }
}
