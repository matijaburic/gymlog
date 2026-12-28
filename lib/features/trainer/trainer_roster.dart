/// A private coaching profile, independent of Firebase Authentication.
/// A future, separately authorized link will reference this stable identifier.
class ClientProfile {
  ClientProfile({
    required this.id,
    required this.name,
    this.contact,
    this.notes,
    this.archived = false,
    this.revision = 0,
  }) {
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id) ||
        !validText(name, 120) ||
        (contact != null && !validText(contact!, 200)) ||
        (notes != null && !validText(notes!, 2000)) ||
        revision < 0 ||
        revision > 9007199254740991) {
      throw const FormatException('Invalid client profile');
    }
  }

  final String id;
  final String name;
  final String? contact;
  final String? notes;
  final bool archived;
  final int revision;

  // The emulator counts UTF-16 code units for Rules string.size(), as
  // Dart String.length does. Use an explicit boundary set shared with the
  // Rules (Unicode White_Space + BOM), identical on Android and Web.
  static bool _boundaryWhitespace(int unit) =>
      (unit >= 0x0009 && unit <= 0x000D) ||
      unit == 0x0020 ||
      unit == 0x0085 ||
      unit == 0x00A0 ||
      unit == 0x1680 ||
      (unit >= 0x2000 && unit <= 0x200A) ||
      unit == 0x2028 ||
      unit == 0x2029 ||
      unit == 0x202F ||
      unit == 0x205F ||
      unit == 0x3000 ||
      unit == 0xFEFF;

  static String canonicalizeText(String value) {
    var start = 0;
    var end = value.length;
    while (start < end && _boundaryWhitespace(value.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _boundaryWhitespace(value.codeUnitAt(end - 1))) {
      end--;
    }
    return value.substring(start, end);
  }

  static bool validText(String value, int limit) =>
      value.isNotEmpty &&
      value.length <= limit &&
      canonicalizeText(value) == value;

  Map<String, Object?> toWire(String uid) => {
    'schemaVersion': 1,
    'trainerUid': uid,
    'id': id,
    'name': name,
    'contact': contact,
    'notes': notes,
    'archived': archived,
    'revision': revision,
  };

  factory ClientProfile.fromWire(
    Map<String, Object?> data, {
    required String uid,
    required String id,
  }) {
    const keys = {
      'schemaVersion',
      'trainerUid',
      'id',
      'name',
      'contact',
      'notes',
      'archived',
      'revision',
    };
    if (data.length != keys.length ||
        !data.keys.every(keys.contains) ||
        data['schemaVersion'] is! int ||
        data['schemaVersion'] != 1 ||
        data['trainerUid'] != uid ||
        data['id'] != id ||
        data['name'] is! String ||
        (data['contact'] != null && data['contact'] is! String) ||
        (data['notes'] != null && data['notes'] is! String) ||
        data['archived'] is! bool ||
        data['revision'] is! int) {
      throw const FormatException('Invalid client envelope');
    }
    return ClientProfile(
      id: id,
      name: data['name'] as String,
      contact: data['contact'] as String?,
      notes: data['notes'] as String?,
      archived: data['archived'] as bool,
      revision: data['revision'] as int,
    );
  }

  bool sameAs(ClientProfile other) =>
      id == other.id &&
      name == other.name &&
      contact == other.contact &&
      notes == other.notes &&
      archived == other.archived &&
      revision == other.revision;
}

class TrainerRoster {
  const TrainerRoster({
    required this.available,
    required this.trainer,
    this.coachingAvailable = false,
    this.clients = const [],
  });

  final bool available;
  final bool trainer;
  final bool coachingAvailable;
  final List<ClientProfile> clients;
}

/// No operation may infer a client account or access another user's data.
abstract interface class TrainerRosterSource {
  Future<TrainerRoster> readRoster(
    String uid,
    void Function() check, {
    required bool includeClients,
  });
  Future<void> enableTrainer(String uid, void Function() check);
  Future<bool> saveClient(
    String uid,
    ClientProfile? base,
    ClientProfile proposed,
    void Function() check,
  );
}
