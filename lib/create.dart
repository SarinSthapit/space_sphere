import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'data.dart';
import 'ui.dart';

class CreateScreen extends ConsumerStatefulWidget {
  const CreateScreen({super.key});

  @override
  ConsumerState<CreateScreen> createState() => _CreateScreenState();
}

class _CreateScreenState extends ConsumerState<CreateScreen> {
  static const _maxImages = 5;

  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _price = TextEditingController();
  final _description = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _sqft = TextEditingController();
  final _bedrooms = TextEditingController();
  final _bathrooms = TextEditingController();
  final _floor = TextEditingController();
  final _zoning = TextEditingController();
  final _imageUrl = TextEditingController();
  final _customAmenity = TextEditingController();

  PropertyType _type = PropertyType.residential;
  ListingType _listing = ListingType.rent;
  final _amenityIds = <String>{};
  final _images = <String>[];
  final _custom = <String>[];
  bool _saving = false;

  List<TextEditingController> get _all => [
    _title,
    _price,
    _description,
    _city,
    _state,
    _sqft,
    _bedrooms,
    _bathrooms,
    _floor,
    _zoning,
    _imageUrl,
    _customAmenity,
  ];

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  static const _selectedAlpha = 64;

  ButtonStyle _segmentStyle(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return primary.withAlpha(_selectedAlpha);
        }
        return null;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return primary;
        }
        return null;
      }),
    );
  }

  String? _required(String? v, String label) =>
      (v == null || v.trim().isEmpty) ? 'Enter $label' : null;

  String? _whole(String? v, String label, {bool required = false}) {
    final text = (v ?? '').trim();
    if (text.isEmpty) return required ? 'Enter $label' : null;
    final n = int.tryParse(text);
    return (n == null || n < 0) ? '$label must be a whole number' : null;
  }

  void _addImage() {
    final url = _imageUrl.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !(uri.scheme == 'http' || uri.scheme == 'https') ||
        uri.host.isEmpty) {
      notify(
        context,
        'Enter a valid image link starting with http:// or https://',
      );
    } else if (url.length > 255) {
      notify(context, 'That link is too long (max 255 characters)');
    } else if (_images.contains(url)) {
      notify(context, 'That image was already added');
    } else if (_images.length >= _maxImages) {
      notify(context, 'You can add up to $_maxImages images');
    } else {
      setState(() {
        _images.add(url);
        _imageUrl.clear();
      });
    }
  }

  void _addCustom() {
    final name = _customAmenity.text.trim();
    if (name.isEmpty) return;
    if (name.length > 100) {
      notify(context, 'Amenity name is too long');
      return;
    }
    if (!_custom.any((a) => a.toLowerCase() == name.toLowerCase())) {
      setState(() => _custom.add(name));
    }
    _customAmenity.clear();
  }

  Future<void> _publish() async {
    if (!_form.currentState!.validate()) return;
    final me = ref.read(userProvider)!;
    final residential = _type == PropertyType.residential;
    final zoning = _zoning.text.trim();
    final property = Property(
      id: newId('p'),
      ownerId: me.id,
      ownerName: me.name,
      title: _title.text.trim(),
      description: _description.text.trim(),
      propertyType: _type,
      listingType: _listing,
      price: double.parse(_price.text.trim()),
      city: _city.text.trim(),
      state: _state.text.trim().toUpperCase(),
      squareFootage: int.tryParse(_sqft.text.trim()) ?? 0,
      bedrooms: residential ? int.parse(_bedrooms.text.trim()) : null,
      bathrooms: residential ? int.parse(_bathrooms.text.trim()) : null,
      floorNumber: residential ? null : int.tryParse(_floor.text.trim()),
      zoningType: residential || zoning.isEmpty ? null : zoning,
      imageUrls: List.of(_images),
    );
    setState(() => _saving = true);
    try {
      await ref
          .read(apiProvider)
          .createListing(property, Set.of(_amenityIds), List.of(_custom));
      if (!mounted) return;
      refreshAll(ref);
      ref.invalidate(amenitiesProvider);
      _form.currentState!.reset();
      for (final c in _all) {
        c.clear();
      }
      setState(() {
        _amenityIds.clear();
        _images.clear();
        _custom.clear();
        _type = PropertyType.residential;
        _listing = ListingType.rent;
      });
      notify(context, 'Listing published');
      ref.read(tabProvider.notifier).state = 0;
    } catch (e) {
      if (mounted) notify(context, 'Could not publish listing: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _gap([double h = 14]) => SizedBox(height: h);

  @override
  Widget build(BuildContext context) {
    final amenities = ref.watch(amenitiesProvider);
    final residential = _type == PropertyType.residential;
    final segmentStyle = _segmentStyle(context);
    final primary = Theme.of(context).colorScheme.primary;

    return SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            const Text('List a place', style: titleStyle),
            _gap(20),
            TextFormField(
              controller: _title,
              decoration: const InputDecoration(labelText: 'Title'),
              validator: (v) =>
                  _required(v, 'a title') ??
                  (v!.trim().length > 200 ? 'Title is too long' : null),
            ),
            _gap(),
            SegmentedButton<PropertyType>(
              showSelectedIcon: false,
              style: segmentStyle,
              segments: const [
                ButtonSegment(
                  value: PropertyType.residential,
                  label: Text('Residential'),
                ),
                ButtonSegment(
                  value: PropertyType.commercial,
                  label: Text('Commercial'),
                ),
              ],
              selected: {_type},
              onSelectionChanged: (v) => setState(() => _type = v.first),
            ),
            _gap(10),
            SegmentedButton<ListingType>(
              showSelectedIcon: false,
              style: segmentStyle,
              segments: const [
                ButtonSegment(value: ListingType.rent, label: Text('For rent')),
                ButtonSegment(
                  value: ListingType.lease,
                  label: Text('For lease'),
                ),
              ],
              selected: {_listing},
              onSelectionChanged: (v) => setState(() => _listing = v.first),
            ),
            _gap(),
            TextFormField(
              controller: _price,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Monthly price',
                prefixText: '\$ ',
              ),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim());
                if (n == null) return 'Enter a valid price';
                if (n <= 0) return 'Price must be greater than 0';
                if (n >= 100000000) return 'Price is too large';
                return null;
              },
            ),
            _gap(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: TextFormField(
                    controller: _city,
                    decoration: const InputDecoration(labelText: 'City'),
                    validator: (v) => _required(v, 'a city'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: TextFormField(
                    controller: _state,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'State'),
                    validator: (v) => _required(v, 'a state'),
                  ),
                ),
              ],
            ),
            _gap(),
            TextFormField(
              controller: _sqft,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Square footage (optional)',
              ),
              validator: (v) => _whole(v, 'Square footage'),
            ),
            _gap(),
            if (residential)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _bedrooms,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Bedrooms'),
                      validator: (v) => _whole(v, 'bedrooms', required: true),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _bathrooms,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Bathrooms'),
                      validator: (v) => _whole(v, 'bathrooms', required: true),
                    ),
                  ),
                ],
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _floor,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Floor (optional)',
                      ),
                      validator: (v) => _whole(v, 'Floor'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _zoning,
                      decoration: const InputDecoration(
                        labelText: 'Zoning (optional)',
                      ),
                      validator: (v) => (v ?? '').trim().length > 50
                          ? 'Max 50 characters'
                          : null,
                    ),
                  ),
                ],
              ),
            _gap(),
            TextFormField(
              controller: _description,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Description'),
            ),
            const Heading('Photos'),
            const Text(
              'Paste image links. The first is the cover.',
              style: mutedStyle,
            ),
            _gap(10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _imageUrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(labelText: 'Image URL'),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  onPressed: _addImage,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (_images.isNotEmpty) ...[
              _gap(12),
              SizedBox(
                height: 80,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _images.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => Stack(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 108,
                          height: 80,
                          child: Photo(_images[i]),
                        ),
                      ),
                      Positioned(
                        top: 2,
                        right: 2,
                        child: GestureDetector(
                          onTap: () => setState(() => _images.removeAt(i)),
                          child: const CircleAvatar(
                            radius: 10,
                            backgroundColor: Colors.white,
                            child: Icon(Icons.close, size: 14, color: ink),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            const Heading('Amenities'),
            amenities.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Failure(
                error: e,
                onRetry: () => ref.invalidate(amenitiesProvider),
              ),
              data: (list) => Wrap(
                spacing: 8,
                runSpacing: 8,
                children: list.map((a) {
                  final selected = _amenityIds.contains(a.id);
                  return FilterChip(
                    label: Text(a.name),
                    selected: selected,
                    selectedColor: primary.withAlpha(_selectedAlpha),
                    checkmarkColor: primary,
                    labelStyle: selected ? TextStyle(color: primary) : null,
                    onSelected: (v) => setState(
                      () =>
                          v ? _amenityIds.add(a.id) : _amenityIds.remove(a.id),
                    ),
                  );
                }).toList(),
              ),
            ),
            _gap(12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customAmenity,
                    onSubmitted: (_) => _addCustom(),
                    decoration: const InputDecoration(
                      labelText: 'Add your own amenity',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  onPressed: _addCustom,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            if (_custom.isNotEmpty) ...[
              _gap(10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _custom
                    .map(
                      (a) => InputChip(
                        label: Text(a),
                        onDeleted: () => setState(() => _custom.remove(a)),
                      ),
                    )
                    .toList(),
              ),
            ],
            _gap(28),
            FilledButton(
              onPressed: _saving ? null : _publish,
              child: _saving
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('Publish listing'),
            ),
          ],
        ),
      ),
    );
  }
}
