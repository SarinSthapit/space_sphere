import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api.dart';
import 'data.dart';
import 'ui.dart';

class DetailScreen extends ConsumerStatefulWidget {
  const DetailScreen(this.propertyId, {super.key});

  final String propertyId;

  @override
  ConsumerState<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends ConsumerState<DetailScreen> {
  final _comment = TextEditingController();
  bool _writing = false;
  bool _busy = false;
  int _rating = 5;
  int _page = 0;

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _visit(Property property) async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 10, minute: 0));
    if (time == null || !mounted) return;
    final when = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (!when.isAfter(now)) {
      notify(context, 'Pick a time in the future');
      return;
    }
    if (time.hour < 8 || time.hour >= 20) {
      notify(context, 'Visits can be scheduled between 8:00 AM and 8:00 PM');
      return;
    }
    setState(() => _busy = true);
    try {
      final me = ref.read(userProvider)!;
      final problem = await ref.read(apiProvider).requestVisit(property.id, me.id, when);
      if (!mounted) return;
      if (problem != null) {
        notify(context, problem);
      } else {
        ref.invalidate(myVisitsProvider);
        ref.invalidate(incomingVisitsProvider);
        notify(context, 'Visit requested for ${fmtDateTime(when)}');
      }
    } catch (e) {
      if (mounted) notify(context, 'Could not request visit: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _review(Property property) async {
    final text = _comment.text.trim();
    if (text.isEmpty) {
      notify(context, 'Write a short comment first');
      return;
    }
    setState(() => _busy = true);
    try {
      final me = ref.read(userProvider)!;
      final problem = await ref.read(apiProvider).addReview(property.id, me.id, _rating, text);
      if (!mounted) return;
      if (problem != null) {
        notify(context, problem);
      } else {
        _comment.clear();
        setState(() {
          _writing = false;
          _rating = 5;
        });
        ref.invalidate(reviewsProvider(property.id));
        ref.invalidate(propertiesProvider);
      }
    } catch (e) {
      if (mounted) notify(context, 'Could not post review: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleSave(String id) async {
    try {
      await ref.read(savedProvider.notifier).toggle(id);
    } catch (e) {
      if (mounted) notify(context, 'Could not update saved list: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(propertiesProvider);
    final saved = ref.watch(savedProvider).contains(widget.propertyId);
    final matches = (async.valueOrNull ?? const <Property>[]).where((p) => p.id == widget.propertyId);

    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            onPressed: () => _toggleSave(widget.propertyId),
            icon: Icon(saved ? Icons.favorite : Icons.favorite_border),
          ),
        ],
      ),
      body: SafeArea(
        child: matches.isNotEmpty
            ? _body(matches.first)
            : async.isLoading
                ? const Center(child: CircularProgressIndicator())
                : async.hasError
                    ? Failure(error: async.error!, onRetry: () => ref.invalidate(propertiesProvider))
                    : const Empty('This listing is no longer available'),
      ),
    );
  }

  Widget _body(Property property) {
    final me = ref.watch(userProvider)!;
    final isOwner = property.ownerId == me.id;
    final reviewsAsync = ref.watch(reviewsProvider(property.id));
    final reviewed = (reviewsAsync.valueOrNull ?? const <Review>[]).any((r) => r.reviewerId == me.id);
    final residential = property.propertyType == PropertyType.residential;

    final facts = <String>[
      residential ? 'Residential' : 'Commercial',
      'For ${property.listingType.name}',
      if (residential && property.bedrooms != null) '${property.bedrooms} bd',
      if (residential && property.bathrooms != null) '${property.bathrooms} ba',
      if (!residential && property.floorNumber != null) 'Floor ${property.floorNumber}',
      if (!residential && property.zoningType != null) property.zoningType!,
      if (property.squareFootage > 0) '${property.squareFootage} sqft',
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
      children: [
        AspectRatio(
          aspectRatio: 16 / 10,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: property.imageUrls.isEmpty
                ? const Photo('')
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      PageView.builder(
                        itemCount: property.imageUrls.length,
                        onPageChanged: (i) => setState(() => _page = i),
                        itemBuilder: (_, i) => Photo(property.imageUrls[i]),
                      ),
                      if (property.imageUrls.length > 1)
                        Positioned(
                          bottom: 10,
                          left: 0,
                          right: 0,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: List.generate(
                              property.imageUrls.length,
                              (i) => Container(
                                margin: const EdgeInsets.symmetric(horizontal: 3),
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == _page ? Colors.white : Colors.white54,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 20),
        Text(property.title, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text('${property.city}, ${property.state}${property.leased ? ' · Leased' : ''}', style: mutedStyle),
        const SizedBox(height: 12),
        Text(money(property.price), style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(facts.join(' · '), style: mutedStyle),
        const SizedBox(height: 4),
        Text('Listed by ${property.ownerName}', style: mutedStyle),
        if (property.description.isNotEmpty) ...[
          const Heading('About'),
          Text(property.description, style: const TextStyle(height: 1.4)),
        ],
        const Heading('Amenities'),
        if (property.amenities.isEmpty)
          const Text('None listed', style: mutedStyle)
        else
          Wrap(spacing: 8, runSpacing: 8, children: property.amenities.map((a) => Chip(label: Text(a))).toList()),
        const SizedBox(height: 28),
        if (isOwner)
          const Text('This is your listing. Manage visits and leases from your profile.', style: mutedStyle)
        else if (!property.leased)
          FilledButton(
            onPressed: _busy ? null : () => _visit(property),
            child: const Text('Schedule a visit'),
          ),
        Row(
          children: [
            const Expanded(child: Heading('Reviews')),
            if (!isOwner && !reviewed)
              TextButton(
                onPressed: () => setState(() => _writing = !_writing),
                child: Text(_writing ? 'Cancel' : 'Write a review'),
              ),
          ],
        ),
        if (_writing) ...[
          Stars(_rating, size: 28, onChanged: (r) => setState(() => _rating = r)),
          const SizedBox(height: 12),
          TextField(
            controller: _comment,
            maxLines: 3,
            decoration: const InputDecoration(hintText: 'Share your experience'),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : () => _review(property), child: const Text('Submit review')),
          const SizedBox(height: 16),
        ],
        reviewsAsync.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Failure(error: e, onRetry: () => ref.invalidate(reviewsProvider(property.id))),
          data: (list) => list.isEmpty
              ? const Text('No reviews yet', style: mutedStyle)
              : Column(
                  children: list
                      .map(
                        (r) => Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Text(r.reviewerName, style: boldStyle),
                                const SizedBox(width: 8),
                                Stars(r.rating, size: 14),
                              ]),
                              const SizedBox(height: 4),
                              Text(r.comment),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}
