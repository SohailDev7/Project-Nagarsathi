import 'package:picons/picons.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/municipality.dart';
import '../model/official_info.dart';
import '../repo/official_info_service.dart';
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
    final data = _data;
    final ward = data?.ward(widget.municipality.code, widget.wardNumber);
    final municipality = data?.municipality(widget.municipality.code);
    final nepali = strings.languageCode == 'ne';
    final municipalityName =
        municipality?.name(nepali: nepali) ?? widget.municipality.name;

    final Widget body;
    if (_loading) {
      body = const OfficialLoading();
    } else if (_failed || data == null || ward == null) {
      body = OfficialError(onRetry: _load);
    } else {
      body = _WardSections(
        ward: ward,
        strings: strings,
        wardNumber: widget.wardNumber,
        municipalityName: municipalityName,
        municipalityCode: widget.municipality.code,
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: OfficialBackdrop(
              child: ListView(
                padding: EdgeInsets.only(
                  bottom: 32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  OfficialHero(
                    ranjanaTitle: NsRanjanaText.yourWard,
                    title: strings.yourWardInfo,
                    nameLine:
                        '${strings.wardTitle(widget.wardNumber)} · $municipalityName',
                    bannerAsset: 'assets/images/heritage_ward_banner.jpg',
                  ),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
                        child: body,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 10,
            top: MediaQuery.paddingOf(context).top + 8,
            child: const OfficialHeroBackButton(),
          ),
        ],
      ),
    );
  }
}

class _WardSections extends StatelessWidget {
  const _WardSections({
    required this.ward,
    required this.strings,
    required this.wardNumber,
    required this.municipalityName,
    required this.municipalityCode,
  });

  final WardOfficialInfo ward;
  final AppStrings strings;
  final int wardNumber;
  final String municipalityName;
  final String municipalityCode;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final nepali = strings.languageCode == 'ne';
    final address = ward.address(nepali: nepali);
    final hours = ward.officeHours(nepali: nepali);
    final landmarks = ward.landmarks(nepali: nepali);
    final population = ward.population;
    final area = ward.areaSqKm;
    final mapFallback = ward.addressEn.isNotEmpty
        ? '${ward.addressEn}, $municipalityName'
        : '${strings.wardTitle(wardNumber)}, $municipalityName';
    final hasMap =
        (ward.mapLat != null && ward.mapLng != null) || mapFallback.isNotEmpty;

    final officeTiles = <Widget>[
      if (address.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.mapPin,
          label: strings.officeAddress,
          value: address,
        ),
      if (ward.officePhone.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.phone,
          label: strings.officePhone,
          value: ward.officePhone,
          onTap: () => openOfficialUrl('tel:${ward.officePhone}'),
        ),
      if (ward.officeEmail.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.envelope,
          label: strings.officeEmail,
          value: ward.officeEmail,
          onTap: () => openOfficialUrl('mailto:${ward.officeEmail}'),
        ),
      if (hours.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.clock,
          label: strings.officeHours,
          value: hours,
        ),
      if (landmarks.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.compass,
          label: strings.landmarks,
          value: landmarks,
        ),
    ];

    final budgetTiles = <Widget>[
      if (ward.budgetTitle(nepali: nepali).isNotEmpty ||
          ward.budgetUrl.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.wallet,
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
          icon: PiconsFill.clipboardText,
          label: strings.projectsAndPlans,
          value: ward.projectsUrl,
          onTap: () => openOfficialUrl(ward.projectsUrl),
        ),
    ];

    final sourceTiles = <Widget>[
      if (ward.sourceUrl.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.sealCheck,
          label: strings.officialSource,
          value: ward.sourceUrl,
          onTap: () => openOfficialUrl(ward.sourceUrl),
        ),
      if (ward.updatedAt.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.arrowsClockwise,
          label: strings.lastUpdated,
          value: ward.updatedAt,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Profile ────────────────────────────────────────────────────────
        OfficialSectionTitle(strings.wardProfile, icon: PiconsFill.users),
        OfficialPersonCard(person: ward.chairperson, highlight: true),
        if (population != null || area != null) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (population != null)
                OfficialStatChip(
                  icon: PiconsFill.users,
                  label: strings.population,
                  value: formatOfficialNumber(population),
                ),
              if (area != null)
                OfficialStatChip(
                  icon: PiconsFill.ruler,
                  label: strings.area,
                  value: '${formatOfficialNumber(area)} km²',
                ),
            ],
          ),
        ],
        const SizedBox(height: 22),

        // ── Quick actions ──────────────────────────────────────────────────
        OfficialSectionTitle(strings.quickActions, icon: PiconsFill.phone),
        OfficialQuickActions(
          actions: [
            if (ward.officePhone.isNotEmpty)
              OfficialQuickAction(
                icon: PiconsFill.phone,
                label: strings.officePhone,
                onTap: () => openOfficialUrl('tel:${ward.officePhone}'),
              ),
            if (ward.officeEmail.isNotEmpty)
              OfficialQuickAction(
                icon: PiconsFill.envelope,
                label: strings.officeEmail,
                onTap: () => openOfficialUrl('mailto:${ward.officeEmail}'),
              ),
            if (hasMap)
              OfficialQuickAction(
                icon: PiconsFill.mapTrifold,
                label: strings.viewOnMap,
                onTap: () => openOfficialDirections(
                  latitude: ward.mapLat,
                  longitude: ward.mapLng,
                  fallbackQuery: mapFallback,
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),

        // ── Ward office ────────────────────────────────────────────────────
        OfficialSectionTitle(strings.wardOffice, icon: PiconsFill.buildings),
        OfficialCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: officeTiles.isEmpty
                ? [
                    OfficialInfoTile(
                      icon: PiconsFill.info,
                      label: strings.wardOffice,
                      value: strings.officialInfoLoadFailed,
                    ),
                  ]
                : _separated(officeTiles, p),
          ),
        ),
        const SizedBox(height: 22),

        // ── People: ward committee ─────────────────────────────────────────
        if (ward.members.isNotEmpty) ...[
          OfficialSectionTitle(
            '${strings.wardCommitteeMembers} (${ward.members.length})',
            icon: PiconsFill.users,
          ),
          OfficialCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: _separated(
                [
                  for (final member in ward.members)
                    _CommitteeMemberTile(person: member),
                ],
                p,
              ),
            ),
          ),
          const SizedBox(height: 22),
        ],

        // ── Services: budget, projects and notices ─────────────────────────
        if (budgetTiles.isNotEmpty || ward.notices.isNotEmpty) ...[
          OfficialSectionTitle(strings.services, icon: PiconsFill.clipboardText),
          if (budgetTiles.isNotEmpty)
            OfficialCard(
              padding: EdgeInsets.zero,
              child: Column(children: _separated(budgetTiles, p)),
            ),
          if (budgetTiles.isNotEmpty && ward.notices.isNotEmpty)
            const SizedBox(height: 12),
          if (ward.notices.isNotEmpty)
            OfficialCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: _separated(
                  [
                    for (final notice in ward.notices)
                      OfficialNoticeRow(notice: notice),
                  ],
                  p,
                ),
              ),
            ),
          const SizedBox(height: 22),
        ],

        // ── Map and directions ─────────────────────────────────────────────
        if (hasMap) ...[
          OfficialSectionTitle(
            strings.mapAndDirections,
            icon: PiconsFill.mapTrifold,
          ),
          OfficialCard(
            child: Row(
              children: [
                Expanded(
                  child: OfficialSecondaryButton(
                    label: strings.viewOnMap,
                    icon: PiconsFill.mapTrifold,
                    onPressed: () => openOfficialDirections(
                      latitude: ward.mapLat,
                      longitude: ward.mapLng,
                      fallbackQuery: mapFallback,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OfficialPrimaryButton(
                    label: strings.getDirections,
                    icon: PiconsFill.navigationArrow,
                    onPressed: () => openOfficialDirections(
                      latitude: ward.mapLat,
                      longitude: ward.mapLng,
                      fallbackQuery: mapFallback,
                      directions: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
        ],

        // ── Source and last updated ────────────────────────────────────────
        if (sourceTiles.isNotEmpty) ...[
          OfficialSectionTitle(
            strings.sourceAndUpdated,
            icon: PiconsFill.sealCheck,
          ),
          OfficialCard(
            padding: EdgeInsets.zero,
            child: Column(children: _separated(sourceTiles, p)),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

List<Widget> _separated(List<Widget> tiles, OfficialPalette p) {
  final children = <Widget>[];
  for (var i = 0; i < tiles.length; i++) {
    if (i > 0) {
      children.add(
        Divider(
          height: 0.6,
          thickness: 0.6,
          indent: 16,
          endIndent: 16,
          color: p.line.withValues(alpha: p.isDark ? 0.55 : 0.85),
        ),
      );
    }
    children.add(tiles[i]);
  }
  return children;
}

class _CommitteeMemberTile extends StatelessWidget {
  const _CommitteeMemberTile({required this.person});

  final OfficialPerson person;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final p = OfficialPalette.of(context);
    final nepali = strings.languageCode == 'ne';
    final name = person.name(nepali: nepali);
    final other = person.otherName(nepali: nepali);
    final role = person.role(nepali: nepali);

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          OfficialAvatar(person: person, size: 42),
          const SizedBox(width: 10),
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
                      color: p.ink,
                    ),
                  ),
                if (other.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    other,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: p.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Text(
                  role,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.3,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              ],
            ),
          ),
          if (person.phone.isNotEmpty)
            IconButton(
              tooltip: person.phone,
              onPressed: () => openOfficialUrl('tel:${person.phone}'),
              icon: Icon(PiconsFill.phone, color: p.accent),
            ),
        ],
      ),
    );
  }
}
