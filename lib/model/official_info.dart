/// Models for official ward and municipality information.
///
/// The bundled asset `assets/data/official_info.json` holds the base data.
/// Super admins can override any municipality or ward document in Firestore
/// (`municipalities/{code}` and `municipalities/{code}/wards/{n}`).
library;

String _str(Object? value) => value == null ? '' : value.toString().trim();

int? _intOrNull(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

double? _doubleOrNull(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map) {
    return value.map((key, val) => MapEntry(key.toString(), val));
  }
  return const <String, dynamic>{};
}

String _pickLocalized(String english, String nepali, bool useNepali) {
  final primary = useNepali ? nepali : english;
  return primary.isNotEmpty ? primary : (useNepali ? english : nepali);
}

/// An elected official, office bearer or ward committee member.
class OfficialPerson {
  const OfficialPerson({
    this.nameEn = '',
    this.nameNe = '',
    this.roleEn = '',
    this.roleNe = '',
    this.party = '',
    this.phone = '',
    this.email = '',
    this.photoUrl = '',
    this.noteEn = '',
    this.noteNe = '',
  });

  factory OfficialPerson.fromJson(Map<String, dynamic> json) {
    return OfficialPerson(
      nameEn: _str(json['nameEn']),
      nameNe: _str(json['nameNe']),
      roleEn: _str(json['roleEn']),
      roleNe: _str(json['roleNe']),
      party: _str(json['party']),
      phone: _str(json['phone']),
      email: _str(json['email']),
      photoUrl: _str(json['photoUrl']),
      noteEn: _str(json['noteEn']),
      noteNe: _str(json['noteNe']),
    );
  }

  final String nameEn;
  final String nameNe;
  final String roleEn;
  final String roleNe;
  final String party;
  final String phone;
  final String email;
  final String photoUrl;
  final String noteEn;
  final String noteNe;

  String name({required bool nepali}) => _pickLocalized(nameEn, nameNe, nepali);
  String role({required bool nepali}) => _pickLocalized(roleEn, roleNe, nepali);
  String note({required bool nepali}) => _pickLocalized(noteEn, noteNe, nepali);

  /// The name in the other language, when both are available and different.
  String otherName({required bool nepali}) {
    final primary = name(nepali: nepali);
    final secondary = nepali ? nameEn : nameNe;
    if (secondary.isEmpty || secondary == primary) return '';
    return secondary;
  }

  String get initials {
    final source = nameEn.isNotEmpty ? nameEn : nameNe;
    final words = source.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) return words.first.substring(0, 1).toUpperCase();
    return (words.first.substring(0, 1) + words.last.substring(0, 1)).toUpperCase();
  }

  OfficialPerson copyWith({
    String? nameEn,
    String? nameNe,
    String? roleEn,
    String? roleNe,
    String? party,
    String? phone,
    String? email,
    String? photoUrl,
    String? noteEn,
    String? noteNe,
  }) {
    return OfficialPerson(
      nameEn: nameEn ?? this.nameEn,
      nameNe: nameNe ?? this.nameNe,
      roleEn: roleEn ?? this.roleEn,
      roleNe: roleNe ?? this.roleNe,
      party: party ?? this.party,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      photoUrl: photoUrl ?? this.photoUrl,
      noteEn: noteEn ?? this.noteEn,
      noteNe: noteNe ?? this.noteNe,
    );
  }

  Map<String, dynamic> toJson() => {
    'nameEn': nameEn,
    'nameNe': nameNe,
    'roleEn': roleEn,
    'roleNe': roleNe,
    'party': party,
    'phone': phone,
    'email': email,
    'photoUrl': photoUrl,
    'noteEn': noteEn,
    'noteNe': noteNe,
  };
}

/// A public notice with a link to the official page or document.
class OfficialNotice {
  const OfficialNotice({
    this.titleEn = '',
    this.titleNe = '',
    this.url = '',
  });

  factory OfficialNotice.fromJson(Map<String, dynamic> json) {
    return OfficialNotice(
      titleEn: _str(json['titleEn']),
      titleNe: _str(json['titleNe']),
      url: _str(json['url']),
    );
  }

  final String titleEn;
  final String titleNe;
  final String url;

  String title({required bool nepali}) => _pickLocalized(titleEn, titleNe, nepali);

  String otherTitle({required bool nepali}) {
    final primary = title(nepali: nepali);
    final secondary = nepali ? titleEn : titleNe;
    if (secondary.isEmpty || secondary == primary) return '';
    return secondary;
  }

  Map<String, dynamic> toJson() => {
    'titleEn': titleEn,
    'titleNe': titleNe,
    'url': url,
  };
}

/// A municipal department or office shown on the municipality screen.
class OfficialDepartment {
  const OfficialDepartment({
    this.nameEn = '',
    this.nameNe = '',
    this.phone = '',
    this.address = '',
  });

  factory OfficialDepartment.fromJson(Map<String, dynamic> json) {
    return OfficialDepartment(
      nameEn: _str(json['nameEn']),
      nameNe: _str(json['nameNe']),
      phone: _str(json['phone']),
      address: _str(json['address']),
    );
  }

  final String nameEn;
  final String nameNe;
  final String phone;
  final String address;

  String name({required bool nepali}) => _pickLocalized(nameEn, nameNe, nepali);

  Map<String, dynamic> toJson() => {
    'nameEn': nameEn,
    'nameNe': nameNe,
    'phone': phone,
    'address': address,
  };
}

/// Official information for a municipality (mayor, offices, departments...).
class MunicipalityOfficialInfo {
  const MunicipalityOfficialInfo({
    required this.code,
    this.nameEn = '',
    this.nameNe = '',
    this.mayor = const OfficialPerson(),
    this.deputyMayor,
    this.ceo = const OfficialPerson(),
    this.spokesperson = const OfficialPerson(),
    this.officeAddressEn = '',
    this.officeAddressNe = '',
    this.officePhone = '',
    this.officeEmail = '',
    this.website = '',
    this.officeHoursEn = '',
    this.officeHoursNe = '',
    this.wardCount = 0,
    this.departments = const [],
    this.budgetTitleEn = '',
    this.budgetTitleNe = '',
    this.budgetUrl = '',
    this.projectsUrl = '',
    this.notices = const [],
    this.mapLat,
    this.mapLng,
    this.sourceUrl = '',
    this.updatedAt = '',
  });

  factory MunicipalityOfficialInfo.fromJson(
    Map<String, dynamic> json, {
    String fallbackCode = '',
  }) {
    return MunicipalityOfficialInfo(
      code: _str(json['code']).isEmpty ? fallbackCode : _str(json['code']),
      nameEn: _str(json['nameEn']),
      nameNe: _str(json['nameNe']),
      mayor: OfficialPerson.fromJson(_asMap(json['mayor'])),
      deputyMayor: json['deputyMayor'] == null
          ? null
          : OfficialPerson.fromJson(_asMap(json['deputyMayor'])),
      ceo: OfficialPerson.fromJson(_asMap(json['ceo'])),
      spokesperson: OfficialPerson.fromJson(_asMap(json['spokesperson'])),
      officeAddressEn: _str(json['officeAddressEn']),
      officeAddressNe: _str(json['officeAddressNe']),
      officePhone: _str(json['officePhone']),
      officeEmail: _str(json['officeEmail']),
      website: _str(json['website']),
      officeHoursEn: _str(json['officeHoursEn']),
      officeHoursNe: _str(json['officeHoursNe']),
      wardCount: _intOrNull(json['wardCount']) ?? 0,
      departments: (json['departments'] is List ? json['departments'] as List : const [])
          .map((item) => OfficialDepartment.fromJson(_asMap(item)))
          .toList(),
      budgetTitleEn: _str(json['budgetTitleEn']),
      budgetTitleNe: _str(json['budgetTitleNe']),
      budgetUrl: _str(json['budgetUrl']),
      projectsUrl: _str(json['projectsUrl']),
      notices: (json['notices'] is List ? json['notices'] as List : const [])
          .map((item) => OfficialNotice.fromJson(_asMap(item)))
          .toList(),
      mapLat: _doubleOrNull(json['mapLat']),
      mapLng: _doubleOrNull(json['mapLng']),
      sourceUrl: _str(json['sourceUrl']),
      updatedAt: _str(json['updatedAt']),
    );
  }

  final String code;
  final String nameEn;
  final String nameNe;
  final OfficialPerson mayor;
  final OfficialPerson? deputyMayor;
  final OfficialPerson ceo;
  final OfficialPerson spokesperson;
  final String officeAddressEn;
  final String officeAddressNe;
  final String officePhone;
  final String officeEmail;
  final String website;
  final String officeHoursEn;
  final String officeHoursNe;
  final int wardCount;
  final List<OfficialDepartment> departments;
  final String budgetTitleEn;
  final String budgetTitleNe;
  final String budgetUrl;
  final String projectsUrl;
  final List<OfficialNotice> notices;
  final double? mapLat;
  final double? mapLng;
  final String sourceUrl;
  final String updatedAt;

  String name({required bool nepali}) => _pickLocalized(nameEn, nameNe, nepali);
  String officeAddress({required bool nepali}) =>
      _pickLocalized(officeAddressEn, officeAddressNe, nepali);
  String officeHours({required bool nepali}) =>
      _pickLocalized(officeHoursEn, officeHoursNe, nepali);
  String budgetTitle({required bool nepali}) =>
      _pickLocalized(budgetTitleEn, budgetTitleNe, nepali);

  OfficialPerson? personFor(String key) {
    switch (key) {
      case 'mayor':
        return mayor;
      case 'deputyMayor':
        return deputyMayor;
      case 'ceo':
        return ceo;
      case 'spokesperson':
        return spokesperson;
    }
    return null;
  }

  Map<String, dynamic> toJson() => {
    'code': code,
    'nameEn': nameEn,
    'nameNe': nameNe,
    'mayor': mayor.toJson(),
    'deputyMayor': deputyMayor?.toJson(),
    'ceo': ceo.toJson(),
    'spokesperson': spokesperson.toJson(),
    'officeAddressEn': officeAddressEn,
    'officeAddressNe': officeAddressNe,
    'officePhone': officePhone,
    'officeEmail': officeEmail,
    'website': website,
    'officeHoursEn': officeHoursEn,
    'officeHoursNe': officeHoursNe,
    'wardCount': wardCount,
    'departments': departments.map((d) => d.toJson()).toList(),
    'budgetTitleEn': budgetTitleEn,
    'budgetTitleNe': budgetTitleNe,
    'budgetUrl': budgetUrl,
    'projectsUrl': projectsUrl,
    'notices': notices.map((n) => n.toJson()).toList(),
    'mapLat': mapLat,
    'mapLng': mapLng,
    'sourceUrl': sourceUrl,
    'updatedAt': updatedAt,
  };
}

/// Official information for one ward (chairperson, committee, office...).
class WardOfficialInfo {
  const WardOfficialInfo({
    required this.municipalityCode,
    required this.wardNumber,
    this.addressEn = '',
    this.addressNe = '',
    this.officePhone = '',
    this.officeEmail = '',
    this.officeHoursEn = '',
    this.officeHoursNe = '',
    this.population,
    this.areaSqKm,
    this.landmarksEn = '',
    this.landmarksNe = '',
    this.chairperson = const OfficialPerson(
      roleEn: 'Ward Chairperson',
      roleNe: 'वडा अध्यक्ष',
    ),
    this.members = const [],
    this.notices = const [],
    this.budgetTitleEn = '',
    this.budgetTitleNe = '',
    this.budgetUrl = '',
    this.projectsUrl = '',
    this.mapLat,
    this.mapLng,
    this.sourceUrl = '',
    this.updatedAt = '',
  });

  factory WardOfficialInfo.fromJson(
    Map<String, dynamic> json, {
    String fallbackCode = '',
    int fallbackWard = 0,
  }) {
    return WardOfficialInfo(
      municipalityCode: _str(json['municipalityCode']).isEmpty
          ? fallbackCode
          : _str(json['municipalityCode']),
      wardNumber: _intOrNull(json['wardNumber']) ?? fallbackWard,
      addressEn: _str(json['addressEn']),
      addressNe: _str(json['addressNe']),
      officePhone: _str(json['officePhone']),
      officeEmail: _str(json['officeEmail']),
      officeHoursEn: _str(json['officeHoursEn']),
      officeHoursNe: _str(json['officeHoursNe']),
      population: _intOrNull(json['population']),
      areaSqKm: _doubleOrNull(json['areaSqKm']),
      landmarksEn: _str(json['landmarksEn']),
      landmarksNe: _str(json['landmarksNe']),
      chairperson: OfficialPerson.fromJson(_asMap(json['chairperson'])).copyWith(
        roleEn: _str(_asMap(json['chairperson'])['roleEn']).isEmpty
            ? 'Ward Chairperson'
            : null,
        roleNe: _str(_asMap(json['chairperson'])['roleNe']).isEmpty
            ? 'वडा अध्यक्ष'
            : null,
      ),
      members: (json['members'] is List ? json['members'] as List : const [])
          .map((item) => OfficialPerson.fromJson(_asMap(item)))
          .toList(),
      notices: (json['notices'] is List ? json['notices'] as List : const [])
          .map((item) => OfficialNotice.fromJson(_asMap(item)))
          .toList(),
      budgetTitleEn: _str(json['budgetTitleEn']),
      budgetTitleNe: _str(json['budgetTitleNe']),
      budgetUrl: _str(json['budgetUrl']),
      projectsUrl: _str(json['projectsUrl']),
      mapLat: _doubleOrNull(json['mapLat']),
      mapLng: _doubleOrNull(json['mapLng']),
      sourceUrl: _str(json['sourceUrl']),
      updatedAt: _str(json['updatedAt']),
    );
  }

  final String municipalityCode;
  final int wardNumber;
  final String addressEn;
  final String addressNe;
  final String officePhone;
  final String officeEmail;
  final String officeHoursEn;
  final String officeHoursNe;
  final int? population;
  final double? areaSqKm;
  final String landmarksEn;
  final String landmarksNe;
  final OfficialPerson chairperson;
  final List<OfficialPerson> members;
  final List<OfficialNotice> notices;
  final String budgetTitleEn;
  final String budgetTitleNe;
  final String budgetUrl;
  final String projectsUrl;
  final double? mapLat;
  final double? mapLng;
  final String sourceUrl;
  final String updatedAt;

  String address({required bool nepali}) => _pickLocalized(addressEn, addressNe, nepali);
  String officeHours({required bool nepali}) =>
      _pickLocalized(officeHoursEn, officeHoursNe, nepali);
  String landmarks({required bool nepali}) =>
      _pickLocalized(landmarksEn, landmarksNe, nepali);
  String budgetTitle({required bool nepali}) =>
      _pickLocalized(budgetTitleEn, budgetTitleNe, nepali);

  Map<String, dynamic> toJson() => {
    'municipalityCode': municipalityCode,
    'wardNumber': wardNumber,
    'addressEn': addressEn,
    'addressNe': addressNe,
    'officePhone': officePhone,
    'officeEmail': officeEmail,
    'officeHoursEn': officeHoursEn,
    'officeHoursNe': officeHoursNe,
    'population': population,
    'areaSqKm': areaSqKm,
    'landmarksEn': landmarksEn,
    'landmarksNe': landmarksNe,
    'chairperson': chairperson.toJson(),
    'members': members.map((m) => m.toJson()).toList(),
    'notices': notices.map((n) => n.toJson()).toList(),
    'budgetTitleEn': budgetTitleEn,
    'budgetTitleNe': budgetTitleNe,
    'budgetUrl': budgetUrl,
    'projectsUrl': projectsUrl,
    'mapLat': mapLat,
    'mapLng': mapLng,
    'sourceUrl': sourceUrl,
    'updatedAt': updatedAt,
  };
}

/// The complete official-information document (bundled asset + overrides).
class OfficialInfoData {
  const OfficialInfoData({
    required this.municipalities,
    required this.wards,
    this.updatedAt = '',
  });

  factory OfficialInfoData.fromJson(Map<String, dynamic> json) {
    final rawMunicipalities = _asMap(json['municipalities']);
    final municipalities = <String, MunicipalityOfficialInfo>{};
    rawMunicipalities.forEach((code, value) {
      municipalities[code] = MunicipalityOfficialInfo.fromJson(
        _asMap(value),
        fallbackCode: code,
      );
    });

    final rawWards = _asMap(json['wards']);
    final wards = <String, Map<int, WardOfficialInfo>>{};
    rawWards.forEach((code, value) {
      final wardMap = <int, WardOfficialInfo>{};
      _asMap(value).forEach((wardKey, wardValue) {
        final number = int.tryParse(wardKey);
        if (number == null) return;
        wardMap[number] = WardOfficialInfo.fromJson(
          _asMap(wardValue),
          fallbackCode: code,
          fallbackWard: number,
        );
      });
      wards[code] = wardMap;
    });

    return OfficialInfoData(
      municipalities: municipalities,
      wards: wards,
      updatedAt: _str(json['updatedAt']),
    );
  }

  final Map<String, MunicipalityOfficialInfo> municipalities;
  final Map<String, Map<int, WardOfficialInfo>> wards;
  final String updatedAt;

  MunicipalityOfficialInfo? municipality(String code) => municipalities[code];

  WardOfficialInfo? ward(String code, int wardNumber) =>
      wards[code]?[wardNumber];

  Map<String, dynamic> toJson() => {
    'updatedAt': updatedAt,
    'municipalities': municipalities.map(
      (code, info) => MapEntry(code, info.toJson()),
    ),
    'wards': wards.map(
      (code, wardMap) => MapEntry(
        code,
        wardMap.map((number, info) => MapEntry('$number', info.toJson())),
      ),
    ),
  };

  OfficialInfoData copyWith({
    Map<String, MunicipalityOfficialInfo>? municipalities,
    Map<String, Map<int, WardOfficialInfo>>? wards,
    String? updatedAt,
  }) {
    return OfficialInfoData(
      municipalities: municipalities ?? this.municipalities,
      wards: wards ?? this.wards,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
