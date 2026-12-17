/// A field worker account managed by a super admin.
///
/// Workers sign in through the staff portal with their email and password.
/// A ward officer assigns a report to a worker by the worker's [workerId].
class FieldWorker {
  const FieldWorker({
    required this.uid,
    required this.workerId,
    required this.fullName,
    required this.email,
    this.phoneNumber = '',
    this.assignedWard,
    this.municipality = 'KMC',
    this.active = true,
    this.emailVerified = false,
    this.phoneVerified = false,
    this.mustChangePassword = false,
    this.tempPassword,
  });

  /// Firebase Auth uid, also the document id in `field_workers`.
  final String uid;

  /// Short, unique ID the ward officer types in the assign sheet.
  final String workerId;

  final String fullName;
  final String email;
  final String phoneNumber;
  final int? assignedWard;

  /// Municipality code, for example `KMC` or `LMC`.
  final String municipality;

  final bool active;

  /// True when the worker's email was proven with an OTP code at creation.
  final bool emailVerified;

  /// True when the worker's phone was proven with an SMS code at creation.
  final bool phoneVerified;
  final bool mustChangePassword;

  /// Temporary password shown to the admin right after creation.
  final String? tempPassword;

  /// Trims a worker ID so lookups match what was stored.
  static String normalizeId(String value) => value.trim();

  /// A worker ID is always exactly 6 digits, for example `102345`.
  static const int idLength = 6;

  static final RegExp _idPattern = RegExp(r'^\d{6}$');

  /// True when [value] looks like a valid worker ID.
  static bool isValidId(String value) =>
      _idPattern.hasMatch(normalizeId(value));

  /// Returns an error for an invalid worker ID, or null when it is valid.
  static String? idError(String value) {
    final id = normalizeId(value);
    if (id.isEmpty) return 'Enter a worker ID.';
    if (!RegExp(r'^\d+$').hasMatch(id)) {
      return 'Worker ID must be exactly $idLength digits. Example: 102345';
    }
    if (id.length != idLength) {
      return 'Worker ID must be exactly $idLength digits.';
    }
    return null;
  }

  /// Firestore document payload for `field_workers/{uid}`.
  Map<String, dynamic> toFirestore() {
    final cleanId = normalizeId(workerId);
    return {
      'uid': uid,
      'workerId': cleanId,
      'workerIdLower': cleanId.toLowerCase(),
      'fullName': fullName,
      'email': email,
      'emailLower': email.trim().toLowerCase(),
      'phoneNumber': phoneNumber,
      'assignedWard': assignedWard,
      'municipality': municipality,
      'status': active ? 'active' : 'suspended',
      'active': active,
      'emailVerified': emailVerified,
      'phoneVerified': phoneVerified,
      'mustChangePassword': mustChangePassword,
      if (tempPassword != null) 'tempPassword': tempPassword,
    };
  }

  factory FieldWorker.fromFirestore(Map<String, dynamic> data, {String? id}) {
    final rawWorkerId = data['workerId'];
    final rawWard = data['assignedWard'];
    final rawActive = data['active'];
    return FieldWorker(
      uid: id ?? (data['uid'] is String ? data['uid'] as String : ''),
      workerId: rawWorkerId is String ? rawWorkerId.trim() : '',
      fullName: data['fullName'] is String ? data['fullName'] as String : '',
      email: data['email'] is String ? data['email'] as String : '',
      phoneNumber: data['phoneNumber'] is String
          ? data['phoneNumber'] as String
          : '',
      assignedWard: rawWard is num
          ? rawWard.toInt()
          : int.tryParse('${rawWard ?? ''}'),
      municipality: data['municipality'] is String
          ? data['municipality'] as String
          : 'KMC',
      active: rawActive is bool
          ? rawActive
          : (data['status'] ?? 'active') == 'active',
      emailVerified: data['emailVerified'] == true,
      phoneVerified: data['phoneVerified'] == true,
      mustChangePassword: data['mustChangePassword'] == true,
      tempPassword: data['tempPassword'] is String
          ? data['tempPassword'] as String
          : null,
    );
  }

  @override
  String toString() => 'FieldWorker($workerId, $fullName)';
}
