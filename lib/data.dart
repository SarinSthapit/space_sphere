import 'package:postgres/postgres.dart';
import 'config.dart';

typedef DbRow = Map<String, dynamic>;

int _counter = 0;

String newId(String prefix) {
  _counter = (_counter + 1) % 100;
  return '$prefix${DateTime.now().millisecondsSinceEpoch}${_counter.toString().padLeft(2, '0')}';
}

class DbTable<T> {
  DbTable(this.name, this.key, this.fromRow, this.toRow, {this.select, this.prefix = ''});

  final String name;
  final String key;
  final T Function(DbRow row) fromRow;
  final DbRow Function(T item) toRow;
  final String? select;
  final String prefix;

  Future<List<T>> find(Session s, {String where = '', Map<String, Object?> params = const {}, String orderBy = ''}) async {
    final sql = '${select ?? 'SELECT * FROM $name'}'
        '${where.isEmpty ? '' : ' WHERE $where'}'
        '${orderBy.isEmpty ? '' : ' ORDER BY $orderBy'}';
    final result = await s.execute(Sql.named(sql), parameters: params);
    return result.map((r) => fromRow(r.toColumnMap())).toList();
  }

  Future<bool> exists(Session s, String where, Map<String, Object?> params) async {
    final result = await s.execute(Sql.named('SELECT 1 FROM $name WHERE $where LIMIT 1'), parameters: params);
    return result.isNotEmpty;
  }

  Future<void> insert(Session s, T item, {bool ignoreDuplicates = false}) async {
    final row = toRow(item);
    final params = <String, Object?>{};
    final values = <String>[];
    row.forEach((column, value) {
      if (value is double) {
        values.add(value.toStringAsFixed(2));
      } else {
        params[column] = value;
        values.add('@$column');
      }
    });
    final tail = ignoreDuplicates ? ' ON CONFLICT DO NOTHING' : '';
    await s.execute(
      Sql.named('INSERT INTO $name (${row.keys.join(', ')}) VALUES (${values.join(', ')})$tail'),
      parameters: params,
    );
  }

  Future<void> updateWhere(Session s, Map<String, Object?> values, String where, Map<String, Object?> params) async {
    final sets = values.keys.map((c) => '$c = @set_$c').join(', ');
    await s.execute(
      Sql.named('UPDATE $name SET $sets WHERE $where'),
      parameters: {for (final e in values.entries) 'set_${e.key}': e.value, ...params},
    );
  }

  Future<void> update(Session s, Object id, Map<String, Object?> values) =>
      updateWhere(s, values, '$key = @pk', {'pk': id});

  Future<void> removeWhere(Session s, String where, Map<String, Object?> params) async {
    await s.execute(Sql.named('DELETE FROM $name WHERE $where'), parameters: params);
  }
}

DbTable<DbRow> rawTable(String name, String key) => DbTable<DbRow>(name, key, (r) => r, (r) => r);

class Db {
  static Future<void>? _ready;

  static Future<Connection> _open() {
    return Connection.open(
      Endpoint(
        host: NeonConfig.host,
        database: NeonConfig.database,
        username: NeonConfig.username,
        password: NeonConfig.password,
        port: NeonConfig.port,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.require),
    );
  }

  static Future<T> run<T>(Future<T> Function(Connection c) action) async {
    try {
      await (_ready ??= _migrate());
    } catch (_) {
      _ready = null;
      rethrow;
    }
    final c = await _open();
    try {
      return await action(c);
    } finally {
      await c.close();
    }
  }

  static Future<T> transaction<T>(Future<T> Function(Session s) action) => run((c) => c.runTx(action));

  static const _schema = [
    '''CREATE TABLE IF NOT EXISTS users (
      user_id VARCHAR(20) PRIMARY KEY,
      name VARCHAR(100) NOT NULL,
      email VARCHAR(150) UNIQUE NOT NULL,
      password_hash VARCHAR(255) NOT NULL,
      account_type VARCHAR(20) NOT NULL)''',
    '''CREATE TABLE IF NOT EXISTS properties (
      property_id VARCHAR(20) PRIMARY KEY,
      owner_id VARCHAR(20) NOT NULL REFERENCES users(user_id),
      title VARCHAR(200) NOT NULL,
      description TEXT,
      property_type VARCHAR(20) NOT NULL,
      listing_type VARCHAR(10) NOT NULL,
      price DECIMAL(10, 2) NOT NULL,
      city VARCHAR(100) NOT NULL,
      state VARCHAR(50) NOT NULL,
      square_footage INT)''',
    '''CREATE TABLE IF NOT EXISTS residential_details (
      property_id VARCHAR(20) PRIMARY KEY REFERENCES properties(property_id),
      bedrooms INT NOT NULL,
      bathrooms INT NOT NULL)''',
    '''CREATE TABLE IF NOT EXISTS commercial_details (
      property_id VARCHAR(20) PRIMARY KEY REFERENCES properties(property_id),
      floor_number INT,
      zoning_type VARCHAR(50))''',
    '''CREATE TABLE IF NOT EXISTS property_images (
      image_id VARCHAR(40) PRIMARY KEY,
      property_id VARCHAR(20) NOT NULL REFERENCES properties(property_id),
      image_url VARCHAR(255) NOT NULL,
      is_primary BOOLEAN DEFAULT FALSE)''',
    '''CREATE TABLE IF NOT EXISTS amenities (
      amenity_id VARCHAR(40) PRIMARY KEY,
      amenity_name VARCHAR(100) UNIQUE NOT NULL)''',
    '''CREATE TABLE IF NOT EXISTS property_amenities (
      property_id VARCHAR(20) NOT NULL REFERENCES properties(property_id),
      amenity_id VARCHAR(40) NOT NULL REFERENCES amenities(amenity_id),
      PRIMARY KEY (property_id, amenity_id))''',
    '''CREATE TABLE IF NOT EXISTS visits (
      visit_id VARCHAR(40) PRIMARY KEY,
      property_id VARCHAR(20) NOT NULL REFERENCES properties(property_id),
      requester_id VARCHAR(20) NOT NULL REFERENCES users(user_id),
      scheduled_datetime TIMESTAMP NOT NULL,
      status VARCHAR(20) NOT NULL)''',
    '''CREATE TABLE IF NOT EXISTS leases (
      lease_id VARCHAR(40) PRIMARY KEY,
      property_id VARCHAR(20) NOT NULL REFERENCES properties(property_id),
      tenant_id VARCHAR(20) NOT NULL REFERENCES users(user_id),
      status VARCHAR(10) NOT NULL,
      start_date DATE NOT NULL,
      end_date DATE)''',
    '''CREATE TABLE IF NOT EXISTS saved_properties (
      user_id VARCHAR(20) NOT NULL REFERENCES users(user_id),
      property_id VARCHAR(20) NOT NULL REFERENCES properties(property_id),
      saved_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
      PRIMARY KEY (user_id, property_id))''',
    '''CREATE TABLE IF NOT EXISTS reviews (
      review_id VARCHAR(40) PRIMARY KEY,
      property_id VARCHAR(20) NOT NULL REFERENCES properties(property_id),
      reviewer_id VARCHAR(20) NOT NULL REFERENCES users(user_id),
      rating INT NOT NULL,
      comment TEXT)''',
  ];

  static const _defaultAmenities = [
    'Parking',
    'Washer/Dryer',
    'Pet-friendly',
    'Furnished',
    'Wifi included',
    'Storage room',
    'Conference room',
    'Street parking',
    'Air conditioning',
    'Balcony',
    'Gym access',
    'Security system',
  ];

  static Future<void> _migrate() async {
    final c = await _open();
    try {
      for (final statement in _schema) {
        await c.execute(statement);
      }
      final count = await c.execute('SELECT COUNT(*) FROM amenities');
      if ((count.first[0] as int) == 0) {
        for (var i = 0; i < _defaultAmenities.length; i++) {
          await amenitiesTable.insert(c, Amenity(id: 'a${i + 1}', name: _defaultAmenities[i]), ignoreDuplicates: true);
        }
      }
    } finally {
      await c.close();
    }
  }
}

enum PropertyType { residential, commercial }

enum ListingType { rent, lease }

T _enumOf<T extends Enum>(List<T> values, Object? name) =>
    values.firstWhere((e) => e.name == name, orElse: () => values.first);

List<String> _split(Object? value, Pattern separator) =>
    value == null ? <String>[] : (value as String).split(separator).where((s) => s.isNotEmpty).toList();

class AppUser {
  const AppUser({
    required this.id,
    required this.name,
    required this.email,
    required this.accountType,
    this.passwordHash = '',
  });

  final String id;
  final String name;
  final String email;
  final String accountType;
  final String passwordHash;

  factory AppUser.fromRow(DbRow r) => AppUser(
        id: r['user_id'],
        name: r['name'],
        email: r['email'],
        accountType: r['account_type'],
      );

  DbRow toRow() => {
        'user_id': id,
        'name': name,
        'email': email,
        'password_hash': passwordHash,
        'account_type': accountType,
      };
}

class Amenity {
  const Amenity({required this.id, required this.name});

  final String id;
  final String name;

  factory Amenity.fromRow(DbRow r) => Amenity(id: r['amenity_id'], name: r['amenity_name']);

  DbRow toRow() => {'amenity_id': id, 'amenity_name': name};
}

class Property {
  const Property({
    required this.id,
    required this.ownerId,
    required this.ownerName,
    required this.title,
    required this.description,
    required this.propertyType,
    required this.listingType,
    required this.price,
    required this.city,
    required this.state,
    this.squareFootage = 0,
    this.bedrooms,
    this.bathrooms,
    this.floorNumber,
    this.zoningType,
    this.imageUrls = const [],
    this.amenities = const [],
    this.leased = false,
    this.avgRating,
    this.reviewCount = 0,
  });

  final String id;
  final String ownerId;
  final String ownerName;
  final String title;
  final String description;
  final PropertyType propertyType;
  final ListingType listingType;
  final double price;
  final String city;
  final String state;
  final int squareFootage;
  final int? bedrooms;
  final int? bathrooms;
  final int? floorNumber;
  final String? zoningType;
  final List<String> imageUrls;
  final List<String> amenities;
  final bool leased;
  final double? avgRating;
  final int reviewCount;

  String get primaryImage => imageUrls.isEmpty ? '' : imageUrls.first;

  factory Property.fromRow(DbRow r) => Property(
        id: r['property_id'],
        ownerId: r['owner_id'],
        ownerName: r['owner_name'] ?? '',
        title: r['title'],
        description: r['description'] ?? '',
        propertyType: _enumOf(PropertyType.values, r['property_type']),
        listingType: _enumOf(ListingType.values, r['listing_type']),
        price: (r['price'] as num).toDouble(),
        city: r['city'],
        state: r['state'],
        squareFootage: (r['square_footage'] as num?)?.toInt() ?? 0,
        bedrooms: (r['bedrooms'] as num?)?.toInt(),
        bathrooms: (r['bathrooms'] as num?)?.toInt(),
        floorNumber: (r['floor_number'] as num?)?.toInt(),
        zoningType: r['zoning_type'],
        imageUrls: _split(r['images'], ' '),
        amenities: _split(r['amenity_names'], '|'),
        leased: r['leased'] ?? false,
        avgRating: (r['avg_rating'] as num?)?.toDouble(),
        reviewCount: (r['review_count'] as num?)?.toInt() ?? 0,
      );

  DbRow toRow() => {
        'property_id': id,
        'owner_id': ownerId,
        'title': title,
        'description': description,
        'property_type': propertyType.name,
        'listing_type': listingType.name,
        'price': price,
        'city': city,
        'state': state,
        'square_footage': squareFootage == 0 ? null : squareFootage,
      };
}

class Visit {
  const Visit({
    required this.id,
    required this.propertyId,
    required this.requesterId,
    required this.dateTime,
    required this.status,
    this.propertyTitle = '',
    this.ownerId = '',
    this.requesterName = '',
  });

  final String id;
  final String propertyId;
  final String requesterId;
  final DateTime dateTime;
  final String status;
  final String propertyTitle;
  final String ownerId;
  final String requesterName;

  factory Visit.fromRow(DbRow r) => Visit(
        id: r['visit_id'],
        propertyId: r['property_id'],
        requesterId: r['requester_id'],
        dateTime: r['scheduled_datetime'],
        status: r['status'],
        propertyTitle: r['title'] ?? '',
        ownerId: r['owner_id'] ?? '',
        requesterName: r['requester_name'] ?? '',
      );

  DbRow toRow() => {
        'visit_id': id,
        'property_id': propertyId,
        'requester_id': requesterId,
        'scheduled_datetime': dateTime,
        'status': status,
      };
}

class Lease {
  const Lease({
    required this.id,
    required this.propertyId,
    required this.tenantId,
    required this.status,
    required this.startDate,
    this.endDate,
    this.propertyTitle = '',
    this.ownerId = '',
    this.ownerName = '',
    this.tenantName = '',
  });

  final String id;
  final String propertyId;
  final String tenantId;
  final String status;
  final DateTime startDate;
  final DateTime? endDate;
  final String propertyTitle;
  final String ownerId;
  final String ownerName;
  final String tenantName;

  factory Lease.fromRow(DbRow r) => Lease(
        id: r['lease_id'],
        propertyId: r['property_id'],
        tenantId: r['tenant_id'],
        status: r['status'],
        startDate: r['start_date'],
        endDate: r['end_date'],
        propertyTitle: r['title'] ?? '',
        ownerId: r['owner_id'] ?? '',
        ownerName: r['owner_name'] ?? '',
        tenantName: r['tenant_name'] ?? '',
      );

  DbRow toRow() => {
        'lease_id': id,
        'property_id': propertyId,
        'tenant_id': tenantId,
        'status': status,
        'start_date': startDate,
        'end_date': endDate,
      };
}

class Review {
  const Review({
    required this.id,
    required this.propertyId,
    required this.reviewerId,
    required this.rating,
    required this.comment,
    this.reviewerName = '',
  });

  final String id;
  final String propertyId;
  final String reviewerId;
  final int rating;
  final String comment;
  final String reviewerName;

  factory Review.fromRow(DbRow r) => Review(
        id: r['review_id'],
        propertyId: r['property_id'],
        reviewerId: r['reviewer_id'],
        rating: (r['rating'] as num).toInt(),
        comment: r['comment'] ?? '',
        reviewerName: r['reviewer_name'] ?? '',
      );

  DbRow toRow() => {
        'review_id': id,
        'property_id': propertyId,
        'reviewer_id': reviewerId,
        'rating': rating,
        'comment': comment,
      };
}

final usersTable = DbTable<AppUser>('users', 'user_id', AppUser.fromRow, (u) => u.toRow());

final amenitiesTable = DbTable<Amenity>('amenities', 'amenity_id', Amenity.fromRow, (a) => a.toRow());

final propertiesTable = DbTable<Property>(
  'properties',
  'property_id',
  Property.fromRow,
  (p) => p.toRow(),
  prefix: 'p.',
  select: '''
    SELECT p.property_id, p.owner_id, u.name AS owner_name, p.title,
           COALESCE(p.description, '') AS description,
           p.property_type, p.listing_type, p.price::float8 AS price,
           p.city, p.state, p.square_footage,
           rd.bedrooms, rd.bathrooms, cd.floor_number, cd.zoning_type,
           (SELECT string_agg(i.image_url, ' ' ORDER BY i.is_primary DESC, i.image_id)
              FROM property_images i WHERE i.property_id = p.property_id) AS images,
           (SELECT string_agg(a.amenity_name, '|' ORDER BY a.amenity_name)
              FROM property_amenities pa
              JOIN amenities a ON a.amenity_id = pa.amenity_id
             WHERE pa.property_id = p.property_id) AS amenity_names,
           EXISTS (SELECT 1 FROM leases l
                    WHERE l.property_id = p.property_id AND l.status = 'active') AS leased,
           (SELECT AVG(r.rating)::float8 FROM reviews r
             WHERE r.property_id = p.property_id) AS avg_rating,
           (SELECT COUNT(*)::int FROM reviews r
             WHERE r.property_id = p.property_id) AS review_count
      FROM properties p
      JOIN users u ON u.user_id = p.owner_id
      LEFT JOIN residential_details rd ON rd.property_id = p.property_id
      LEFT JOIN commercial_details cd ON cd.property_id = p.property_id''',
);

final visitsTable = DbTable<Visit>(
  'visits',
  'visit_id',
  Visit.fromRow,
  (v) => v.toRow(),
  prefix: 'v.',
  select: '''
    SELECT v.*, p.title, p.owner_id, u.name AS requester_name
      FROM visits v
      JOIN properties p ON p.property_id = v.property_id
      JOIN users u ON u.user_id = v.requester_id''',
);

final leasesTable = DbTable<Lease>(
  'leases',
  'lease_id',
  Lease.fromRow,
  (l) => l.toRow(),
  prefix: 'l.',
  select: '''
    SELECT l.*, p.title, p.owner_id, o.name AS owner_name, t.name AS tenant_name
      FROM leases l
      JOIN properties p ON p.property_id = l.property_id
      JOIN users o ON o.user_id = p.owner_id
      JOIN users t ON t.user_id = l.tenant_id''',
);

final reviewsTable = DbTable<Review>(
  'reviews',
  'review_id',
  Review.fromRow,
  (r) => r.toRow(),
  prefix: 'r.',
  select: '''
    SELECT r.*, u.name AS reviewer_name
      FROM reviews r
      JOIN users u ON u.user_id = r.reviewer_id''',
);

final residentialTable = rawTable('residential_details', 'property_id');
final commercialTable = rawTable('commercial_details', 'property_id');
final imagesTable = rawTable('property_images', 'image_id');
final propertyAmenitiesTable = rawTable('property_amenities', 'property_id');
final savedTable = rawTable('saved_properties', 'user_id');
