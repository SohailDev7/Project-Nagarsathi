import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/municipality.dart';
import '../model/official_info.dart';
import '../repo/official_info_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_ranjana_text.dart';
import '../widgets/ns_route.dart';
import '../widgets/official_info_widgets.dart';
import 'ward_info_screen.dart';

/// Public information screen for a municipality: mayor and deputy mayor,
/// CEO, spokesperson, municipal office, departments, all wards, budget,
/// notices, map and source details.
class MunicipalityInfoScreen extends StatefulWidget {
  const MunicipalityInfoScreen({
    super.key,
    required this.municipality,
    this.service,
  });

  final Municipality municipality;
  final OfficialInfoService? service;

  @override
  State<MunicipalityInfoScreen> createState() => _MunicipalityInfoScreenState();
}

class _MunicipalityInfoScreenState extends State<MunicipalityInfoScreen> {
  OfficialInfoService get _service =>
      widget.service ?? OfficialInfoService.shared;

  OfficialInfoData? _data;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await _service.load();
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _openWard(int wardNumber) {
    Navigator.of(context).push(
      NsPageRoute<void>(
        builder: (_) => WardInfoScreen(
          municipality: widget.municipality,
          wardNumber: wardNumber,
          service: widget.service,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Scaffold(
      body: NsBackground(
        ambientGlow: true,
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 2, 16, 0),
                child: Row(
                  children: [
                    const NsBackButton(),
                    const SizedBox(width: 2),
                    Expanded(
                      child: Text(
                        strings.yourMunicipalityInfo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _failed || _data == null
                    ? _MunicipalityErrorState(onRetry: _load)
                    : _buildContent(context, _data!, strings),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    OfficialInfoData data,
    AppStrings strings,
  ) {
    final tokens = NsColors.of(context);
    final nepali = strings.languageCode == 'ne';
    final info = data.municipality(widget.municipality.code);

    if (info == null) {
      return _MunicipalityErrorState(onRetry: _load);
    }

    final name = info.name(nepali: nepali).isNotEmpty
        ? info.name(nepali: nepali)
        : widget.municipality.name;
    final otherName = nepali ? info.nameEn : info.nameNe;
    final wardCount = info.wardCount > 0
        ? info.wardCount
        : widget.municipality.wardCount;
    final address = info.officeAddress(nepali: nepali);
    final hours = info.officeHours(nepali: nepali);
    final mapFallback = info.officeAddressEn.isNotEmpty
        ? '${info.officeAddressEn}, ${info.nameEn}'
        : info.nameEn;
    final hasMap =
        (info.mapLat != null && info.mapLng != null) || mapFallback.isNotEmpty;

    final leaders = <OfficialPerson>[
      info.mayor,
      if (info.deputyMayor != null) info.deputyMayor!,
      info.ceo,
      info.spokesperson,
    ];

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 44),
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: NsRanjanaText(
                NsRanjanaText.yourMunicipality,
                size: 34,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              strings.yourMunicipalityInfo,
              style: TextStyle(
                fontSize: 28,
                height: 1.1,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              name,
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            if (otherName.isNotEmpty && otherName != name) ...[
              const SizedBox(height: 1),
              Text(
                otherName,
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  fontWeight: FontWeight.w600,
                  color: tokens.muted,
                ),
              ),
            ],
            const SizedBox(height: 22),

            // ── Key officials ──────────────────────────────────────────────
            NsIosSectionTitle(strings.keyOfficials),
            for (var i = 0; i < leaders.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              OfficialPersonCard(person: leaders[i], highlight: i == 0),
            ],
            const SizedBox(height: 22),

            // ── Municipality office ────────────────────────────────────────
            NsIosSectionTitle(strings.municipalityOffice),
            NsIosGroup(
              children: [
                if (address.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.mapPin,
                    label: strings.officeAddress,
                    value: address,
                  ),
                if (info.officePhone.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.phone,
                    label: strings.officePhone,
                    value: info.officePhone,
                    onTap: () => openOfficialUrl('tel:${info.officePhone}'),
                  ),
                if (info.officeEmail.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.mail,
                    label: strings.officeEmail,
                    value: info.officeEmail,
                    onTap: () =>
                        openOfficialUrl('mailto:${info.officeEmail}'),
                  ),
                if (info.website.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.globe,
                    label: strings.officeWebsite,
                    value: info.website,
                    onTap: () => openOfficialUrl(info.website),
                  ),
                if (hours.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.clock,
                    label: strings.officeHours,
                    value: hours,
                  ),
                OfficialInfoTile(
                  icon: LucideIcons.building2,
                  label: strings.wards,
                  value: strings.wardCountLabel(wardCount),
                ),
              ],
            ),
            const SizedBox(height: 22),

            // ── All wards ──────────────────────────────────────────────────
            NsIosSectionTitle(strings.allWardsTitle),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var ward = 1; ward <= wardCount; ward++)
                  _WardTile(
                    label: strings.wardTitle(ward),
                    chairName: data
                            .ward(widget.municipality.code, ward)
                            ?.chairperson
                            .name(nepali: nepali) ??
                        '',
                    onTap: () => _openWard(ward),
                  ),
              ],
            ),
            const SizedBox(height: 22),

            // ── Departments ────────────────────────────────────────────────
            if (info.departments.isNotEmpty) ...[
              NsIosSectionTitle(
                '${strings.departments} (${info.departments.length})',
              ),
              NsIosGroup(
                children: [
                  for (final department in info.departments)
                    _DepartmentRow(
                      department: department,
                      nepali: nepali,
                    ),
                ],
              ),
              const SizedBox(height: 22),
            ],

            // ── Budget and projects ────────────────────────────────────────
            NsIosSectionTitle(strings.budgetAndProjects),
            NsIosGroup(
              children: [
                if (info.budgetTitle(nepali: nepali).isNotEmpty ||
                    info.budgetUrl.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.wallet,
                    label: strings.annualBudget,
                    value: info.budgetTitle(nepali: nepali).isNotEmpty
                        ? info.budgetTitle(nepali: nepali)
                        : strings.annualBudget,
                    onTap: info.budgetUrl.isEmpty
                        ? null
                        : () => openOfficialUrl(info.budgetUrl),
                  ),
                if (info.projectsUrl.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.clipboardList,
                    label: strings.projectsAndPlans,
                    value: info.projectsUrl,
                    onTap: () => openOfficialUrl(info.projectsUrl),
                  ),
              ],
            ),
            const SizedBox(height: 22),

            // ── Notices ────────────────────────────────────────────────────
            if (info.notices.isNotEmpty) ...[
              NsIosSectionTitle(strings.notices),
              NsIosGroup(
                children: [
                  for (final notice in info.notices)
                    OfficialNoticeRow(notice: notice),
                ],
              ),
              const SizedBox(height: 22),
            ],

            // ── Map and directions ─────────────────────────────────────────
            if (hasMap) ...[
              NsIosSectionTitle(strings.mapAndDirections),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => openOfficialDirections(
                        latitude: info.mapLat,
                        longitude: info.mapLng,
                        fallbackQuery: mapFallback,
                      ),
                      icon: const Icon(LucideIcons.map, size: 18),
                      label: Text(strings.viewOnMap),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => openOfficialDirections(
                        latitude: info.mapLat,
                        longitude: info.mapLng,
                        fallbackQuery: mapFallback,
                        directions: true,
                      ),
                      icon: const Icon(LucideIcons.navigation, size: 18),
                      label: Text(strings.getDirections),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),
            ],

            // ── Source and last updated ────────────────────────────────────
            NsIosSectionTitle(strings.sourceAndUpdated),
            NsIosGroup(
              children: [
                if (info.sourceUrl.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.badgeCheck,
                    label: strings.officialSource,
                    value: info.sourceUrl,
                    onTap: () => openOfficialUrl(info.sourceUrl),
                  ),
                if (info.updatedAt.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.refreshCcw,
                    label: strings.lastUpdated,
                    value: info.updatedAt,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WardTile extends StatelessWidget {
  const _WardTile({
    required this.label,
    required this.chairName,
    required this.onTap,
  });

  final String label;
  final String chairName;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Wrap gives loose constraints; size each tile from the screen width.
        final width = (MediaQuery.sizeOf(context).width.clamp(0, 640) - 42) / 2;
        return Material(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              width: width,
              constraints: const BoxConstraints(minHeight: 64),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: tokens.hairline),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: tokens.heading,
                          ),
                        ),
                        if (chairName.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            chairName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: tokens.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(
                    LucideIcons.chevronRight,
                    size: 20,
                    color: tokens.muted.withValues(alpha: 0.65),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DepartmentRow extends StatelessWidget {
  const _DepartmentRow({required this.department, required this.nepali});

  final OfficialDepartment department;
  final bool nepali;

  @override
  Widget build(BuildContext context) {
    final name = department.name(nepali: nepali);
    final details = [
      if (department.phone.isNotEmpty) department.phone,
      if (department.address.isNotEmpty) department.address,
    ].join(' · ');
    return NsIosRow(
      icon: LucideIcons.building2,
      title: name.isNotEmpty ? name : department.nameEn,
      subtitle: details.isEmpty ? null : details,
      onTap: department.phone.isEmpty
          ? null
          : () => openOfficialUrl('tel:${department.phone}'),
    );
  }
}

class _MunicipalityErrorState extends StatelessWidget {
  const _MunicipalityErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.triangleAlert, size: 40, color: tokens.muted),
            const SizedBox(height: 12),
            Text(
              strings.officialInfoLoadFailed,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: Text(strings.retry)),
          ],
        ),
      ),
    );
  }
}
