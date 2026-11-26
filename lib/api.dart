import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'data.dart';

class Api {
  const Api();

  String _hash(String password) => sha256.convert(utf8.encode(password)).toString();

  Future<AppUser?> signUp({
    required String name,
    required String email,
    required String password,
    required String accountType,
  }) {
    return Db.run((c) async {
      if (await usersTable.exists(c, 'LOWER(email) = LOWER(@email)', {'email': email})) return null;
      final user = AppUser(
        id: newId('u'),
        name: name,
        email: email,
        accountType: accountType,
        passwordHash: _hash(password),
      );
      await usersTable.insert(c, user);
      return user;
    });
  }

  Future<AppUser?> login(String email, String password) {
    return Db.run((c) async {
      final found = await usersTable.find(
        c,
        where: 'LOWER(email) = LOWER(@email) AND password_hash = @hash',
        params: {'email': email, 'hash': _hash(password)},
      );
      return found.isEmpty ? null : found.first;
    });
  }

  Future<List<Property>> properties() =>
      Db.run((c) => propertiesTable.find(c, orderBy: 'p.property_id DESC'));

  Future<List<Amenity>> amenities() => Db.run((c) => amenitiesTable.find(c, orderBy: 'amenity_name'));

  Future<void> createListing(Property p, Set<String> amenityIds, List<String> newAmenities) {
    return Db.transaction((s) async {
      await propertiesTable.insert(s, p);
      if (p.propertyType == PropertyType.residential) {
        await residentialTable.insert(s, {
          'property_id': p.id,
          'bedrooms': p.bedrooms ?? 0,
          'bathrooms': p.bathrooms ?? 0,
        });
      } else {
        await commercialTable.insert(s, {
          'property_id': p.id,
          'floor_number': p.floorNumber,
          'zoning_type': p.zoningType,
        });
      }
      for (var i = 0; i < p.imageUrls.length; i++) {
        await imagesTable.insert(s, {
          'image_id': newId('img'),
          'property_id': p.id,
          'image_url': p.imageUrls[i],
          'is_primary': i == 0,
        });
      }
      final ids = {...amenityIds};
      for (final name in newAmenities) {
        final existing = await amenitiesTable.find(
          s,
          where: 'LOWER(amenity_name) = LOWER(@name)',
          params: {'name': name},
        );
        if (existing.isEmpty) {
          final amenity = Amenity(id: newId('a'), name: name);
          await amenitiesTable.insert(s, amenity);
          ids.add(amenity.id);
        } else {
          ids.add(existing.first.id);
        }
      }
      for (final id in ids) {
        await propertyAmenitiesTable.insert(s, {'property_id': p.id, 'amenity_id': id}, ignoreDuplicates: true);
      }
    });
  }

  Future<void> deleteListing(String propertyId) {
    return Db.transaction((s) async {
      final tables = [
        propertyAmenitiesTable,
        imagesTable,
        savedTable,
        reviewsTable,
        visitsTable,
        leasesTable,
        residentialTable,
        commercialTable,
        propertiesTable,
      ];
      for (final table in tables) {
        await table.removeWhere(s, 'property_id = @id', {'id': propertyId});
      }
    });
  }

  Future<Set<String>> savedIds(String userId) {
    return Db.run((c) async {
      final rows = await savedTable.find(c, where: 'user_id = @u', params: {'u': userId});
      return rows.map((r) => r['property_id'] as String).toSet();
    });
  }

  Future<void> setSaved(String userId, String propertyId, bool saved) {
    return Db.run((c) async {
      if (saved) {
        await savedTable.insert(c, {'user_id': userId, 'property_id': propertyId}, ignoreDuplicates: true);
      } else {
        await savedTable.removeWhere(c, 'user_id = @u AND property_id = @p', {'u': userId, 'p': propertyId});
      }
    });
  }

  Future<List<Visit>> myVisits(String userId) => Db.run(
        (c) => visitsTable.find(c, where: 'v.requester_id = @u', params: {'u': userId}, orderBy: 'v.scheduled_datetime'),
      );

  Future<List<Visit>> incomingVisits(String ownerId) => Db.run(
        (c) => visitsTable.find(c, where: 'p.owner_id = @u', params: {'u': ownerId}, orderBy: 'v.scheduled_datetime'),
      );

  Future<String?> requestVisit(String propertyId, String requesterId, DateTime when) {
    return Db.run((c) async {
      final open = await visitsTable.exists(
        c,
        "property_id = @p AND requester_id = @u AND status IN ('pending', 'confirmed')",
        {'p': propertyId, 'u': requesterId},
      );
      if (open) return 'You already have an open visit request for this property';
      final stamp = DateTime.utc(when.year, when.month, when.day, when.hour, when.minute);
      final taken = await visitsTable.exists(
        c,
        "property_id = @p AND scheduled_datetime = @t AND status = 'confirmed'",
        {'p': propertyId, 't': stamp},
      );
      if (taken) return 'That time slot is already taken, please pick another';
      await visitsTable.insert(
        c,
        Visit(id: newId('v'), propertyId: propertyId, requesterId: requesterId, dateTime: stamp, status: 'pending'),
      );
      return null;
    });
  }

  Future<void> setVisitStatus(String visitId, String status) =>
      Db.run((c) => visitsTable.update(c, visitId, {'status': status}));

  Future<List<Lease>> leases(String userId) => Db.run(
        (c) => leasesTable.find(c, where: 'l.tenant_id = @u OR p.owner_id = @u', params: {'u': userId}, orderBy: 'l.start_date DESC'),
      );

  Future<String?> createLease(String propertyId, String tenantId, int months, String visitId) {
    return Db.transaction((s) async {
      if (await leasesTable.exists(s, "property_id = @p AND status = 'active'", {'p': propertyId})) {
        return 'This property already has an active lease';
      }
      final now = DateTime.now();
      await leasesTable.insert(
        s,
        Lease(
          id: newId('l'),
          propertyId: propertyId,
          tenantId: tenantId,
          status: 'active',
          startDate: DateTime.utc(now.year, now.month, now.day),
          endDate: DateTime.utc(now.year, now.month + months, now.day),
        ),
      );
      await visitsTable.update(s, visitId, {'status': 'completed'});
      await visitsTable.updateWhere(
        s,
        {'status': 'cancelled'},
        "property_id = @p AND status IN ('pending', 'confirmed') AND visit_id <> @v",
        {'p': propertyId, 'v': visitId},
      );
      return null;
    });
  }

  Future<void> endLease(String leaseId) {
    final now = DateTime.now();
    return Db.run(
      (c) => leasesTable.update(c, leaseId, {'status': 'ended', 'end_date': DateTime.utc(now.year, now.month, now.day)}),
    );
  }

  Future<List<Review>> reviews(String propertyId) => Db.run(
        (c) => reviewsTable.find(c, where: 'r.property_id = @p', params: {'p': propertyId}, orderBy: 'r.review_id DESC'),
      );

  Future<String?> addReview(String propertyId, String reviewerId, int rating, String comment) {
    return Db.run((c) async {
      if (await reviewsTable.exists(c, 'property_id = @p AND reviewer_id = @u', {'p': propertyId, 'u': reviewerId})) {
        return 'You have already reviewed this property';
      }
      await reviewsTable.insert(
        c,
        Review(id: newId('r'), propertyId: propertyId, reviewerId: reviewerId, rating: rating, comment: comment),
      );
      return null;
    });
  }
}

final apiProvider = Provider<Api>((ref) => const Api());
final userProvider = StateProvider<AppUser?>((ref) => null);
final tabProvider = StateProvider<int>((ref) => 0);

final propertiesProvider = FutureProvider<List<Property>>((ref) => ref.read(apiProvider).properties());
final amenitiesProvider = FutureProvider<List<Amenity>>((ref) => ref.read(apiProvider).amenities());

final reviewsProvider = FutureProvider.family<List<Review>, String>(
  (ref, propertyId) => ref.read(apiProvider).reviews(propertyId),
);

final myVisitsProvider = FutureProvider<List<Visit>>((ref) {
  final me = ref.watch(userProvider);
  return me == null ? <Visit>[] : ref.read(apiProvider).myVisits(me.id);
});

final incomingVisitsProvider = FutureProvider<List<Visit>>((ref) {
  final me = ref.watch(userProvider);
  return me == null ? <Visit>[] : ref.read(apiProvider).incomingVisits(me.id);
});

final leasesProvider = FutureProvider<List<Lease>>((ref) {
  final me = ref.watch(userProvider);
  return me == null ? <Lease>[] : ref.read(apiProvider).leases(me.id);
});

void refreshAll(WidgetRef ref) {
  ref.invalidate(propertiesProvider);
  ref.invalidate(myVisitsProvider);
  ref.invalidate(incomingVisitsProvider);
  ref.invalidate(leasesProvider);
}

class SavedNotifier extends StateNotifier<Set<String>> {
  SavedNotifier(this.ref, this.user) : super({}) {
    _load();
  }

  final Ref ref;
  final AppUser? user;

  Future<void> _load() async {
    final u = user;
    if (u == null) return;
    try {
      final ids = await ref.read(apiProvider).savedIds(u.id);
      if (mounted) state = ids;
    } catch (_) {}
  }

  Future<void> toggle(String propertyId) async {
    final u = user;
    if (u == null) return;
    final before = state;
    final save = !before.contains(propertyId);
    state = save ? {...before, propertyId} : (Set<String>.from(before)..remove(propertyId));
    try {
      await ref.read(apiProvider).setSaved(u.id, propertyId, save);
    } catch (_) {
      if (mounted) state = before;
      rethrow;
    }
  }
}

final savedProvider = StateNotifierProvider<SavedNotifier, Set<String>>(
  (ref) => SavedNotifier(ref, ref.watch(userProvider)),
);
