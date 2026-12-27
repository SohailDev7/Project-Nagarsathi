/// Municipal ward metadata with neighborhood landmarks and ward office contact
/// details (US-29).
class MunicipalWard {
  const MunicipalWard({
    required this.wardNumber,
    required this.landmarks,
    required this.contactPhone,
    this.municipality = 'Kathmandu Metropolitan City',
  });

  final int wardNumber;
  final String landmarks;
  final String contactPhone;
  final String municipality;

  String get shortLabel => 'Ward $wardNumber';
  String get dropdownLabel => 'Ward $wardNumber — $landmarks';

  /// Official ward office name shown on citizen accountability cards.
  String get officeName => 'Ward $wardNumber Office, $municipality';
}

/// Valid Kathmandu Metropolitan City wards (1–32) with recognizable landmarks
/// and ward office contact numbers.
abstract final class WardsCatalog {
  static const String defaultContactPhone = '01-4251614';

  static const List<MunicipalWard> kathmanduWards = [
    MunicipalWard(wardNumber: 1, landmarks: 'Naxal, Durbar Marg, Kamalpokhari', contactPhone: '01-4411201'),
    MunicipalWard(wardNumber: 2, landmarks: 'Lazimpat, Lazimpat Chowk', contactPhone: '01-4412302'),
    MunicipalWard(wardNumber: 3, landmarks: 'Maharajgunj, Bansbari, Teaching Hospital', contactPhone: '01-4371403'),
    MunicipalWard(wardNumber: 4, landmarks: 'Baluwatar, Bishalnagar, Dhumbarahi', contactPhone: '01-4431504'),
    MunicipalWard(wardNumber: 5, landmarks: 'Handigaun, Tangal, Bhatbhateni', contactPhone: '01-4415605'),
    MunicipalWard(wardNumber: 6, landmarks: 'Boudha, Chabahil, Tinchule', contactPhone: '01-4471606'),
    MunicipalWard(wardNumber: 7, landmarks: 'Chabahil, Mitrapark, Kumarigal', contactPhone: '01-4472707'),
    MunicipalWard(wardNumber: 8, landmarks: 'Pashupatinath, Gaushala, Jayabageshwori', contactPhone: '01-4473808'),
    MunicipalWard(wardNumber: 9, landmarks: 'Sinamangal, Battisputali, Airport Gate', contactPhone: '01-4474909'),
    MunicipalWard(wardNumber: 10, landmarks: 'New Baneshwor, Shankhamul, Buddhanagar', contactPhone: '01-4781010'),
    MunicipalWard(wardNumber: 11, landmarks: 'Maitighar, Thapathali, Babarmahal', contactPhone: '01-4241111'),
    MunicipalWard(wardNumber: 12, landmarks: 'Teku, Pachali, Tripureshwor', contactPhone: '01-4251212'),
    MunicipalWard(wardNumber: 13, landmarks: 'Kalimati, Tahachal, Bafal', contactPhone: '01-4271313'),
    MunicipalWard(wardNumber: 14, landmarks: 'Kalanki, Kuleshwor, Balkhu', contactPhone: '01-4271414'),
    MunicipalWard(wardNumber: 15, landmarks: 'Swayambhu, Dallu, Bijeshwori', contactPhone: '01-4271515'),
    MunicipalWard(wardNumber: 16, landmarks: 'Balaju, Nayabazar, Sorhakhutte', contactPhone: '01-4351616'),
    MunicipalWard(wardNumber: 17, landmarks: 'Chhetrapati, Dhalko, Khusibu', contactPhone: '01-4251717'),
    MunicipalWard(wardNumber: 18, landmarks: 'Nardevi, Bhimsensthan, Raktakali', contactPhone: '01-4251818'),
    MunicipalWard(wardNumber: 19, landmarks: 'Maru, Damaitole, Kankeshwori', contactPhone: '01-4251919'),
    MunicipalWard(wardNumber: 20, landmarks: 'Bhimsensthan, Chikanmugal, Kohiti', contactPhone: '01-4252020'),
    MunicipalWard(wardNumber: 21, landmarks: 'Lagan, Jaisidewal, Yangal', contactPhone: '01-4252121'),
    MunicipalWard(wardNumber: 22, landmarks: 'New Road, Sundhara, Te Bahal', contactPhone: '01-4222222'),
    MunicipalWard(wardNumber: 23, landmarks: 'Basantapur, Om Bahal, Jhochen', contactPhone: '01-4222323'),
    MunicipalWard(wardNumber: 24, landmarks: 'Indrachowk, Makhan, Hanuman Dhoka', contactPhone: '01-4222424'),
    MunicipalWard(wardNumber: 25, landmarks: 'Ason, Keltole, Bhotahity', contactPhone: '01-4222525'),
    MunicipalWard(wardNumber: 26, landmarks: 'Thamel, Lainchaur, Gongabu', contactPhone: '01-4412626'),
    MunicipalWard(wardNumber: 27, landmarks: 'Bhotahity, Mahabouddha, Bir Hospital', contactPhone: '01-4222727'),
    MunicipalWard(wardNumber: 28, landmarks: 'Bagbazar, Putalisadak, Bhrikutimandap', contactPhone: '01-4222828'),
    MunicipalWard(wardNumber: 29, landmarks: 'Anamnagar, Ghattekulo, Dillibazar', contactPhone: '01-4412929'),
    MunicipalWard(wardNumber: 30, landmarks: 'Gyaneshwor, Maitidevi, Ratopul', contactPhone: '01-4413030'),
    MunicipalWard(wardNumber: 31, landmarks: 'Shantinagar, Minbhawan, Aloknagar', contactPhone: '01-4483131'),
    MunicipalWard(wardNumber: 32, landmarks: 'Koteshwor, Tinkune, Jadibuti', contactPhone: '01-4603232'),
  ];

  static MunicipalWard? byNumber(int? wardNumber) {
    if (wardNumber == null) return null;
    for (final ward in kathmanduWards) {
      if (ward.wardNumber == wardNumber) return ward;
    }
    return null;
  }

  /// Resolves the ward office name and contact number for any ward/municipality.
  static ({String officeName, String contactPhone}) officeFor({
    int? wardNumber,
    String? municipality,
  }) {
    final cleanMunicipality = (municipality ?? '').trim();
    final catalogWard = byNumber(wardNumber);
    if (catalogWard != null) {
      final resolvedMunicipality = cleanMunicipality.isNotEmpty
          ? cleanMunicipality
          : catalogWard.municipality;
      return (
        officeName: 'Ward ${catalogWard.wardNumber} Office, $resolvedMunicipality',
        contactPhone: catalogWard.contactPhone,
      );
    }
    if (wardNumber != null) {
      final fallbackMunicipality = cleanMunicipality.isNotEmpty
          ? cleanMunicipality
          : 'Municipal Office';
      return (
        officeName: 'Ward $wardNumber Office, $fallbackMunicipality',
        contactPhone: defaultContactPhone,
      );
    }
    return (
      officeName: cleanMunicipality.isNotEmpty
          ? '$cleanMunicipality Central Desk'
          : 'Municipal Ward Office',
      contactPhone: defaultContactPhone,
    );
  }
}
