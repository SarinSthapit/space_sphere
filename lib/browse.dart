import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api.dart';
import 'data.dart';
import 'detail.dart';
import 'ui.dart';

class PropertyCard extends ConsumerWidget {
  const PropertyCard(this.property, {super.key});

  final Property property;

  Future<void> _toggle(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(savedProvider.notifier).toggle(property.id);
    } catch (e) {
      if (context.mounted) notify(context, 'Could not update saved list: $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedProvider).contains(property.id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: InkWell(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(property.id))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 16 / 10,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(12), child: Photo(property.primaryImage)),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: IconButton(
                      onPressed: () => _toggle(context, ref),
                      style: IconButton.styleFrom(backgroundColor: Colors.white),
                      icon: Icon(saved ? Icons.favorite : Icons.favorite_border, color: ink, size: 20),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: Text(property.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: boldStyle)),
                if (property.leased) const Text('Leased', style: mutedStyle),
              ],
            ),
            const SizedBox(height: 2),
            Text('${property.city}, ${property.state}', style: mutedStyle),
            const SizedBox(height: 4),
            Row(
              children: [
                Text(money(property.price), style: boldStyle),
                const Spacer(),
                if (property.avgRating != null) ...[
                  const Icon(Icons.star, size: 14, color: ink),
                  const SizedBox(width: 2),
                  Text(property.avgRating!.toStringAsFixed(1), style: mutedStyle),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _reload(WidgetRef ref) async {
  ref.invalidate(propertiesProvider);
  try {
    await ref.read(propertiesProvider.future);
  } catch (_) {}
}

class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _search = TextEditingController();
  PropertyType? _type;
  ListingType? _listing;
  bool _showLeased = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _chip(String label, bool selected, ValueChanged<bool> onSelected) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: FilterChip(label: Text(label), selected: selected, onSelected: onSelected),
      );

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(propertiesProvider);
    final q = _search.text.trim().toLowerCase();
    final results = (async.valueOrNull ?? const <Property>[]).where((p) {
      if (!_showLeased && p.leased) return false;
      if (_type != null && p.propertyType != _type) return false;
      if (_listing != null && p.listingType != _listing) return false;
      return q.isEmpty ||
          p.title.toLowerCase().contains(q) ||
          p.city.toLowerCase().contains(q) ||
          p.state.toLowerCase().contains(q);
    }).toList();

    Widget? status;
    if (!async.hasValue && async.isLoading) {
      status = const Padding(padding: EdgeInsets.only(top: 48), child: Center(child: CircularProgressIndicator()));
    } else if (!async.hasValue && async.hasError) {
      status = Failure(error: async.error!, onRetry: () => ref.invalidate(propertiesProvider));
    } else if (results.isEmpty) {
      status = const Empty('No properties found');
    }

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Search', style: titleStyle),
        const SizedBox(height: 16),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Title, city or state', prefixIcon: Icon(Icons.search)),
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _chip('Residential', _type == PropertyType.residential,
                  (v) => setState(() => _type = v ? PropertyType.residential : null)),
              _chip('Commercial', _type == PropertyType.commercial,
                  (v) => setState(() => _type = v ? PropertyType.commercial : null)),
              _chip('Rent', _listing == ListingType.rent, (v) => setState(() => _listing = v ? ListingType.rent : null)),
              _chip('Lease', _listing == ListingType.lease, (v) => setState(() => _listing = v ? ListingType.lease : null)),
              _chip('Show leased', _showLeased, (v) => setState(() => _showLeased = v)),
            ],
          ),
        ),
        const SizedBox(height: 20),
      ],
    );

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _reload(ref),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          itemCount: status != null ? 2 : results.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) return header;
            return status ?? PropertyCard(results[i - 1]);
          },
        ),
      ),
    );
  }
}

class SavedScreen extends ConsumerWidget {
  const SavedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(propertiesProvider);
    final ids = ref.watch(savedProvider);
    final saved = (async.valueOrNull ?? const <Property>[]).where((p) => ids.contains(p.id)).toList();

    Widget? status;
    if (!async.hasValue && async.isLoading) {
      status = const Padding(padding: EdgeInsets.only(top: 48), child: Center(child: CircularProgressIndicator()));
    } else if (!async.hasValue && async.hasError) {
      status = Failure(error: async.error!, onRetry: () => ref.invalidate(propertiesProvider));
    } else if (saved.isEmpty) {
      status = const Empty('Properties you save will show up here');
    }

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _reload(ref),
        child: ListView.builder(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          itemCount: status != null ? 2 : saved.length + 1,
          itemBuilder: (context, i) {
            if (i == 0) {
              return const Padding(padding: EdgeInsets.only(bottom: 20), child: Text('Saved', style: titleStyle));
            }
            return status ?? PropertyCard(saved[i - 1]);
          },
        ),
      ),
    );
  }
}
