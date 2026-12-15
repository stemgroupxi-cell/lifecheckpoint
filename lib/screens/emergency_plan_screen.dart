import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../models/emergency_plan.dart';
import '../models/evacuation_center.dart';
import '../providers/auth_provider.dart';
import '../providers/emergency_provider.dart';
import '../providers/settings_provider.dart';
import '../utils/app_strings.dart';
import '../utils/app_theme.dart';
import '../utils/csv_download.dart';
import '../utils/location_service.dart';
import '../utils/pwa_bridge.dart';
import '../widgets/responsive_container.dart';

class EmergencyPlanScreen extends StatefulWidget {
  final bool isEmbedded;

  const EmergencyPlanScreen({super.key, this.isEmbedded = false});

  @override
  State<EmergencyPlanScreen> createState() => _EmergencyPlanScreenState();
}

class _EmergencyPlanScreenState extends State<EmergencyPlanScreen> {
  late TextEditingController _householdCtrl;
  late TextEditingController _addressCtrl;
  late TextEditingController _primaryMeetCtrl;
  late TextEditingController _secondarySiteCtrl;
  late TextEditingController _goBagLocCtrl;
  late TextEditingController _breakerCtrl;
  late TextEditingController _lpgCtrl;
  late TextEditingController _waterCtrl;
  late List<FamilyMemberProfile> _members;
  bool _initialized = false;
  bool _hasUnsavedChanges = false;
  bool _isPopulating = false;
  DateTime? _syncedPlanTimestamp;

  void _markDirty() {
    if (_isPopulating) return;
    if (!_hasUnsavedChanges && mounted) {
      setState(() => _hasUnsavedChanges = true);
    }
  }

  void _populateControllersFromPlan(HouseholdEmergencyPlan plan) {
    _isPopulating = true;
    _householdCtrl.text = plan.householdName;
    _addressCtrl.text = plan.homeAddress;
    _primaryMeetCtrl.text = plan.primaryMeetingPoint;
    _secondarySiteCtrl.text = plan.secondaryEvacuationSite;
    _goBagLocCtrl.text = plan.goBagLocation;
    _breakerCtrl.text = plan.mainBreakerLocation;
    _lpgCtrl.text = plan.lpgValveLocation;
    _waterCtrl.text = plan.waterValveLocation;
    _members = List<FamilyMemberProfile>.from(plan.members);
    _syncedPlanTimestamp = plan.lastUpdated;
    _isPopulating = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      final plan = context.read<EmergencyProvider>().emergencyPlan;
      _householdCtrl = TextEditingController(text: plan.householdName);
      _addressCtrl = TextEditingController(text: plan.homeAddress);
      _primaryMeetCtrl = TextEditingController(text: plan.primaryMeetingPoint);
      _secondarySiteCtrl =
          TextEditingController(text: plan.secondaryEvacuationSite);
      _goBagLocCtrl = TextEditingController(text: plan.goBagLocation);
      _breakerCtrl = TextEditingController(text: plan.mainBreakerLocation);
      _lpgCtrl = TextEditingController(text: plan.lpgValveLocation);
      _waterCtrl = TextEditingController(text: plan.waterValveLocation);
      _members = List<FamilyMemberProfile>.from(plan.members);
      _syncedPlanTimestamp = plan.lastUpdated;
      _initialized = true;
    }
  }

  @override
  void dispose() {
    _householdCtrl.dispose();
    _addressCtrl.dispose();
    _primaryMeetCtrl.dispose();
    _secondarySiteCtrl.dispose();
    _goBagLocCtrl.dispose();
    _breakerCtrl.dispose();
    _lpgCtrl.dispose();
    _waterCtrl.dispose();
    super.dispose();
  }

  Future<void> _savePlan() async {
    final emergency = context.read<EmergencyProvider>();
    final updated = HouseholdEmergencyPlan(
      householdName: _householdCtrl.text.trim().isEmpty
          ? 'My Household'
          : _householdCtrl.text.trim(),
      homeAddress: _addressCtrl.text.trim(),
      primaryMeetingPoint: _primaryMeetCtrl.text.trim(),
      secondaryEvacuationSite: _secondarySiteCtrl.text.trim(),
      goBagLocation: _goBagLocCtrl.text.trim(),
      mainBreakerLocation: _breakerCtrl.text.trim(),
      lpgValveLocation: _lpgCtrl.text.trim(),
      waterValveLocation: _waterCtrl.text.trim(),
      members: _members,
    );
    await emergency.saveEmergencyPlan(updated);
    if (mounted) {
      final isSynced = context.read<AuthProvider>().isAuthenticated;
      final isOnline = isDeviceOnline();
      final isFil = context.read<SettingsProvider>().isFilipino;
      setState(() {
        _syncedPlanTimestamp = updated.lastUpdated;
        _hasUnsavedChanges = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isSynced
                ? (isOnline
                    ? (isFil
                        ? 'Nai-save at na-sync sa cloud ang Plano sa Paglikas!'
                        : 'Evacuation Plan saved & synced to cloud!')
                    : (isFil
                        ? 'Nai-save offline! Magsi-sync sa cloud pagbalik ng signal.'
                        : 'Saved offline! Will sync to cloud when signal returns.'))
                : (isFil
                    ? 'Nai-save sa device ang Plano sa Paglikas!'
                    : 'Evacuation Plan saved offline!'),
          ),
          backgroundColor: AppTheme.safeGreen,
        ),
      );
    }
  }

  String _formatPlanSummary() {
    final buf = StringBuffer();
    buf.writeln('HOUSEHOLD EMERGENCY PLAN: ${_householdCtrl.text}');
    if (_addressCtrl.text.isNotEmpty) {
      buf.writeln('Address: ${_addressCtrl.text}');
    }
    buf.writeln('Go-Bag Location: ${_goBagLocCtrl.text}');
    buf.writeln('Primary Meeting Point: ${_primaryMeetCtrl.text}');
    buf.writeln('Secondary Evacuation Site: ${_secondarySiteCtrl.text}');
    buf.writeln('Utility Shutoffs:');
    buf.writeln('- Main Breaker: ${_breakerCtrl.text}');
    buf.writeln('- LPG Gas Valve: ${_lpgCtrl.text}');
    buf.writeln('- Main Water Valve: ${_waterCtrl.text}');
    if (_members.isNotEmpty) {
      buf.writeln('Family Medical Profiles (ICE):');
      for (final m in _members) {
        buf.writeln(
          '- ${m.name} (${m.roleOrAge}) | Blood: ${m.bloodType} | Notes: ${m.medicalConditions}',
        );
      }
    }
    return buf.toString();
  }

  void _copyPlanToClipboard() {
    Clipboard.setData(ClipboardData(text: _formatPlanSummary()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Evacuation Plan copied to clipboard')),
    );
  }

  String _escapeHtml(String raw) {
    return raw
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  String _buildPrintableEmergencyCardHtml(
    EmergencyProvider emergency,
    bool isFil,
  ) {
    final household = _escapeHtml(
      _householdCtrl.text.trim().isEmpty
          ? 'My Household'
          : _householdCtrl.text.trim(),
    );
    final address = _escapeHtml(
      _addressCtrl.text.trim().isEmpty ? 'City of Manila' : _addressCtrl.text.trim(),
    );
    final goBag = _escapeHtml(
      _goBagLocCtrl.text.trim().isEmpty ? 'Not specified' : _goBagLocCtrl.text.trim(),
    );
    final primaryMeet = _escapeHtml(
      _primaryMeetCtrl.text.trim().isEmpty
          ? 'Not specified'
          : _primaryMeetCtrl.text.trim(),
    );
    final secondarySite = _escapeHtml(
      _secondarySiteCtrl.text.trim().isEmpty
          ? 'Nearest City of Manila Evacuation Center'
          : _secondarySiteCtrl.text.trim(),
    );
    final breaker = _escapeHtml(
      _breakerCtrl.text.trim().isEmpty ? 'Not specified' : _breakerCtrl.text.trim(),
    );
    final lpg = _escapeHtml(
      _lpgCtrl.text.trim().isEmpty ? 'Not specified' : _lpgCtrl.text.trim(),
    );
    final water = _escapeHtml(
      _waterCtrl.text.trim().isEmpty ? 'Not specified' : _waterCtrl.text.trim(),
    );

    final membersHtml = _members.isEmpty
        ? '<p class="muted">${isFil ? 'Wala pang naitalang miyembro ng pamilya.' : 'No family medical profiles added yet.'}</p>'
        : '''
<table>
  <thead>
    <tr>
      <th>${isFil ? 'Miyembro' : 'Member'}</th>
      <th>${isFil ? 'Edad / Papel' : 'Role / Age'}</th>
      <th>${isFil ? 'Dugo' : 'Blood'}</th>
      <th>${isFil ? 'Kondisyong Medikal / Gamot' : 'Medical Notes & Medications'}</th>
    </tr>
  </thead>
  <tbody>
    ${_members.map((m) => '<tr><td><strong>${_escapeHtml(m.name)}</strong></td><td>${_escapeHtml(m.roleOrAge)}</td><td><span class="blood">${_escapeHtml(m.bloodType)}</span></td><td>${_escapeHtml(m.medicalConditions)}</td></tr>').join('\n')}
  </tbody>
</table>''';

    final contacts = emergency.personalContacts;
    final contactsHtml = contacts.isEmpty
        ? ''
        : '''
<section class="card">
  <h2>${isFil ? 'Personal na Emergency Contacts' : 'Personal Emergency Contacts'}</h2>
  <ul>
    ${contacts.take(6).map((c) => '<li><strong>${_escapeHtml(c.name)}</strong>${c.agencyOrRelationship.isNotEmpty ? ' (${_escapeHtml(c.agencyOrRelationship)})' : ''}: <span class="mono">${_escapeHtml(c.phoneNumber)}</span></li>').join('\n')}
  </ul>
</section>''';

    final nearestShelters = emergency.allEvacuationCenters
        .where(
          (c) => c.facilityType == FacilityType.evacuationShelter && c.isOpen,
        )
        .toList()
      ..sort(
        (a, b) => LocationService.distanceInKm(
          emergency.userLat,
          emergency.userLng,
          a.latitude,
          a.longitude,
        ).compareTo(
          LocationService.distanceInKm(
            emergency.userLat,
            emergency.userLng,
            b.latitude,
            b.longitude,
          ),
        ),
      );
    final sheltersHtml = nearestShelters.take(3).map((s) {
      final km = LocationService.distanceInKm(
        emergency.userLat,
        emergency.userLng,
        s.latitude,
        s.longitude,
      ).toStringAsFixed(1);
      return '<li><strong>${_escapeHtml(s.name)}</strong> ($km km) — ${_escapeHtml(s.address)} • ${_escapeHtml(s.contactNumber)}</li>';
    }).join('\n');

    final now = DateTime.now();
    final generatedDate =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    return '''<!DOCTYPE html>
<html lang="${isFil ? 'tl' : 'en'}">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>LifeCheckpoint ICE Card — $household</title>
<style>
  @page { size: auto; margin: 12mm; }
  * { box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, Arial, sans-serif;
    color: #0F172A;
    background: #FFFFFF;
    margin: 0;
    padding: 18px;
    line-height: 1.4;
    font-size: 13px;
  }
  .sheet { max-width: 780px; margin: 0 auto; border: 2px solid #0F294A; border-radius: 12px; overflow: hidden; }
  .banner {
    background: #B91C1C;
    color: #FFFFFF;
    padding: 14px 18px;
    display: flex;
    justify-content: space-between;
    align-items: center;
    gap: 12px;
  }
  .banner h1 { margin: 0; font-size: 18px; letter-spacing: 0.4px; }
  .banner .sub { font-size: 12px; opacity: 0.92; margin-top: 2px; }
  .badge {
    background: rgba(255,255,255,0.18);
    border: 1px solid rgba(255,255,255,0.45);
    padding: 5px 10px;
    border-radius: 8px;
    font-weight: 700;
    font-size: 12px;
    white-space: nowrap;
  }
  .content { padding: 16px 18px; }
  .grid { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; margin-bottom: 12px; }
  @media (max-width: 600px) { .grid { grid-template-columns: 1fr; } }
  .card {
    border: 1px solid #CBD5E1;
    border-radius: 9px;
    padding: 11px 13px;
    margin-bottom: 12px;
    break-inside: avoid;
  }
  .grid .card { margin-bottom: 0; }
  h2 {
    margin: 0 0 8px;
    font-size: 13px;
    text-transform: uppercase;
    letter-spacing: 0.4px;
    color: #0F294A;
    border-bottom: 1px solid #E2E8F0;
    padding-bottom: 4px;
  }
  .row { margin-bottom: 5px; }
  .label { font-weight: 700; color: #334155; }
  ul { margin: 0; padding-left: 18px; }
  li { margin-bottom: 4px; }
  table { width: 100%; border-collapse: collapse; font-size: 12.5px; }
  th, td { border: 1px solid #CBD5E1; padding: 6px 8px; text-align: left; }
  th { background: #F1F5F9; color: #0F294A; font-weight: 700; }
  .blood {
    display: inline-block;
    background: #FEE2E2;
    color: #B91C1C;
    border: 1px solid #FCA5A5;
    border-radius: 5px;
    padding: 1px 6px;
    font-weight: 800;
  }
  .mono { font-family: ui-monospace, SFMono-Regular, Menlo, Consolas, monospace; font-weight: 700; }
  .muted { color: #64748B; margin: 0; }
  .footer {
    background: #F8FAFC;
    border-top: 1px solid #E2E8F0;
    padding: 9px 18px;
    font-size: 11px;
    color: #475569;
    display: flex;
    justify-content: space-between;
    flex-wrap: wrap;
    gap: 8px;
  }
  @media print {
    body { padding: 0; }
    .banner { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
    .blood, th { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
  }
</style>
</head>
<body>
<div class="sheet">
  <div class="banner">
    <div>
      <h1>${isFil ? 'IN CASE OF EMERGENCY (ICE) — PLANO SA PAGLIKAS' : 'IN CASE OF EMERGENCY (ICE) — HOUSEHOLD EVACUATION CARD'}</h1>
      <div class="sub">$household • $address</div>
    </div>
    <div class="badge">City of Manila • LifeCheckpoint</div>
  </div>
  <div class="content">
    <div class="grid">
      <section class="card">
        <h2>${isFil ? 'Tagpuan at Go-Bag' : 'Assembly & Go-Bag Plan'}</h2>
        <div class="row"><span class="label">${isFil ? 'Go-Bag Location:' : 'Go-Bag Location:'}</span> $goBag</div>
        <div class="row"><span class="label">${isFil ? 'Pangunahing Tagpuan:' : 'Primary Meeting Point:'}</span> $primaryMeet</div>
        <div class="row"><span class="label">${isFil ? 'Pangalawang Evacuation Site:' : 'Backup Evacuation Site:'}</span> $secondarySite</div>
        <div class="row"><span class="label">${isFil ? 'Main Breaker:' : 'Main Breaker:'}</span> $breaker</div>
        <div class="row"><span class="label">${isFil ? 'LPG Valve:' : 'LPG Gas Valve:'}</span> $lpg</div>
        <div class="row"><span class="label">${isFil ? 'Water Valve:' : 'Main Water Valve:'}</span> $water</div>
      </section>
      <section class="card">
        <h2>${isFil ? 'Opisyal na Hotlines (Lungsod ng Maynila)' : 'Official City of Manila Hotlines'}</h2>
        <ul>
          <li><strong>National Emergency:</strong> <span class="mono">911</span></li>
          <li><strong>Philippine Red Cross:</strong> <span class="mono">143</span></li>
          <li><strong>Manila DRRMO (24/7):</strong> <span class="mono">(02) 8568-6909</span> / <span class="mono">0932-662-2322</span></li>
          <li><strong>Manila Police District (MPD):</strong> <span class="mono">(02) 8523-3378</span></li>
          <li><strong>BFP Manila Fire Dept:</strong> <span class="mono">(02) 8527-3627</span></li>
          <li><strong>Philippine General Hospital:</strong> <span class="mono">(02) 8554-8400</span></li>
          <li><strong>Ospital ng Maynila:</strong> <span class="mono">(02) 8524-6061</span></li>
        </ul>
      </section>
    </div>

    <section class="card">
      <h2>${isFil ? 'Medikal at Blood Type ng Pamilya (ICE)' : 'Family Medical & Blood Profiles (ICE)'}</h2>
      $membersHtml
    </section>

    $contactsHtml

    <section class="card">
      <h2>${isFil ? 'Pinakamalapit na Opisyal na Manila Evacuation Shelters' : 'Nearest Official City of Manila Shelters'}</h2>
      <ul>
        $sheltersHtml
      </ul>
    </section>
  </div>
  <div class="footer">
    <span>${isFil ? 'Ilagay ang naka-print na kopya sa iyong Go-Bag at pitaka para sa zero-battery backup.' : 'Keep a printed copy in your Go-Bag & wallet for zero-battery offline backup.'}</span>
    <span>LifeCheckpoint PWA • $generatedDate</span>
  </div>
</div>
</body>
</html>''';
  }

  void _printEmergencyCard(bool isFil) {
    final emergency = context.read<EmergencyProvider>();
    final html = _buildPrintableEmergencyCardHtml(emergency, isFil);
    final ok = printHtmlDocument(html);
    if (!ok) {
      _copyPlanToClipboard();
    }
  }

  void _saveOfflineHtmlCard(bool isFil) {
    final emergency = context.read<EmergencyProvider>();
    final html = _buildPrintableEmergencyCardHtml(emergency, isFil);
    final ok = downloadTextFile(
      filename: 'lifecheckpoint_family_emergency_card.html',
      content: html,
      mimeType: 'text/html;charset=utf-8',
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: ok ? AppTheme.safeGreen : AppTheme.warningAmber,
          content: Text(
            ok
                ? (isFil
                    ? 'Na-download ang offline HTML Emergency Card! Maaaring buksan o i-print kahit walang internet.'
                    : 'Offline HTML Emergency Card downloaded! Open or print anytime without internet.')
                : (isFil
                    ? 'Kinopya ang Emergency Plan sa clipboard.'
                    : 'Copied Emergency Plan to clipboard.'),
          ),
        ),
      );
      if (!ok) _copyPlanToClipboard();
    }
  }

  void _showShelterPicker(TextEditingController targetCtrl, bool isFil) {
    final emergency = context.read<EmergencyProvider>();
    final shelters = emergency.allEvacuationCenters
        .where((c) => c.facilityType == FacilityType.evacuationShelter)
        .toList();

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            Text(
              isFil
                  ? 'Pumili ng Opisyal na Evacuation Shelter sa Maynila'
                  : 'Pick a Verified City of Manila Shelter',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ...shelters.map(
              (s) => ListTile(
                leading: CircleAvatar(
                  backgroundColor: Colors.teal.withAlpha(28),
                  child: Icon(
                    Icons.roofing_rounded,
                    color: Colors.teal.shade700,
                    size: 20,
                  ),
                ),
                title: Text(
                  s.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  '${s.address} (${s.city})',
                  style: const TextStyle(fontSize: 12.5),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (s.isOpen
                                ? AppTheme.safeGreen
                                : AppTheme.mutedSlate)
                            .withAlpha(28),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        s.isOpen
                            ? (isFil ? 'Bukas' : 'Open')
                            : (isFil ? 'Standby' : 'Standby'),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: s.isOpen
                              ? AppTheme.safeGreen
                              : AppTheme.mutedSlate,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(Icons.add_circle_outline_rounded),
                  ],
                ),
                onTap: () {
                  targetCtrl.text = '${s.name} — ${s.address}';
                  _markDirty();
                  Navigator.pop(ctx);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showIceCardModal(bool isDark, bool isFil) {
    final emergency = context.read<EmergencyProvider>();
    final contacts = emergency.personalContacts;

    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: const BoxDecoration(
                    color: AppTheme.dangerRed,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(18),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.medical_information_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isFil
                                  ? 'EMERGENCY ID (ICE CARD)'
                                  : 'IN CASE OF EMERGENCY (ICE)',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.4,
                              ),
                            ),
                            Text(
                              _householdCtrl.text.trim().isEmpty
                                  ? 'My Household'
                                  : _householdCtrl.text.trim(),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close, color: Colors.white),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _iceRow(
                        Icons.home_outlined,
                        isFil ? 'Tirahan' : 'Home Address',
                        _addressCtrl.text.trim().isEmpty
                            ? 'Not set'
                            : _addressCtrl.text.trim(),
                      ),
                      _iceRow(
                        Icons.flag_outlined,
                        isFil ? 'Tagpuan' : 'Primary Meeting Point',
                        _primaryMeetCtrl.text.trim().isEmpty
                            ? 'Not set'
                            : _primaryMeetCtrl.text.trim(),
                      ),
                      _iceRow(
                        Icons.roofing_rounded,
                        isFil ? 'Evacuation Center' : 'Backup Shelter',
                        _secondarySiteCtrl.text.trim().isEmpty
                            ? 'Not set'
                            : _secondarySiteCtrl.text.trim(),
                      ),
                      _iceRow(
                        Icons.backpack_outlined,
                        'Go-Bag Location',
                        _goBagLocCtrl.text.trim().isEmpty
                            ? 'Not set'
                            : _goBagLocCtrl.text.trim(),
                      ),
                      const Divider(height: 22),
                      Text(
                        isFil
                            ? 'Medikal at Blood Type ng Pamilya'
                            : 'Family Medical & Blood Profiles',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (_members.isEmpty)
                        Text(
                          isFil
                              ? 'Wala pang naitalang miyembro.'
                              : 'No family medical profiles added yet.',
                          style: const TextStyle(fontSize: 13),
                        )
                      else
                        ..._members.map(
                          (m) => Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Row(
                              children: [
                                Tooltip(
                                  message: 'Blood Type: ${m.bloodType}',
                                  child: Container(
                                    width: 44,
                                    height: 36,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: AppTheme.dangerRed.withAlpha(26),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: AppTheme.dangerRed.withAlpha(110),
                                      ),
                                    ),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        m.bloodType.trim().toLowerCase() ==
                                                'unknown'
                                            ? 'N/A'
                                            : m.bloodType,
                                        maxLines: 1,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w900,
                                          color: AppTheme.dangerRed,
                                          fontSize: 13,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        '${m.name} (${m.roleOrAge})',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                        ),
                                      ),
                                      Text(
                                        m.medicalConditions,
                                        style: const TextStyle(fontSize: 12.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (contacts.isNotEmpty) ...[
                        const Divider(height: 20),
                        Text(
                          isFil
                              ? 'Emergency Contacts ng Pamilya'
                              : 'Personal Emergency Contacts',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...contacts.take(3).map(
                              (c) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '• ${c.name}${c.agencyOrRelationship.isNotEmpty ? ' (${c.agencyOrRelationship})' : ''}: ${c.phoneNumber}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                      ],
                      const Divider(height: 20),
                      Text(
                        isFil
                            ? 'Opisyal na Hotline ng Lungsod ng Maynila'
                            : 'Official City of Manila Hotlines',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        '• Emergency: 911  • Red Cross: 143\n• Manila DRRMO: (02) 8568-6909 / 0932-662-2322',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: AppTheme.primaryNavy,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.print_rounded, size: 17),
                              label: Text(isFil ? 'I-print / PDF' : 'Print / PDF'),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _printEmergencyCard(isFil);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.download_rounded, size: 17),
                              label: Text(isFil ? 'I-save HTML' : 'Save HTML'),
                              onPressed: () {
                                Navigator.pop(ctx);
                                _saveOfflineHtmlCard(isFil);
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              icon: const Icon(Icons.copy_rounded, size: 17),
                              label: Text(isFil ? 'Kopyahin' : 'Copy ICE'),
                              onPressed: () {
                                _copyPlanToClipboard();
                                Navigator.pop(ctx);
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => Navigator.pop(ctx),
                              child: Text(isFil ? 'Isara' : 'Done'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _iceRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: AppTheme.primaryAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.mutedSlate,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    final remotePlan = context.watch<EmergencyProvider>().emergencyPlan;
    if (_initialized &&
        !_hasUnsavedChanges &&
        _syncedPlanTimestamp != remotePlan.lastUpdated) {
      _syncedPlanTimestamp = remotePlan.lastUpdated;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_hasUnsavedChanges) {
          setState(() {
            _populateControllersFromPlan(remotePlan);
          });
        }
      });
    }
    final isDark = settings.isDarkMode;
    final isFil = settings.isFilipino;
    final s = AppStrings(isFil);

    final subColor = isDark ? Colors.grey.shade300 : Colors.grey.shade700;

    final unsavedBar = Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: isDark
            ? AppTheme.darkCard
            : const Color(0xFFFFFBEB),
        border: Border(
          top: BorderSide(color: AppTheme.warningAmber.withAlpha(170)),
        ),
      ),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Row(
            children: [
              const Icon(
                Icons.edit_notifications_outlined,
                color: AppTheme.warningAmber,
                size: 19,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isFil
                      ? 'May mga pagbabagong hindi pa naka-save.'
                      : 'You have unsaved changes to your evacuation plan.',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.warningAmber,
                  ),
                ),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.warningAmber,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 36),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: _savePlan,
                child: Text(isFil ? 'I-save' : 'Save Now'),
              ),
            ],
          ),
        ),
      ),
    );

    final bodyContent = ResponsiveContainer(
      maxWidth: 860,
      child: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 112),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? AppTheme.darkCard : Colors.blue.shade50,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark ? AppTheme.darkBorder : Colors.blue.shade200,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.family_restroom,
                      color: isDark
                          ? Colors.lightBlueAccent
                          : Colors.blue.shade800,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        isFil
                            ? 'Iplano ang tagpuan ng pamilya, shutoff ng kuryente at tubig, at medikal na profile. Naka-save 100% offline.'
                            : 'Pre-plan your family meeting points, utility shutoffs, and medical profiles. Stored 100% offline.',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: isDark
                              ? Colors.grey.shade200
                              : Colors.blue.shade900,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.dangerRed,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(
                        Icons.medical_information_outlined,
                        size: 17,
                      ),
                      label: Text(
                        isFil ? 'Tingnan ang ICE Card' : 'View Emergency ID (ICE)',
                        style: const TextStyle(fontSize: 13),
                      ),
                      onPressed: () => _showIceCardModal(isDark, isFil),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.print_rounded, size: 17),
                      label: Text(
                        isFil ? 'I-print / PDF Card' : 'Print / PDF Card',
                        style: const TextStyle(fontSize: 13),
                      ),
                      onPressed: () => _printEmergencyCard(isFil),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 17),
                      label: Text(
                        isFil ? 'I-save Offline HTML' : 'Save HTML',
                        style: const TextStyle(fontSize: 13),
                      ),
                      onPressed: () => _saveOfflineHtmlCard(isFil),
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 38),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 17),
                      label: Text(
                        isFil ? 'Kopyahin ang Plano' : 'Copy Plan',
                        style: const TextStyle(fontSize: 13),
                      ),
                      onPressed: _copyPlanToClipboard,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          _buildSectionHeader(
            isFil
                ? '1. Pamilya at Tagpuan sa Evacuation'
                : '1. Household & Evacuation Assembly Points',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  TextField(
                    controller: _householdCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Pangalan ng Pamilya / Household'
                          : 'Household / Family Name',
                      prefixIcon: const Icon(Icons.home_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _addressCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Tirahan / Barangay'
                          : 'Home Address / Barangay',
                      prefixIcon: const Icon(Icons.location_on_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _primaryMeetCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Pangunahing Tagpuan (Labas ng Bahay)'
                          : 'Primary Meeting Point (Outside Home)',
                      prefixIcon: const Icon(Icons.flag_outlined),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.roofing_rounded, size: 20),
                        tooltip: isFil
                            ? 'Pumili mula sa Manila Shelters'
                            : 'Pick from City of Manila Shelters',
                        onPressed: () =>
                            _showShelterPicker(_primaryMeetCtrl, isFil),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _secondarySiteCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Pangalawang Evacuation Center'
                          : 'Secondary Evacuation Center',
                      prefixIcon: const Icon(Icons.roofing),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.location_searching_rounded, size: 20),
                        tooltip: isFil
                            ? 'Pumili mula sa Manila Shelters'
                            : 'Pick from City of Manila Shelters',
                        onPressed: () =>
                            _showShelterPicker(_secondarySiteCtrl, isFil),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _goBagLocCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Saan Nakatabi ang Go-Bag'
                          : 'Where Go-Bag is Stored',
                      prefixIcon: const Icon(Icons.backpack_outlined),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          _buildSectionHeader(
            isFil
                ? '2. Lokasyon ng mga Valve at Breaker'
                : '2. Utility Shutoff Locations',
          ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  TextField(
                    controller: _breakerCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Pangunahing Breaker ng Kuryente'
                          : 'Main Electrical Breaker Location',
                      prefixIcon: const Icon(Icons.electric_bolt),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _lpgCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: const InputDecoration(
                      labelText: 'LPG Tank / Gas Shutoff Valve',
                      prefixIcon: Icon(Icons.propane_tank_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _waterCtrl,
                    onChanged: (_) => _markDirty(),
                    decoration: InputDecoration(
                      labelText: isFil
                          ? 'Pangunahing Valve ng Tubig'
                          : 'Main Water Valve Location',
                      prefixIcon: const Icon(Icons.water_damage_outlined),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: _buildSectionHeader(
                  isFil
                      ? '3. Medikal at Blood Profile ng Pamilya'
                      : '3. Family Medical & Blood Profiles',
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.person_add, size: 18),
                label: Text(isFil ? 'Magdagdag' : 'Add Member'),
                onPressed: () => _showMemberDialog(isFil),
              ),
            ],
          ),
          if (_members.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  isFil
                      ? 'Wala pang miyembro na naidagdag. Magtala ng blood type at allergy para sa emergency responders.'
                      : 'No household members added yet. Add blood types and allergies for emergency responders.',
                  style: TextStyle(fontSize: 14, color: subColor),
                ),
              ),
            )
          else
            ..._members.map(
              (m) => Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  onTap: () => _showMemberDialog(isFil, existing: m),
                  leading: Tooltip(
                    message: 'Blood Type: ${m.bloodType}',
                    child: CircleAvatar(
                      backgroundColor: AppTheme.primaryNavy.withAlpha(30),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            m.bloodType.trim().toLowerCase() == 'unknown'
                                ? 'N/A'
                                : m.bloodType,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.lightBlueAccent
                                  : AppTheme.primaryNavy,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  title: Text(
                    '${m.name} (${m.roleOrAge})',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  subtitle: Text(
                    '${isFil ? 'Medikal/Allergy' : 'Medical/Allergies'}: ${m.medicalConditions}',
                    style: const TextStyle(fontSize: 14),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 20,
                          color: subColor,
                        ),
                        tooltip: isFil ? 'I-edit' : 'Edit Member',
                        onPressed: () => _showMemberDialog(isFil, existing: m),
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.delete_outline,
                          color: AppTheme.dangerRed,
                        ),
                        tooltip: isFil ? 'Burahin' : 'Remove Member',
                        onPressed: () {
                          setState(() {
                            _members.removeWhere((item) => item.id == m.id);
                          });
                          _savePlan();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),

          const SizedBox(height: 18),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(minimumSize: const Size(0, 48)),
            icon: const Icon(Icons.save),
            label: Text(
              isFil
                  ? 'I-save ang Plano sa Paglikas'
                  : 'Save Evacuation Plan Offline',
            ),
            onPressed: _savePlan,
          ),
        ],
      ),
    );

    if (widget.isEmbedded) {
      return Column(
        children: [
          Expanded(child: bodyContent),
          if (_hasUnsavedChanges) unsavedBar,
        ],
      );
    }

    return PopScope(
      canPop: !_hasUnsavedChanges,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || !_hasUnsavedChanges) return;
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              isFil
                  ? 'Hindi Pa Naka-save ang Plano'
                  : 'Unsaved Evacuation Plan',
            ),
            content: Text(
              isFil
                  ? 'Gusto mo bang i-save muna ang iyong Plano sa Paglikas bago umalis?'
                  : 'Save your changes to your Evacuation Plan before leaving?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'discard'),
                child: Text(
                  isFil ? 'Huwag I-save' : 'Discard',
                  style: const TextStyle(color: AppTheme.dangerRed),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: Text(isFil ? 'Kanselahin' : 'Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: Text(isFil ? 'I-save at Umalis' : 'Save & Leave'),
              ),
            ],
          ),
        );
        if (!context.mounted) return;
        if (action == 'save') {
          await _savePlan();
          if (context.mounted) Navigator.pop(context);
        } else if (action == 'discard') {
          setState(() => _hasUnsavedChanges = false);
          Navigator.pop(context);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(s.householdPlan),
          actions: [
            IconButton(
              icon: const Icon(Icons.medical_information_outlined),
              tooltip: isFil ? 'Emergency ID (ICE)' : 'View Emergency ID (ICE)',
              onPressed: () => _showIceCardModal(isDark, isFil),
            ),
            IconButton(
              icon: const Icon(Icons.copy),
              tooltip: isFil ? 'Kopyahin ang Plano' : 'Copy Plan Summary',
              onPressed: _copyPlanToClipboard,
            ),
            IconButton(
              icon: const Icon(Icons.save),
              tooltip: isFil ? 'I-save ang Plano' : 'Save Plan',
              onPressed: _savePlan,
            ),
          ],
        ),
        body: bodyContent,
        bottomNavigationBar:
            _hasUnsavedChanges ? SafeArea(top: false, child: unsavedBar) : null,
      ),
    );
  }

  Widget _buildSectionHeader(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  void _showMemberDialog(bool isFil, {FamilyMemberProfile? existing}) {
    final isEdit = existing != null;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final roleCtrl = TextEditingController(text: existing?.roleOrAge ?? '');
    final medCtrl = TextEditingController(
      text: existing != null &&
              existing.medicalConditions != 'None' &&
              existing.medicalConditions != 'Wala'
          ? existing.medicalConditions
          : '',
    );
    const validBloodTypes = [
      'A+',
      'A-',
      'B+',
      'B-',
      'AB+',
      'AB-',
      'O+',
      'O-',
      'Unknown',
    ];
    String bloodType = existing != null &&
            validBloodTypes.contains(existing.bloodType)
        ? existing.bloodType
        : 'O+';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(
            isEdit
                ? (isFil ? 'I-edit ang Miyembro' : 'Edit Household Member')
                : (isFil
                    ? 'Magdagdag ng Miyembro ng Pamilya'
                    : 'Add Household Member'),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: InputDecoration(
                    labelText: isFil ? 'Buong Pangalan *' : 'Full Name *',
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: roleCtrl,
                  decoration: InputDecoration(
                    labelText: isFil
                        ? 'Tungkulin / Edad (hal. Nanay, 45)'
                        : 'Role / Age (e.g. Mother, 45)',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: bloodType,
                  decoration: InputDecoration(
                    labelText:
                        isFil ? 'Uri ng Dugo (Blood Type)' : 'Blood Type',
                  ),
                  items: validBloodTypes
                      .map((b) => DropdownMenuItem(value: b, child: Text(b)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => bloodType = v);
                  },
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: medCtrl,
                  decoration: InputDecoration(
                    labelText: isFil
                        ? 'Allergy / Maintenance na Gamot'
                        : 'Allergies / Maintenance Meds',
                    hintText: isFil
                        ? 'hal. Asthma inhaler, Penicillin allergy'
                        : 'e.g. Asthma inhaler, Penicillin allergy',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(isFil ? 'Kanselahin' : 'Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                if (nameCtrl.text.trim().isEmpty) return;
                final updatedProfile = FamilyMemberProfile(
                  id: existing?.id ?? const Uuid().v4(),
                  name: nameCtrl.text.trim(),
                  roleOrAge: roleCtrl.text.trim().isEmpty
                      ? (isFil ? 'Miyembro' : 'Member')
                      : roleCtrl.text.trim(),
                  bloodType: bloodType,
                  medicalConditions: medCtrl.text.trim().isEmpty
                      ? (isFil ? 'Wala' : 'None')
                      : medCtrl.text.trim(),
                );
                setState(() {
                  if (isEdit) {
                    final idx =
                        _members.indexWhere((m) => m.id == existing.id);
                    if (idx != -1) {
                      _members[idx] = updatedProfile;
                    }
                  } else {
                    _members.add(updatedProfile);
                  }
                });
                Navigator.pop(ctx);
                _savePlan();
              },
              child: Text(
                isEdit
                    ? (isFil ? 'I-save' : 'Save')
                    : (isFil ? 'Idagdag' : 'Add'),
              ),
            ),
          ],
        ),
      ),
    ).then((_) {
      Future.delayed(const Duration(milliseconds: 350), () {
        nameCtrl.dispose();
        roleCtrl.dispose();
        medCtrl.dispose();
      });
    });
  }
}
