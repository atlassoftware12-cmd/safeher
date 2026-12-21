DateTime? _dt(Object? v) => v == null ? null : DateTime.parse(v as String).toLocal();

class User {
  final String id, fullName, phone;
  final String? email;

  /// ISO 3166 code ("NP"); sets the default phone code and emergency numbers.
  final String country;

  /// Home district (one of Nepal's 77) or state / region elsewhere.
  final String? district;

  /// "B+", or null if she hasn't said.
  final String? bloodGroup;

  /// Wants notifications when someone near her needs her blood group.
  final bool bloodDonor;
  User({required this.id, required this.fullName, required this.phone, this.email, this.country = 'NP', this.district,
      this.bloodGroup, this.bloodDonor = false});

  String get firstName => fullName.split(' ').first;

  factory User.fromJson(Map<String, dynamic> j) =>
      User(id: j['id'], fullName: j['full_name'], phone: j['phone'], email: j['email'],
          country: j['country'] ?? 'NP', district: j['district'],
          bloodGroup: j['blood_group'], bloodDonor: j['blood_donor'] ?? false);
}

class Contact {
  final String id, name, phone;
  final String? relation;
  final bool isSafeHerUser;
  Contact({required this.id, required this.name, required this.phone, this.relation, this.isSafeHerUser = false});

  String get initials {
    // Letters and digits only, so "Rita (sister)" gives "RS", not "R(".
    final parts = name.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  factory Contact.fromJson(Map<String, dynamic> j) => Contact(
        id: j['id'], name: j['name'], phone: j['phone'], relation: j['relation'],
        isSafeHerUser: j['is_safeher_user'] ?? false,
      );
}

class Delivery {
  final String contactName, contactPhone, channel, status;
  final String? detail;
  final DateTime createdAt;
  Delivery(this.contactName, this.contactPhone, this.channel, this.status, this.detail, this.createdAt);

  factory Delivery.fromJson(Map<String, dynamic> j) => Delivery(
      j['contact_name'], j['contact_phone'], j['channel'], j['status'], j['detail'], _dt(j['created_at'])!);
}

class Alert {
  final String id, kind, trigger, status, shareUrl;
  final DateTime startedAt;
  final DateTime? expiresAt, endedAt, lastLocationAt;
  final double? lastLat, lastLng, lastAccuracy;
  final List<Delivery> deliveries;

  Alert({
    required this.id, required this.kind, required this.trigger, required this.status, required this.shareUrl,
    required this.startedAt, this.expiresAt, this.endedAt, this.lastLocationAt,
    this.lastLat, this.lastLng, this.lastAccuracy, this.deliveries = const [],
  });

  bool get isSos => kind == 'sos';
  bool get isActive => status == 'active';

  factory Alert.fromJson(Map<String, dynamic> j) => Alert(
        id: j['id'], kind: j['kind'], trigger: j['trigger'], status: j['status'], shareUrl: j['share_url'],
        startedAt: _dt(j['started_at'])!, expiresAt: _dt(j['expires_at']), endedAt: _dt(j['ended_at']),
        lastLocationAt: _dt(j['last_location_at']),
        lastLat: (j['last_lat'] as num?)?.toDouble(), lastLng: (j['last_lng'] as num?)?.toDouble(),
        lastAccuracy: (j['last_accuracy'] as num?)?.toDouble(),
        deliveries: [for (final d in (j['deliveries'] as List? ?? [])) Delivery.fromJson(d)],
      );
}

const bloodGroups = ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

/// Who can give red cells to a patient of each group.
const donorsFor = <String, Set<String>>{
  'O-': {'O-'},
  'O+': {'O+', 'O-'},
  'A-': {'A-', 'O-'},
  'A+': {'A+', 'A-', 'O+', 'O-'},
  'B-': {'B-', 'O-'},
  'B+': {'B+', 'B-', 'O+', 'O-'},
  'AB-': {'AB-', 'A-', 'B-', 'O-'},
  'AB+': {'AB+', 'AB-', 'A+', 'A-', 'B+', 'B-', 'O+', 'O-'},
};

class BloodOffer {
  final String id, requestId, requestGroup, donorGroup, status;
  final DateTime createdAt;
  final String? donorName, donorPhone; // only once accepted
  BloodOffer.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        requestId = j['request_id'],
        requestGroup = j['request_group'],
        donorGroup = j['donor_group'],
        status = j['status'],
        createdAt = DateTime.parse(j['created_at']).toLocal(),
        donorName = j['donor_name'],
        donorPhone = j['donor_phone'];
}

/// A blood request as everyone sees it: no name or phone of who asked.
class BloodRequest {
  final String id, bloodGroup, hospital, urgency, status;
  final int units, offers;
  final String? district, note, myOffer, contactName, contactPhone;
  final double? lat, lng;
  final DateTime? neededBy;
  final DateTime createdAt, expiresAt;
  final bool mine, canDonate;
  final List<BloodOffer> offerList; // only on her own requests

  BloodRequest.fromJson(Map<String, dynamic> j)
      : id = j['id'],
        bloodGroup = j['blood_group'],
        hospital = j['hospital'],
        urgency = j['urgency'],
        status = j['status'],
        units = j['units'],
        offers = j['offers'] ?? 0,
        district = j['district'],
        note = j['note'],
        myOffer = j['my_offer'],
        contactName = j['contact_name'],
        contactPhone = j['contact_phone'],
        lat = (j['lat'] as num?)?.toDouble(),
        lng = (j['lng'] as num?)?.toDouble(),
        neededBy = j['needed_by'] == null ? null : DateTime.parse(j['needed_by']),
        createdAt = DateTime.parse(j['created_at']).toLocal(),
        expiresAt = DateTime.parse(j['expires_at']).toLocal(),
        mine = j['mine'] ?? false,
        canDonate = j['can_donate'] ?? false,
        offerList = [for (final o in (j['offer_list'] as List? ?? const [])) BloodOffer.fromJson(o)];

  bool get open => status == 'open';
}
