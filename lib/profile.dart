import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'api.dart';
import 'data.dart';
import 'detail.dart';
import 'ui.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  Future<void> _act(Future<String?> Function() action, [String? success]) async {
    try {
      final problem = await action();
      if (!mounted) return;
      if (problem != null) {
        notify(context, problem);
      } else if (success != null) {
        notify(context, success);
      }
      refreshAll(ref);
    } catch (e) {
      if (mounted) notify(context, 'Something went wrong: $e');
    }
  }

  Future<bool> _confirm(String title, String body, String action) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(action)),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<int?> _askMonths(String tenant) {
    final controller = TextEditingController(text: '12');
    String? error;
    return showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Lease to $tenant'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(labelText: 'Length in months', errorText: error),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            TextButton(
              onPressed: () {
                final n = int.tryParse(controller.text.trim());
                if (n == null || n < 1 || n > 120) {
                  setLocal(() => error = 'Enter 1 to 120 months');
                } else {
                  Navigator.pop(ctx, n);
                }
              },
              child: const Text('Create lease'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _list<T>(AsyncValue<List<T>> async, String empty, Widget Function(T item) tile, VoidCallback retry) {
    return async.when(
      loading: () => const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator()),
      error: (e, _) => Failure(error: e, onRetry: retry),
      data: (items) => items.isEmpty ? Text(empty, style: mutedStyle) : Column(children: items.map(tile).toList()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(userProvider)!;
    final api = ref.read(apiProvider);
    final properties = ref.watch(propertiesProvider);
    final leasedIds = (properties.valueOrNull ?? const <Property>[]).where((p) => p.leased).map((p) => p.id).toSet();

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async {
          refreshAll(ref);
          try {
            await ref.read(propertiesProvider.future);
          } catch (_) {}
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
          children: [
            const Text('Profile', style: titleStyle),
            const SizedBox(height: 16),
            Text(me.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text('${me.email} · ${me.accountType}', style: mutedStyle),
            const Heading('My listings'),
            _list<Property>(
              properties.whenData((all) => all.where((p) => p.ownerId == me.id).toList()),
              'No properties listed yet',
              (p) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${p.leased ? 'Leased' : 'Available'} · ${money(p.price)}', style: mutedStyle),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(p.id))),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await _confirm('Delete listing?', 'This also removes its visits, reviews and leases.', 'Delete')) {
                      await _act(() async {
                        await api.deleteListing(p.id);
                        return null;
                      }, 'Listing deleted');
                    }
                  },
                ),
              ),
              () => ref.invalidate(propertiesProvider),
            ),
            const Heading('Visit requests'),
            _list<Visit>(
              ref.watch(incomingVisitsProvider),
              'No visit requests yet',
              (v) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('${v.requesterName} · ${v.propertyTitle}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${v.status} · ${fmtDateTime(v.dateTime)}', style: mutedStyle),
                trailing: v.status == 'pending'
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Confirm',
                            icon: const Icon(Icons.check),
                            onPressed: () => _act(() async {
                              await api.setVisitStatus(v.id, 'confirmed');
                              return null;
                            }, 'Visit confirmed'),
                          ),
                          IconButton(
                            tooltip: 'Decline',
                            icon: const Icon(Icons.close),
                            onPressed: () => _act(() async {
                              await api.setVisitStatus(v.id, 'declined');
                              return null;
                            }, 'Visit declined'),
                          ),
                        ],
                      )
                    : (v.status == 'confirmed' && !leasedIds.contains(v.propertyId))
                        ? TextButton(
                            onPressed: () async {
                              final months = await _askMonths(v.requesterName);
                              if (months == null) return;
                              await _act(() => api.createLease(v.propertyId, v.requesterId, months, v.id), 'Lease created');
                            },
                            child: const Text('Lease'),
                          )
                        : null,
              ),
              () => ref.invalidate(incomingVisitsProvider),
            ),
            const Heading('Leases'),
            _list<Lease>(
              ref.watch(leasesProvider),
              'No leases yet',
              (l) {
                final owner = l.ownerId == me.id;
                final end = l.endDate == null ? '' : ' - ${fmtDate(l.endDate!)}';
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  isThreeLine: true,
                  title: Text(l.propertyTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text(
                    '${owner ? 'Tenant: ${l.tenantName}' : 'Landlord: ${l.ownerName}'}\n${l.status} · ${fmtDate(l.startDate)}$end',
                    style: mutedStyle,
                  ),
                  trailing: owner && l.status == 'active'
                      ? TextButton(
                          onPressed: () async {
                            if (await _confirm('End lease?', 'The property becomes available again.', 'End lease')) {
                              await _act(() async {
                                await api.endLease(l.id);
                                return null;
                              }, 'Lease ended');
                            }
                          },
                          child: const Text('End'),
                        )
                      : null,
                );
              },
              () => ref.invalidate(leasesProvider),
            ),
            const Heading('My visits'),
            _list<Visit>(
              ref.watch(myVisitsProvider),
              'No visits scheduled',
              (v) => ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(v.propertyTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${v.status} · ${fmtDateTime(v.dateTime)}', style: mutedStyle),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DetailScreen(v.propertyId))),
                trailing: (v.status == 'pending' || v.status == 'confirmed')
                    ? TextButton(
                        onPressed: () => _act(() async {
                          await api.setVisitStatus(v.id, 'cancelled');
                          return null;
                        }, 'Visit cancelled'),
                        child: const Text('Cancel'),
                      )
                    : null,
              ),
              () => ref.invalidate(myVisitsProvider),
            ),
            const SizedBox(height: 32),
            OutlinedButton(
              onPressed: () {
                ref.read(tabProvider.notifier).state = 0;
                ref.read(userProvider.notifier).state = null;
              },
              child: const Text('Log out'),
            ),
          ],
        ),
      ),
    );
  }
}
