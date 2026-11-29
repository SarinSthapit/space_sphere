import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'api.dart';
import 'browse.dart';
import 'create.dart';
import 'profile.dart';
import 'ui.dart';

void main() => runApp(const ProviderScope(child: App()));

class App extends ConsumerWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(userProvider);
    return MaterialApp(
      title: 'Space Sphere',
      debugShowCheckedModeBanner: false,
      theme: appTheme(),
      home: user == null ? const AuthScreen() : const Shell(),
    );
  }
}

class Shell extends ConsumerWidget {
  const Shell({super.key});

  static const _pages = [
    SearchScreen(),
    SavedScreen(),
    CreateScreen(),
    ProfileScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(tabProvider);
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Scaffold(
      body: IndexedStack(index: index, children: _pages),
      bottomNavigationBar: keyboardOpen
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) =>
                  ref.read(tabProvider.notifier).state = i,
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.search),
                  label: 'Search',
                ),
                NavigationDestination(
                  icon: Icon(Icons.favorite_border),
                  selectedIcon: Icon(Icons.favorite),
                  label: 'Saved',
                ),
                NavigationDestination(
                  icon: Icon(Icons.add_circle_outline),
                  selectedIcon: Icon(Icons.add_circle),
                  label: 'List',
                ),
                NavigationDestination(
                  icon: Icon(Icons.person_outline),
                  selectedIcon: Icon(Icons.person),
                  label: 'Profile',
                ),
              ],
            ),
    );
  }
}

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signup = false;
  bool _busy = false;
  bool _obscure = true;
  String _type = 'Individual';

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final email = _email.text.trim();
    final password = _password.text;
    String? problem;
    if (_signup && name.isEmpty) {
      problem = 'Enter your name';
    } else if (name.length > 100) {
      problem = 'Name is too long';
    } else if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email) ||
        email.length > 150) {
      problem = 'Enter a valid email address';
    } else if (password.length < 6) {
      problem = 'Password must be at least 6 characters';
    }
    if (problem != null) {
      notify(context, problem);
      return;
    }
    setState(() => _busy = true);
    try {
      final api = ref.read(apiProvider);
      final user = _signup
          ? await api.signUp(
              name: name,
              email: email,
              password: password,
              accountType: _type,
            )
          : await api.login(email, password);
      if (!mounted) return;
      if (user == null) {
        notify(
          context,
          _signup
              ? 'An account with that email already exists'
              : 'Incorrect email or password',
        );
      } else {
        ref.read(userProvider.notifier).state = user;
      }
    } catch (e) {
      if (mounted) notify(context, 'Could not connect: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
          children: [
            const Text('Space Sphere', style: titleStyle),
            const SizedBox(height: 4),
            Text(
              _signup ? 'Create your account' : 'Log in to continue',
              style: mutedStyle,
            ),
            const SizedBox(height: 32),
            if (_signup) ...[
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: _obscure,
              decoration: InputDecoration(
                labelText: 'Password',
                suffixIcon: IconButton(
                  icon: Icon(
                    _obscure ? Icons.visibility_off : Icons.visibility,
                  ),
                  tooltip: _obscure ? 'Show password' : 'Hide password',
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
              ),
            ),
            if (_signup) ...[
              const SizedBox(height: 16),
              SegmentedButton<String>(
                showSelectedIcon: false,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return primary.withAlpha(64);
                    }
                    return null;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.selected)) {
                      return primary;
                    }
                    return null;
                  }),
                ),
                segments: const [
                  ButtonSegment(value: 'Individual', label: Text('Individual')),
                  ButtonSegment(value: 'Business', label: Text('Business')),
                ],
                selected: {_type},
                onSelectionChanged: (v) => setState(() => _type = v.first),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: _busy
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(_signup ? 'Sign up' : 'Log in'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => setState(() => _signup = !_signup),
              child: Text(
                _signup ? 'I already have an account' : 'Create an account',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
