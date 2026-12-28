import 'package:picons/picons.dart';
import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../model/municipality.dart';
import '../model/official_info.dart';
import '../repo/official_info_service.dart';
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
    final data = _data;
    final info = data?.municipality(widget.municipality.code);
    final nepali = strings.languageCode == 'ne';

    final name = (info?.name(nepali: nepali) ?? '').isNotEmpty
        ? info!.name(nepali: nepali)
        : widget.municipality.name;
    final otherName = info == null ? '' : (nepali ? info.nameEn : info.nameNe);

    final Widget body;
    if (_loading) {
      body = const OfficialLoading();
    } else if (_failed || data == null || info == null) {
      body = OfficialError(onRetry: _load);
    } else {
      body = _MunicipalitySections(
        data: data,
        info: info,
        strings: strings,
        municipality: widget.municipality,
        onOpenWard: _openWard,
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          Positioned.fill(
            child: OfficialBackdrop(
              grand: true,
              child: ListView(
                padding: EdgeInsets.only(
                  bottom: 32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  OfficialHero(
                    grand: true,
                    ranjanaTitle: NsRanjanaText.yourMunicipality,
                    title: strings.yourMunicipalityInfo,
                    nameLine: name,
                    otherNameLine: otherName,
                    bannerAsset: 'assets/images/heritage_municipality_banner.jpg',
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

class _MunicipalitySections extends StatelessWidget {
  const _MunicipalitySections({
    required this.data,
    required this.info,
    required this.strings,
    required this.municipality,
    required this.onOpenWard,
  });

  final OfficialInfoData data;
  final MunicipalityOfficialInfo info;
  final AppStrings strings;
  final Municipality municipality;
  final ValueChanged<int> onOpenWard;

  @override
  Widget build(BuildContext context) {
    final p = OfficialPalette.of(context);
    final nepali = strings.languageCode == 'ne';
    final wardCount =
        info.wardCount > 0 ? info.wardCount : municipality.wardCount;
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

    final officeTiles = <Widget>[
      if (address.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.mapPin,
          label: strings.officeAddress,
          value: address,
        ),
      if (info.officePhone.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.phone,
          label: strings.officePhone,
          value: info.officePhone,
          onTap: () => openOfficialUrl('tel:${info.officePhone}'),
        ),
      if (info.officeEmail.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.envelope,
          label: strings.officeEmail,
          value: info.officeEmail,
          onTap: () => openOfficialUrl('mailto:${info.officeEmail}'),
        ),
      if (info.website.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.globe,
          label: strings.officeWebsite,
          value: info.website,
          onTap: () => openOfficialUrl(info.website),
        ),
      if (hours.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.clock,
          label: strings.officeHours,
          value: hours,
        ),
      OfficialInfoTile(
        icon: PiconsFill.buildings,
        label: strings.wards,
        value: strings.wardCountLabel(wardCount),
      ),
    ];

    final budgetTiles = <Widget>[
      if (info.budgetTitle(nepali: nepali).isNotEmpty ||
          info.budgetUrl.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.wallet,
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
          icon: PiconsFill.clipboardText,
          label: strings.projectsAndPlans,
          value: info.projectsUrl,
          onTap: () => openOfficialUrl(info.projectsUrl),
        ),
    ];

    final sourceTiles = <Widget>[
      if (info.sourceUrl.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.sealCheck,
          label: strings.officialSource,
          value: info.sourceUrl,
          onTap: () => openOfficialUrl(info.sourceUrl),
        ),
      if (info.updatedAt.isNotEmpty)
        OfficialInfoTile(
          icon: PiconsFill.arrowsClockwise,
          label: strings.lastUpdated,
          value: info.updatedAt,
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Profile: key officials ─────────────────────────────────────────
        OfficialSectionTitle(
          strings.municipalityProfile,
          icon: PiconsFill.crown,
        ),
        for (var i = 0; i < leaders.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          OfficialPersonCard(person: leaders[i], highlight: i == 0),
        ],
        const SizedBox(height: 22),

        // ── Quick actions ──────────────────────────────────────────────────
        OfficialSectionTitle(strings.quickActions, icon: PiconsFill.phone),
        OfficialQuickActions(
          actions: [
            if (info.officePhone.isNotEmpty)
              OfficialQuickAction(
                icon: PiconsFill.phone,
                label: strings.officePhone,
                onTap: () => openOfficialUrl('tel:${info.officePhone}'),
              ),
            if (info.officeEmail.isNotEmpty)
              OfficialQuickAction(
                icon: PiconsFill.envelope,
                label: strings.officeEmail,
                onTap: () => openOfficialUrl('mailto:${info.officeEmail}'),
              ),
            if (hasMap)
              OfficialQuickAction(
                icon: PiconsFill.mapTrifold,
                label: strings.viewOnMap,
                onTap: () => openOfficialDirections(
                  latitude: info.mapLat,
                  longitude: info.mapLng,
                  fallbackQuery: mapFallback,
                ),
              ),
          ],
        ),
        const SizedBox(height: 22),

        // ── Municipality office ────────────────────────────────────────────
        OfficialSectionTitle(
          strings.municipalityOffice,
          icon: PiconsFill.buildings,
        ),
        OfficialCard(
          padding: EdgeInsets.zero,
          child: Column(children: _separated(officeTiles, p)),
        ),
        const SizedBox(height: 22),

        // ── Departments ────────────────────────────────────────────────────
        if (info.departments.isNotEmpty) ...[
          OfficialSectionTitle(
            '${strings.departments} (${info.departments.length})',
            icon: PiconsFill.identificationBadge,
          ),
          OfficialCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: _separated(
                [
                  for (final department in info.departments)
                    OfficialDepartmentRow(
                      department: department,
                      nepali: nepali,
                    ),
                ],
                p,
              ),
            ),
          ),
          const SizedBox(height: 22),
        ],

        // ── All wards ──────────────────────────────────────────────────────
        OfficialSectionTitle(strings.allWardsTitle, icon: PiconsFill.mapPin),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.maxWidth - 10) / 2;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var ward = 1; ward <= wardCount; ward++)
                  SizedBox(
                    width: width,
                    child: OfficialWardTile(
                      label: strings.wardTitle(ward),
                      chairName: data
                              .ward(municipality.code, ward)
                              ?.chairperson
                              .name(nepali: nepali) ??
                          '',
                      onTap: () => onOpenWard(ward),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 22),

        // ── Services: budget, projects and notices ─────────────────────────
        if (budgetTiles.isNotEmpty || info.notices.isNotEmpty) ...[
          OfficialSectionTitle(strings.services, icon: PiconsFill.clipboardText),
          if (budgetTiles.isNotEmpty)
            OfficialCard(
              padding: EdgeInsets.zero,
              child: Column(children: _separated(budgetTiles, p)),
            ),
          if (budgetTiles.isNotEmpty && info.notices.isNotEmpty)
            const SizedBox(height: 12),
          if (info.notices.isNotEmpty)
            OfficialCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: _separated(
                  [
                    for (final notice in info.notices)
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
                      latitude: info.mapLat,
                      longitude: info.mapLng,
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
                      latitude: info.mapLat,
                      longitude: info.mapLng,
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
