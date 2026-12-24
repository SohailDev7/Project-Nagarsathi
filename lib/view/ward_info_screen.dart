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
import '../widgets/official_info_widgets.dart';

/// Public information screen for one ward: chairperson, ward committee,
/// ward office, population/area, budget, notices, map and source details.
class WardInfoScreen extends StatefulWidget {
  const WardInfoScreen({
    super.key,
    required this.municipality,
    required this.wardNumber,
    this.service,
  });

  final Municipality municipality;
  final int wardNumber;
  final OfficialInfoService? service;

  @override
  State<WardInfoScreen> createState() => _WardInfoScreenState();
}

class _WardInfoScreenState extends State<WardInfoScreen> {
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
                        strings.yourWardInfo,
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
                    ? _ErrorState(onRetry: _load)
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
    final municipality = data.municipality(widget.municipality.code);
    final ward = data.ward(widget.municipality.code, widget.wardNumber);

    if (ward == null) {
      return _ErrorState(onRetry: _load);
    }

    final municipalityName = municipality?.name(nepali: nepali) ??
        widget.municipality.name;
    final mapFallback = ward.addressEn.isNotEmpty
        ? '${ward.addressEn}, ${widget.municipality.name}'
        : '${strings.wardTitle(widget.wardNumber)}, ${widget.municipality.name}';
    final hasMap =
        (ward.mapLat != null && ward.mapLng != null) || mapFallback.isNotEmpty;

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
                NsRanjanaText.yourWard,
                size: 38,
                color: tokens.heading,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              strings.yourWardInfo,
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
              '${strings.wardTitle(widget.wardNumber)} · $municipalityName',
              style: TextStyle(
                fontSize: 13.5,
                height: 1.4,
                fontWeight: FontWeight.w700,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 22),

            // ── Chairperson ────────────────────────────────────────────────
            NsIosSectionTitle(strings.wardChairperson),
            OfficialPersonCard(person: ward.chairperson, highlight: true),
            const SizedBox(height: 22),

            // ── Ward office ────────────────────────────────────────────────
            NsIosSectionTitle(strings.wardOffice),
            _WardOfficeGroup(ward: ward, strings: strings),
            const SizedBox(height: 22),

            // ── Ward committee ─────────────────────────────────────────────
            if (ward.members.isNotEmpty) ...[
              NsIosSectionTitle(
                '${strings.wardCommitteeMembers} (${ward.members.length})',
              ),
              NsIosGroup(
                children: [
                  for (final member in ward.members)
                    _CommitteeMemberTile(person: member),
                ],
              ),
              const SizedBox(height: 22),
            ],

            // ── Budget and projects ────────────────────────────────────────
            NsIosSectionTitle(strings.budgetAndProjects),
            NsIosGroup(
              children: [
                if (ward.budgetTitle(nepali: nepali).isNotEmpty ||
                    ward.budgetUrl.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.wallet,
                    label: strings.annualBudget,
                    value: ward.budgetTitle(nepali: nepali).isNotEmpty
                        ? ward.budgetTitle(nepali: nepali)
                        : strings.annualBudget,
                    onTap: ward.budgetUrl.isEmpty
                        ? null
                        : () => openOfficialUrl(ward.budgetUrl),
                  ),
                if (ward.projectsUrl.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.clipboardList,
                    label: strings.projectsAndPlans,
                    value: ward.projectsUrl,
                    onTap: () => openOfficialUrl(ward.projectsUrl),
                  ),
              ],
            ),
            const SizedBox(height: 22),

            // ── Notices ────────────────────────────────────────────────────
            if (ward.notices.isNotEmpty) ...[
              NsIosSectionTitle(strings.notices),
              NsIosGroup(
                children: [
                  for (final notice in ward.notices)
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
                        latitude: ward.mapLat,
                        longitude: ward.mapLng,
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
                        latitude: ward.mapLat,
                        longitude: ward.mapLng,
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
                if (ward.sourceUrl.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.badgeCheck,
                    label: strings.officialSource,
                    value: ward.sourceUrl,
                    onTap: () => openOfficialUrl(ward.sourceUrl),
                  ),
                if (ward.updatedAt.isNotEmpty)
                  OfficialInfoTile(
                    icon: LucideIcons.refreshCcw,
                    label: strings.lastUpdated,
                    value: ward.updatedAt,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _WardOfficeGroup extends StatelessWidget {
  const _WardOfficeGroup({required this.ward, required this.strings});

  final WardOfficialInfo ward;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final nepali = strings.languageCode == 'ne';
    final address = ward.address(nepali: nepali);
    final hours = ward.officeHours(nepali: nepali);
    final landmarks = ward.landmarks(nepali: nepali);
    final population = ward.population;
    final area = ward.areaSqKm;

    final tiles = <Widget>[
      if (address.isNotEmpty)
        OfficialInfoTile(
          icon: LucideIcons.mapPin,
          label: strings.officeAddress,
          value: address,
        ),
      if (ward.officePhone.isNotEmpty)
        OfficialInfoTile(
          icon: LucideIcons.phone,
          label: strings.officePhone,
          value: ward.officePhone,
          onTap: () => openOfficialUrl('tel:${ward.officePhone}'),
        ),
      if (ward.officeEmail.isNotEmpty)
        OfficialInfoTile(
          icon: LucideIcons.mail,
          label: strings.officeEmail,
          value: ward.officeEmail,
          onTap: () => openOfficialUrl('mailto:${ward.officeEmail}'),
        ),
      if (hours.isNotEmpty)
        OfficialInfoTile(
          icon: LucideIcons.clock,
          label: strings.officeHours,
          value: hours,
        ),
      if (population != null)
        OfficialInfoTile(
          icon: LucideIcons.users,
          label: strings.population,
          value: formatOfficialNumber(population),
        ),
      if (area != null)
        OfficialInfoTile(
          icon: LucideIcons.ruler,
          label: strings.area,
          value: '${formatOfficialNumber(area)} km²',
        ),
      if (landmarks.isNotEmpty)
        OfficialInfoTile(
          icon: LucideIcons.compass,
          label: strings.landmarks,
          value: landmarks,
        ),
    ];

    if (tiles.isEmpty) {
      return NsIosGroup(
        children: [
          OfficialInfoTile(
            icon: LucideIcons.info,
            label: strings.wardOffice,
            value: strings.officialInfoLoadFailed,
          ),
        ],
      );
    }
    return NsIosGroup(children: tiles);
  }
}

class _CommitteeMemberTile extends StatelessWidget {
  const _CommitteeMemberTile({required this.person});

  final OfficialPerson person;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    final nepali = strings.languageCode == 'ne';
    final name = person.name(nepali: nepali);
    final other = person.otherName(nepali: nepali);
    final role = person.role(nepali: nepali);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OfficialAvatar(person: person, size: 46),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (name.isNotEmpty)
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: tokens.heading,
                    ),
                  ),
                if (other.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    other,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: tokens.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  role,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: tokens.muted,
                  ),
                ),
              ],
            ),
          ),
          if (person.phone.isNotEmpty)
            IconButton(
              tooltip: person.phone,
              onPressed: () => openOfficialUrl('tel:${person.phone}'),
              icon: Icon(LucideIcons.phone, color: tokens.accentText),
            ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});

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
