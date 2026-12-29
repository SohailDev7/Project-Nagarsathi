import 'package:material_ui/material_ui.dart';

import '../constants/app_strings.dart';
import '../constants/app_theme.dart';
import '../model/municipality.dart';
import '../model/official_info.dart';
import '../repo/official_info_service.dart';
import '../widgets/ns_back_button.dart';
import '../widgets/ns_background.dart';
import '../widgets/ns_ios_widgets.dart';
import '../widgets/ns_route.dart';
import '../widgets/ns_shimmer.dart';

/// Shimmer cards that match the editor form while the first load runs.
class _EditorSkeleton extends StatelessWidget {
  const _EditorSkeleton();

  @override
  Widget build(BuildContext context) {
    return NsShimmer(
      key: const Key('official-info-loading'),
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          for (var index = 0; index < 3; index++) ...[
            if (index > 0) const SizedBox(height: 12),
            const NsSkeletonCard(
              radius: 16,
              padding: EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NsSkeletonLine(widthFactor: 0.4, height: 10),
                  SizedBox(height: 12),
                  NsSkeletonBox(height: 44, radius: 12),
                  SizedBox(height: 10),
                  NsSkeletonLine(widthFactor: 0.85),
                  SizedBox(height: 7),
                  NsSkeletonLine(widthFactor: 0.6),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Super-admin editor for official ward and municipality information.
///
/// Edits are written straight to Firestore (`municipalities/{code}` and
/// `municipalities/{code}/wards/{n}`), which overrides the bundled asset for
/// every citizen on the next load.
class OfficialInfoEditorScreen extends StatefulWidget {
  const OfficialInfoEditorScreen({super.key, this.service});

  final OfficialInfoService? service;

  @override
  State<OfficialInfoEditorScreen> createState() =>
      _OfficialInfoEditorScreenState();
}

class _OfficialInfoEditorScreenState extends State<OfficialInfoEditorScreen> {
  OfficialInfoService get _service =>
      widget.service ?? OfficialInfoService.shared;

  OfficialInfoData? _data;
  bool _loading = true;
  bool _failed = false;
  String _selectedCode = Municipality.kmc.code;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final data = await _service.load(forceRefresh: force);
      if (!mounted) return;
      final codes = data.municipalities.keys.toList();
      if (codes.isNotEmpty && !codes.contains(_selectedCode)) {
        _selectedCode = codes.first;
      }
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

  Future<void> _openMunicipality(MunicipalityOfficialInfo info) async {
    final saved = await Navigator.of(context).push<bool>(
      NsPageRoute<bool>(
        builder: (_) =>
            _MunicipalityEditorScreen(info: info, service: _service),
      ),
    );
    if (saved == true && mounted) await _load(force: true);
  }

  Future<void> _openWard(WardOfficialInfo ward) async {
    final saved = await Navigator.of(context).push<bool>(
      NsPageRoute<bool>(
        builder: (_) => _WardEditorScreen(ward: ward, service: _service),
      ),
    );
    if (saved == true && mounted) await _load(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);

    return Scaffold(
      body: NsBackground(
        staff: true,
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
                        strings.officialInfoEditor,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: tokens.heading,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: strings.retry,
                      onPressed: () => _load(force: true),
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? const _EditorSkeleton()
                    : _failed || _data == null
                    ? _EditorMessage(
                        message: strings.officialInfoLoadFailed,
                        actionLabel: strings.retry,
                        onAction: () => _load(force: true),
                      )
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
    final codes = data.municipalities.keys.toList()..sort();
    if (!codes.contains(_selectedCode) && codes.isNotEmpty) {
      _selectedCode = codes.first;
    }
    final municipality = data.municipality(_selectedCode);
    final wards = data.wards[_selectedCode] ?? const <int, WardOfficialInfo>{};
    final wardNumbers = wards.keys.toList()..sort();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final code in codes)
                  ChoiceChip(
                    label: Text(
                      data.municipality(code)?.name(nepali: false) ?? code,
                    ),
                    selected: code == _selectedCode,
                    onSelected: (_) => setState(() => _selectedCode = code),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            if (municipality != null) ...[
              NsIosSectionTitle(strings.yourMunicipalityInfo),
              NsIosGroup(
                children: [
                  NsIosRow(
                    icon: Icons.account_balance_rounded,
                    title: municipality.nameEn.isNotEmpty
                        ? municipality.nameEn
                        : municipality.nameNe,
                    subtitle:
                        '${strings.yourMunicipalityInfo} · ${municipality.code}',
                    chevron: true,
                    onTap: () => _openMunicipality(municipality),
                  ),
                ],
              ),
              const SizedBox(height: 20),
            ],
            NsIosSectionTitle(
              '${strings.allWardsTitle} (${wardNumbers.length})',
            ),
            NsIosGroup(
              children: [
                for (final number in wardNumbers)
                  NsIosRow(
                    icon: Icons.location_on_outlined,
                    title:
                        '${strings.wardTitle(number)} — ${wards[number]!.chairperson.name(nepali: false)}',
                    subtitle: wards[number]!.addressEn,
                    chevron: true,
                    onTap: () => _openWard(wards[number]!),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MunicipalityEditorScreen extends StatefulWidget {
  const _MunicipalityEditorScreen({required this.info, required this.service});

  final MunicipalityOfficialInfo info;
  final OfficialInfoService service;

  @override
  State<_MunicipalityEditorScreen> createState() =>
      _MunicipalityEditorScreenState();
}

class _MunicipalityEditorScreenState extends State<_MunicipalityEditorScreen> {
  late final TextEditingController _nameEn;
  late final TextEditingController _nameNe;
  late final TextEditingController _addressEn;
  late final TextEditingController _addressNe;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _website;
  late final TextEditingController _hoursEn;
  late final TextEditingController _hoursNe;
  late final TextEditingController _budgetTitleEn;
  late final TextEditingController _budgetTitleNe;
  late final TextEditingController _budgetUrl;
  late final TextEditingController _projectsUrl;
  late final TextEditingController _sourceUrl;
  late final TextEditingController _updatedAt;
  late final TextEditingController _mapLat;
  late final TextEditingController _mapLng;

  OfficialPerson _mayor = const OfficialPerson();
  OfficialPerson? _deputyMayor;
  OfficialPerson _ceo = const OfficialPerson();
  OfficialPerson _spokesperson = const OfficialPerson();
  late List<OfficialNotice> _notices;
  late List<OfficialDepartment> _departments;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final info = widget.info;
    _nameEn = TextEditingController(text: info.nameEn);
    _nameNe = TextEditingController(text: info.nameNe);
    _addressEn = TextEditingController(text: info.officeAddressEn);
    _addressNe = TextEditingController(text: info.officeAddressNe);
    _phone = TextEditingController(text: info.officePhone);
    _email = TextEditingController(text: info.officeEmail);
    _website = TextEditingController(text: info.website);
    _hoursEn = TextEditingController(text: info.officeHoursEn);
    _hoursNe = TextEditingController(text: info.officeHoursNe);
    _budgetTitleEn = TextEditingController(text: info.budgetTitleEn);
    _budgetTitleNe = TextEditingController(text: info.budgetTitleNe);
    _budgetUrl = TextEditingController(text: info.budgetUrl);
    _projectsUrl = TextEditingController(text: info.projectsUrl);
    _sourceUrl = TextEditingController(text: info.sourceUrl);
    _updatedAt = TextEditingController(text: info.updatedAt);
    _mapLat = TextEditingController(
      text: info.mapLat == null ? '' : '${info.mapLat}',
    );
    _mapLng = TextEditingController(
      text: info.mapLng == null ? '' : '${info.mapLng}',
    );
    _mayor = info.mayor;
    _deputyMayor = info.deputyMayor;
    _ceo = info.ceo;
    _spokesperson = info.spokesperson;
    _notices = List<OfficialNotice>.from(info.notices);
    _departments = List<OfficialDepartment>.from(info.departments);
  }

  @override
  void dispose() {
    for (final controller in [
      _nameEn,
      _nameNe,
      _addressEn,
      _addressNe,
      _phone,
      _email,
      _website,
      _hoursEn,
      _hoursNe,
      _budgetTitleEn,
      _budgetTitleNe,
      _budgetUrl,
      _projectsUrl,
      _sourceUrl,
      _updatedAt,
      _mapLat,
      _mapLng,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String _t(BuildContext context, String en, String ne) =>
      context.l10n.languageCode == 'ne' ? ne : en;

  Future<void> _editPerson(String key) async {
    final label = switch (key) {
      'mayor' => _t(context, 'Mayor', 'नगर प्रमुख'),
      'deputyMayor' => _t(context, 'Deputy Mayor', 'उपप्रमुख'),
      'ceo' => _t(
        context,
        'Chief Administrative Officer',
        'प्रमुख प्रशासकीय अधिकृत',
      ),
      _ => _t(context, 'Spokesperson', 'प्रवक्ता'),
    };
    final current = switch (key) {
      'mayor' => _mayor,
      'deputyMayor' => _deputyMayor,
      'ceo' => _ceo,
      _ => _spokesperson,
    };
    final updated = await showOfficialPersonEditor(
      context,
      title: label,
      initial: current,
    );
    if (updated == null || !mounted) return;
    setState(() {
      switch (key) {
        case 'mayor':
          _mayor = updated;
        case 'deputyMayor':
          _deputyMayor = updated;
        case 'ceo':
          _ceo = updated;
        default:
          _spokesperson = updated;
      }
    });
  }

  Future<void> _addNotice({OfficialNotice? initial, int? index}) async {
    final result = await showOfficialNoticeEditor(context, initial: initial);
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _notices = [..._notices, result];
      } else {
        _notices = List<OfficialNotice>.from(_notices)..[index] = result;
      }
    });
  }

  Future<void> _addDepartment({OfficialDepartment? initial, int? index}) async {
    final result = await showOfficialDepartmentEditor(
      context,
      initial: initial,
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _departments = [..._departments, result];
      } else {
        _departments = List<OfficialDepartment>.from(_departments)
          ..[index] = result;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final strings = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    final updated = MunicipalityOfficialInfo(
      code: widget.info.code,
      nameEn: _nameEn.text.trim(),
      nameNe: _nameNe.text.trim(),
      mayor: _mayor,
      deputyMayor: _deputyMayor,
      ceo: _ceo,
      spokesperson: _spokesperson,
      officeAddressEn: _addressEn.text.trim(),
      officeAddressNe: _addressNe.text.trim(),
      officePhone: _phone.text.trim(),
      officeEmail: _email.text.trim(),
      website: _website.text.trim(),
      officeHoursEn: _hoursEn.text.trim(),
      officeHoursNe: _hoursNe.text.trim(),
      wardCount: widget.info.wardCount,
      departments: _departments,
      budgetTitleEn: _budgetTitleEn.text.trim(),
      budgetTitleNe: _budgetTitleNe.text.trim(),
      budgetUrl: _budgetUrl.text.trim(),
      projectsUrl: _projectsUrl.text.trim(),
      notices: _notices,
      mapLat: double.tryParse(_mapLat.text.trim()),
      mapLng: double.tryParse(_mapLng.text.trim()),
      sourceUrl: _sourceUrl.text.trim(),
      updatedAt: _updatedAt.text.trim(),
    );
    try {
      await widget.service.saveMunicipality(updated);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(strings.officialInfoSaved)),
      );
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(strings.officialInfoSaveFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Scaffold(
      body: NsBackground(
        staff: true,
        child: SafeArea(
          child: Column(
            children: [
              _EditorTopBar(
                title: '${strings.yourMunicipalityInfo} · ${widget.info.code}',
                saving: _saving,
                onSave: _save,
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                      children: [
                        _EditorSection(
                          title: _t(context, 'Names & address', 'नाम र ठेगाना'),
                          children: [
                            _field(
                              _nameEn,
                              _t(context, 'Name (English)', 'नाम (अंग्रेजी)'),
                            ),
                            _field(
                              _nameNe,
                              _t(context, 'Name (Nepali)', 'नाम (नेपाली)'),
                            ),
                            _field(
                              _addressEn,
                              _t(
                                context,
                                'Office address (English)',
                                'कार्यालय ठेगाना (अंग्रेजी)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _addressNe,
                              _t(
                                context,
                                'Office address (Nepali)',
                                'कार्यालय ठेगाना (नेपाली)',
                              ),
                              maxLines: 2,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: _t(
                            context,
                            'Contact & hours',
                            'सम्पर्क र समय',
                          ),
                          children: [
                            _field(
                              _phone,
                              _t(context, 'Office phone', 'कार्यालय फोन'),
                            ),
                            _field(
                              _email,
                              _t(context, 'Office email', 'कार्यालय इमेल'),
                            ),
                            _field(_website, _t(context, 'Website', 'वेबसाइट')),
                            _field(
                              _hoursEn,
                              _t(
                                context,
                                'Office hours (English)',
                                'कार्यालय समय (अंग्रेजी)',
                              ),
                              maxLines: 3,
                            ),
                            _field(
                              _hoursNe,
                              _t(
                                context,
                                'Office hours (Nepali)',
                                'कार्यालय समय (नेपाली)',
                              ),
                              maxLines: 3,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _PersonRows(
                          title: _t(
                            context,
                            'Key officials',
                            'प्रमुख पदाधिकारी',
                          ),
                          rows: [
                            _PersonRowData(
                              label: _t(context, 'Mayor', 'नगर प्रमुख'),
                              person: _mayor,
                              onTap: () => _editPerson('mayor'),
                            ),
                            _PersonRowData(
                              label: _t(context, 'Deputy Mayor', 'उपप्रमुख'),
                              person: _deputyMayor,
                              onTap: () => _editPerson('deputyMayor'),
                            ),
                            _PersonRowData(
                              label: _t(
                                context,
                                'Chief Administrative Officer',
                                'प्रमुख प्रशासकीय अधिकृत',
                              ),
                              person: _ceo,
                              onTap: () => _editPerson('ceo'),
                            ),
                            _PersonRowData(
                              label: _t(context, 'Spokesperson', 'प्रवक्ता'),
                              person: _spokesperson,
                              onTap: () => _editPerson('spokesperson'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _EditableNotices(
                          title: strings.notices,
                          notices: _notices,
                          onAdd: () => _addNotice(),
                          onEdit: (i) =>
                              _addNotice(initial: _notices[i], index: i),
                          onDelete: (i) => setState(
                            () =>
                                _notices = List<OfficialNotice>.from(_notices)
                                  ..removeAt(i),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _EditableDepartments(
                          title: strings.departments,
                          departments: _departments,
                          onAdd: () => _addDepartment(),
                          onEdit: (i) => _addDepartment(
                            initial: _departments[i],
                            index: i,
                          ),
                          onDelete: (i) => setState(
                            () => _departments = List<OfficialDepartment>.from(
                              _departments,
                            )..removeAt(i),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: strings.budgetAndProjects,
                          children: [
                            _field(
                              _budgetTitleEn,
                              _t(
                                context,
                                'Budget title (English)',
                                'बजेट शीर्षक (अंग्रेजी)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _budgetTitleNe,
                              _t(
                                context,
                                'Budget title (Nepali)',
                                'बजेट शीर्षक (नेपाली)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _budgetUrl,
                              _t(context, 'Budget URL', 'बजेट लिङ्क'),
                            ),
                            _field(
                              _projectsUrl,
                              _t(context, 'Projects URL', 'आयोजना लिङ्क'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: strings.mapAndDirections,
                          children: [
                            _field(
                              _mapLat,
                              _t(context, 'Latitude', 'अक्षांश'),
                              keyboard: TextInputType.number,
                            ),
                            _field(
                              _mapLng,
                              _t(context, 'Longitude', 'देशान्तर'),
                              keyboard: TextInputType.number,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: strings.sourceAndUpdated,
                          children: [
                            _field(_sourceUrl, strings.officialSource),
                            _field(
                              _updatedAt,
                              '${strings.lastUpdated} (YYYY-MM-DD)',
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving ? '…' : strings.save),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WardEditorScreen extends StatefulWidget {
  const _WardEditorScreen({required this.ward, required this.service});

  final WardOfficialInfo ward;
  final OfficialInfoService service;

  @override
  State<_WardEditorScreen> createState() => _WardEditorScreenState();
}

class _WardEditorScreenState extends State<_WardEditorScreen> {
  late final TextEditingController _addressEn;
  late final TextEditingController _addressNe;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _hoursEn;
  late final TextEditingController _hoursNe;
  late final TextEditingController _population;
  late final TextEditingController _area;
  late final TextEditingController _landmarksEn;
  late final TextEditingController _landmarksNe;
  late final TextEditingController _budgetTitleEn;
  late final TextEditingController _budgetTitleNe;
  late final TextEditingController _budgetUrl;
  late final TextEditingController _projectsUrl;
  late final TextEditingController _mapLat;
  late final TextEditingController _mapLng;
  late final TextEditingController _sourceUrl;
  late final TextEditingController _updatedAt;

  late OfficialPerson _chairperson;
  late List<OfficialPerson> _members;
  late List<OfficialNotice> _notices;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ward = widget.ward;
    _addressEn = TextEditingController(text: ward.addressEn);
    _addressNe = TextEditingController(text: ward.addressNe);
    _phone = TextEditingController(text: ward.officePhone);
    _email = TextEditingController(text: ward.officeEmail);
    _hoursEn = TextEditingController(text: ward.officeHoursEn);
    _hoursNe = TextEditingController(text: ward.officeHoursNe);
    _population = TextEditingController(
      text: ward.population == null ? '' : '${ward.population}',
    );
    _area = TextEditingController(
      text: ward.areaSqKm == null ? '' : '${ward.areaSqKm}',
    );
    _landmarksEn = TextEditingController(text: ward.landmarksEn);
    _landmarksNe = TextEditingController(text: ward.landmarksNe);
    _budgetTitleEn = TextEditingController(text: ward.budgetTitleEn);
    _budgetTitleNe = TextEditingController(text: ward.budgetTitleNe);
    _budgetUrl = TextEditingController(text: ward.budgetUrl);
    _projectsUrl = TextEditingController(text: ward.projectsUrl);
    _mapLat = TextEditingController(
      text: ward.mapLat == null ? '' : '${ward.mapLat}',
    );
    _mapLng = TextEditingController(
      text: ward.mapLng == null ? '' : '${ward.mapLng}',
    );
    _sourceUrl = TextEditingController(text: ward.sourceUrl);
    _updatedAt = TextEditingController(text: ward.updatedAt);
    _chairperson = ward.chairperson;
    _members = List<OfficialPerson>.from(ward.members);
    _notices = List<OfficialNotice>.from(ward.notices);
  }

  @override
  void dispose() {
    for (final controller in [
      _addressEn,
      _addressNe,
      _phone,
      _email,
      _hoursEn,
      _hoursNe,
      _population,
      _area,
      _landmarksEn,
      _landmarksNe,
      _budgetTitleEn,
      _budgetTitleNe,
      _budgetUrl,
      _projectsUrl,
      _mapLat,
      _mapLng,
      _sourceUrl,
      _updatedAt,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String _t(BuildContext context, String en, String ne) =>
      context.l10n.languageCode == 'ne' ? ne : en;

  Future<void> _editChairperson() async {
    final updated = await showOfficialPersonEditor(
      context,
      title: _t(context, 'Ward Chairperson', 'वडा अध्यक्ष'),
      initial: _chairperson,
      defaultRoleEn: 'Ward Chairperson',
      defaultRoleNe: 'वडा अध्यक्ष',
    );
    if (updated == null || !mounted) return;
    setState(() => _chairperson = updated);
  }

  Future<void> _editMember({OfficialPerson? initial, int? index}) async {
    final updated = await showOfficialPersonEditor(
      context,
      title: _t(context, 'Ward Committee Member', 'वडा समिति सदस्य'),
      initial: initial,
      defaultRoleEn: 'Ward Committee Member',
      defaultRoleNe: 'वडा सदस्य',
    );
    if (updated == null || !mounted) return;
    setState(() {
      if (index == null) {
        _members = [..._members, updated];
      } else {
        _members = List<OfficialPerson>.from(_members)..[index] = updated;
      }
    });
  }

  Future<void> _editNotice({OfficialNotice? initial, int? index}) async {
    final result = await showOfficialNoticeEditor(context, initial: initial);
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _notices = [..._notices, result];
      } else {
        _notices = List<OfficialNotice>.from(_notices)..[index] = result;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final strings = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    final updated = WardOfficialInfo(
      municipalityCode: widget.ward.municipalityCode,
      wardNumber: widget.ward.wardNumber,
      addressEn: _addressEn.text.trim(),
      addressNe: _addressNe.text.trim(),
      officePhone: _phone.text.trim(),
      officeEmail: _email.text.trim(),
      officeHoursEn: _hoursEn.text.trim(),
      officeHoursNe: _hoursNe.text.trim(),
      population: int.tryParse(_population.text.trim()),
      areaSqKm: double.tryParse(_area.text.trim()),
      landmarksEn: _landmarksEn.text.trim(),
      landmarksNe: _landmarksNe.text.trim(),
      chairperson: _chairperson,
      members: _members,
      notices: _notices,
      budgetTitleEn: _budgetTitleEn.text.trim(),
      budgetTitleNe: _budgetTitleNe.text.trim(),
      budgetUrl: _budgetUrl.text.trim(),
      projectsUrl: _projectsUrl.text.trim(),
      mapLat: double.tryParse(_mapLat.text.trim()),
      mapLng: double.tryParse(_mapLng.text.trim()),
      sourceUrl: _sourceUrl.text.trim(),
      updatedAt: _updatedAt.text.trim(),
    );
    try {
      await widget.service.saveWard(updated);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(strings.officialInfoSaved)),
      );
      Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      messenger.showSnackBar(
        SnackBar(content: Text(strings.officialInfoSaveFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final nepali = strings.languageCode == 'ne';

    return Scaffold(
      body: NsBackground(
        staff: true,
        child: SafeArea(
          child: Column(
            children: [
              _EditorTopBar(
                title:
                    '${strings.wardTitle(widget.ward.wardNumber)} · ${widget.ward.municipalityCode}',
                saving: _saving,
                onSave: _save,
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
                      children: [
                        _EditorSection(
                          title: _t(context, 'Ward office', 'वडा कार्यालय'),
                          children: [
                            _field(
                              _addressEn,
                              _t(
                                context,
                                'Address (English)',
                                'ठेगाना (अंग्रेजी)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _addressNe,
                              _t(
                                context,
                                'Address (Nepali)',
                                'ठेगाना (नेपाली)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _phone,
                              _t(context, 'Office phone', 'कार्यालय फोन'),
                            ),
                            _field(
                              _email,
                              _t(context, 'Office email', 'कार्यालय इमेल'),
                            ),
                            _field(
                              _hoursEn,
                              _t(
                                context,
                                'Office hours (English)',
                                'कार्यालय समय (अंग्रेजी)',
                              ),
                              maxLines: 3,
                            ),
                            _field(
                              _hoursNe,
                              _t(
                                context,
                                'Office hours (Nepali)',
                                'कार्यालय समय (नेपाली)',
                              ),
                              maxLines: 3,
                            ),
                            _field(
                              _population,
                              strings.population,
                              keyboard: TextInputType.number,
                            ),
                            _field(
                              _area,
                              _t(
                                context,
                                'Area (sq km)',
                                'क्षेत्रफल (वर्ग कि.मि.)',
                              ),
                              keyboard: const TextInputType.numberWithOptions(
                                decimal: true,
                              ),
                            ),
                            _field(
                              _landmarksEn,
                              _t(
                                context,
                                'Landmarks (English)',
                                'स्थलचिन्ह (अंग्रेजी)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _landmarksNe,
                              _t(
                                context,
                                'Landmarks (Nepali)',
                                'स्थलचिन्ह (नेपाली)',
                              ),
                              maxLines: 2,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _PersonRows(
                          title: strings.wardChairperson,
                          rows: [
                            _PersonRowData(
                              label: strings.wardChairperson,
                              person: _chairperson,
                              onTap: _editChairperson,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _PersonRows(
                          title: strings.wardCommitteeMembers,
                          rows: [
                            for (var i = 0; i < _members.length; i++)
                              _PersonRowData(
                                label: _members[i].name(nepali: nepali),
                                person: _members[i],
                                onTap: () =>
                                    _editMember(initial: _members[i], index: i),
                                onDelete: () => setState(
                                  () => _members = List<OfficialPerson>.from(
                                    _members,
                                  )..removeAt(i),
                                ),
                              ),
                          ],
                          onAdd: () => _editMember(),
                          addLabel: _t(
                            context,
                            'Add member',
                            'सदस्य थप्नुहोस्',
                          ),
                        ),
                        const SizedBox(height: 16),
                        _EditableNotices(
                          title: strings.notices,
                          notices: _notices,
                          onAdd: () => _editNotice(),
                          onEdit: (i) =>
                              _editNotice(initial: _notices[i], index: i),
                          onDelete: (i) => setState(
                            () =>
                                _notices = List<OfficialNotice>.from(_notices)
                                  ..removeAt(i),
                          ),
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: strings.budgetAndProjects,
                          children: [
                            _field(
                              _budgetTitleEn,
                              _t(
                                context,
                                'Budget title (English)',
                                'बजेट शीर्षक (अंग्रेजी)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _budgetTitleNe,
                              _t(
                                context,
                                'Budget title (Nepali)',
                                'बजेट शीर्षक (नेपाली)',
                              ),
                              maxLines: 2,
                            ),
                            _field(
                              _budgetUrl,
                              _t(context, 'Budget URL', 'बजेट लिङ्क'),
                            ),
                            _field(
                              _projectsUrl,
                              _t(context, 'Projects URL', 'आयोजना लिङ्क'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: strings.mapAndDirections,
                          children: [
                            _field(_mapLat, _t(context, 'Latitude', 'अक्षांश')),
                            _field(
                              _mapLng,
                              _t(context, 'Longitude', 'देशान्तर'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _EditorSection(
                          title: strings.sourceAndUpdated,
                          children: [
                            _field(_sourceUrl, strings.officialSource),
                            _field(
                              _updatedAt,
                              '${strings.lastUpdated} (YYYY-MM-DD)',
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        FilledButton(
                          onPressed: _saving ? null : _save,
                          child: Text(_saving ? '…' : strings.save),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EditorTopBar extends StatelessWidget {
  const _EditorTopBar({
    required this.title,
    required this.saving,
    required this.onSave,
  });

  final String title;
  final bool saving;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final tokens = NsColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 2, 12, 0),
      child: Row(
        children: [
          const NsBackButton(),
          const SizedBox(width: 2),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: tokens.heading,
              ),
            ),
          ),
          TextButton(
            onPressed: saving ? null : onSave,
            child: Text(strings.save),
          ),
        ],
      ),
    );
  }
}

class _EditorSection extends StatelessWidget {
  const _EditorSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsIosSectionTitle(title),
        Column(
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              children[i],
            ],
          ],
        ),
      ],
    );
  }
}

Widget _field(
  TextEditingController controller,
  String label, {
  int maxLines = 1,
  TextInputType? keyboard,
}) {
  return TextField(
    controller: controller,
    maxLines: maxLines,
    keyboardType:
        keyboard ??
        (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
    ),
  );
}

class _PersonRowData {
  const _PersonRowData({
    required this.label,
    required this.person,
    required this.onTap,
    this.onDelete,
  });

  final String label;
  final OfficialPerson? person;
  final VoidCallback onTap;
  final VoidCallback? onDelete;
}

class _PersonRows extends StatelessWidget {
  const _PersonRows({
    required this.title,
    required this.rows,
    this.onAdd,
    this.addLabel,
  });

  final String title;
  final List<_PersonRowData> rows;
  final VoidCallback? onAdd;
  final String? addLabel;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsIosSectionTitle(title),
        NsIosGroup(
          children: [
            if (rows.isEmpty)
              NsIosRow(
                icon: Icons.person_outline_rounded,
                title: '—',
                subtitle: addLabel,
              ),
            for (final row in rows)
              NsIosRow(
                icon: Icons.person_outline_rounded,
                title: row.label,
                subtitle: [
                  if (row.person != null) row.person!.role(nepali: false),
                  if (row.person != null && row.person!.phone.isNotEmpty)
                    row.person!.phone,
                ].where((s) => s.isNotEmpty).join(' · '),
                chevron: row.onDelete == null,
                trailing: row.onDelete == null
                    ? null
                    : IconButton(
                        tooltip: context.l10n.cancel,
                        onPressed: row.onDelete,
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                onTap: row.onTap,
              ),
          ],
        ),
        if (onAdd != null) ...[
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: Text(addLabel ?? 'Add'),
          ),
        ],
      ],
    );
  }
}

class _EditableNotices extends StatelessWidget {
  const _EditableNotices({
    required this.title,
    required this.notices,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final String title;
  final List<OfficialNotice> notices;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsIosSectionTitle(title),
        NsIosGroup(
          children: [
            if (notices.isEmpty)
              NsIosRow(
                icon: Icons.campaign_outlined,
                title: '—',
                subtitle: strings.notices,
              ),
            for (var i = 0; i < notices.length; i++)
              NsIosRow(
                icon: Icons.campaign_outlined,
                title: notices[i].titleEn.isNotEmpty
                    ? notices[i].titleEn
                    : notices[i].titleNe,
                subtitle: notices[i].url,
                trailing: IconButton(
                  tooltip: strings.cancel,
                  onPressed: () => onDelete(i),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
                onTap: () => onEdit(i),
              ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(strings.notices),
        ),
      ],
    );
  }
}

class _EditableDepartments extends StatelessWidget {
  const _EditableDepartments({
    required this.title,
    required this.departments,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
  });

  final String title;
  final List<OfficialDepartment> departments;
  final VoidCallback onAdd;
  final ValueChanged<int> onEdit;
  final ValueChanged<int> onDelete;

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NsIosSectionTitle(title),
        NsIosGroup(
          children: [
            if (departments.isEmpty)
              NsIosRow(
                icon: Icons.apartment_rounded,
                title: '—',
                subtitle: title,
              ),
            for (var i = 0; i < departments.length; i++)
              NsIosRow(
                icon: Icons.apartment_rounded,
                title: departments[i].nameEn.isNotEmpty
                    ? departments[i].nameEn
                    : departments[i].nameNe,
                subtitle: departments[i].phone,
                trailing: IconButton(
                  tooltip: strings.cancel,
                  onPressed: () => onDelete(i),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
                onTap: () => onEdit(i),
              ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add_rounded, size: 18),
          label: Text(title),
        ),
      ],
    );
  }
}

class _EditorMessage extends StatelessWidget {
  const _EditorMessage({
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final tokens = NsColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 40, color: tokens.muted),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: tokens.muted,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ),
      ),
    );
  }
}

Widget _dialogField(
  TextEditingController controller,
  String label, {
  int maxLines = 1,
}) {
  return Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextField(
      controller: controller,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
      ),
    ),
  );
}

/// Dialog that edits one [OfficialPerson]. Returns null when cancelled.
Future<OfficialPerson?> showOfficialPersonEditor(
  BuildContext context, {
  required String title,
  OfficialPerson? initial,
  String defaultRoleEn = '',
  String defaultRoleNe = '',
}) async {
  final strings = context.l10n;
  final nepali = strings.languageCode == 'ne';
  final nameEn = TextEditingController(text: initial?.nameEn ?? '');
  final nameNe = TextEditingController(text: initial?.nameNe ?? '');
  final roleEn = TextEditingController(
    text: (initial?.roleEn ?? '').isEmpty ? defaultRoleEn : initial!.roleEn,
  );
  final roleNe = TextEditingController(
    text: (initial?.roleNe ?? '').isEmpty ? defaultRoleNe : initial!.roleNe,
  );
  final party = TextEditingController(text: initial?.party ?? '');
  final phone = TextEditingController(text: initial?.phone ?? '');
  final email = TextEditingController(text: initial?.email ?? '');
  final photoUrl = TextEditingController(text: initial?.photoUrl ?? '');
  final noteEn = TextEditingController(text: initial?.noteEn ?? '');
  final noteNe = TextEditingController(text: initial?.noteNe ?? '');
  String t(String en, String ne) => nepali ? ne : en;

  final result = await showDialog<OfficialPerson>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogField(nameEn, t('Name (English)', 'नाम (अंग्रेजी)')),
              _dialogField(nameNe, t('Name (Nepali)', 'नाम (नेपाली)')),
              _dialogField(roleEn, t('Role (English)', 'पद (अंग्रेजी)')),
              _dialogField(roleNe, t('Role (Nepali)', 'पद (नेपाली)')),
              _dialogField(party, t('Party', 'दल')),
              _dialogField(phone, t('Phone', 'फोन')),
              _dialogField(email, t('Email', 'इमेल')),
              _dialogField(photoUrl, t('Photo URL', 'फोटो लिङ्क'), maxLines: 2),
              _dialogField(
                noteEn,
                t('Note (English)', 'टिप्पणी (अंग्रेजी)'),
                maxLines: 2,
              ),
              _dialogField(
                noteNe,
                t('Note (Nepali)', 'टिप्पणी (नेपाली)'),
                maxLines: 2,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(
            OfficialPerson(
              nameEn: nameEn.text.trim(),
              nameNe: nameNe.text.trim(),
              roleEn: roleEn.text.trim(),
              roleNe: roleNe.text.trim(),
              party: party.text.trim(),
              phone: phone.text.trim(),
              email: email.text.trim(),
              photoUrl: photoUrl.text.trim(),
              noteEn: noteEn.text.trim(),
              noteNe: noteNe.text.trim(),
            ),
          ),
          child: Text(strings.save),
        ),
      ],
    ),
  );

  for (final controller in [
    nameEn,
    nameNe,
    roleEn,
    roleNe,
    party,
    phone,
    email,
    photoUrl,
    noteEn,
    noteNe,
  ]) {
    controller.dispose();
  }
  return result;
}

/// Dialog that edits one [OfficialNotice]. Returns null when cancelled.
Future<OfficialNotice?> showOfficialNoticeEditor(
  BuildContext context, {
  OfficialNotice? initial,
}) async {
  final strings = context.l10n;
  final nepali = strings.languageCode == 'ne';
  final titleEn = TextEditingController(text: initial?.titleEn ?? '');
  final titleNe = TextEditingController(text: initial?.titleNe ?? '');
  final url = TextEditingController(text: initial?.url ?? '');
  String t(String en, String ne) => nepali ? ne : en;

  final result = await showDialog<OfficialNotice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(strings.notices),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogField(
                titleEn,
                t('Title (English)', 'शीर्षक (अंग्रेजी)'),
                maxLines: 2,
              ),
              _dialogField(
                titleNe,
                t('Title (Nepali)', 'शीर्षक (नेपाली)'),
                maxLines: 2,
              ),
              _dialogField(url, t('Link URL', 'लिङ्क'), maxLines: 2),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(
            OfficialNotice(
              titleEn: titleEn.text.trim(),
              titleNe: titleNe.text.trim(),
              url: url.text.trim(),
            ),
          ),
          child: Text(strings.save),
        ),
      ],
    ),
  );

  titleEn.dispose();
  titleNe.dispose();
  url.dispose();
  return result;
}

/// Dialog that edits one [OfficialDepartment]. Returns null when cancelled.
Future<OfficialDepartment?> showOfficialDepartmentEditor(
  BuildContext context, {
  OfficialDepartment? initial,
}) async {
  final strings = context.l10n;
  final nepali = strings.languageCode == 'ne';
  final nameEn = TextEditingController(text: initial?.nameEn ?? '');
  final nameNe = TextEditingController(text: initial?.nameNe ?? '');
  final phone = TextEditingController(text: initial?.phone ?? '');
  final address = TextEditingController(text: initial?.address ?? '');
  String t(String en, String ne) => nepali ? ne : en;

  final result = await showDialog<OfficialDepartment>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(strings.departments),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dialogField(nameEn, t('Name (English)', 'नाम (अंग्रेजी)')),
              _dialogField(nameNe, t('Name (Nepali)', 'नाम (नेपाली)')),
              _dialogField(phone, t('Phone', 'फोन')),
              _dialogField(address, t('Address', 'ठेगाना'), maxLines: 2),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(strings.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(
            OfficialDepartment(
              nameEn: nameEn.text.trim(),
              nameNe: nameNe.text.trim(),
              phone: phone.text.trim(),
              address: address.text.trim(),
            ),
          ),
          child: Text(strings.save),
        ),
      ],
    ),
  );

  nameEn.dispose();
  nameNe.dispose();
  phone.dispose();
  address.dispose();
  return result;
}
