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
        name.trim() != name ||
        name.isEmpty ||
        name.length > 120 ||
        (contact != null && !validOptional(contact!, 200)) ||
        (notes != null && !validOptional(notes!, 2000)) ||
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

  static bool validOptional(String value, int limit) =>
      value.isNotEmpty && value.trim() == value && value.length <= limit;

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
    this.clients = const [],
  });

  final bool available;
  final bool trainer;
  final List<ClientProfile> clients;
}

/// No operation may infer a client account or access another user's data.
abstract interface class TrainerRosterSource {
  Future<TrainerRoster> readRoster(String uid, void Function() check);
  Future<void> enableTrainer(String uid, void Function() check);
  Future<bool> saveClient(
    String uid,
    ClientProfile? base,
    ClientProfile proposed,
    void Function() check,
  );
}
