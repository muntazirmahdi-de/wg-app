import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'db.dart';
import 'firebase_options.dart';
import 'screens.dart';

final themeMode = ValueNotifier(ThemeMode.system);

ThemeData theme(Brightness b) {
  final dark = b == Brightness.dark;
  Color pick(int d, int l) => Color(dark ? d : l);
  final panel = pick(0xFF26235A, 0xFFFFFFFF);
  final scheme = ColorScheme.fromSeed(seedColor: const Color(0xFF00695C), brightness: b).copyWith(
    primary: pick(0xFF7CF2D3, 0xFF005A4E),
    onPrimary: pick(0xFF06251F, 0xFFFFFFFF),
    secondaryContainer: pick(0xFF4B3F8F, 0xFFD5F3EC),
    onSecondaryContainer: pick(0xFFFFFFFF, 0xFF0B3B33),
    surface: pick(0xFF17153B, 0xFFF4F2FC),
    onSurface: pick(0xFFF6F5FF, 0xFF17153B),
    onSurfaceVariant: pick(0xFFDAD7F5, 0xFF45425F),
    surfaceContainerLow: panel,
    surfaceContainerHigh: panel,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Colors.transparent,
    appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, scrolledUnderElevation: 0),
    navigationBarTheme: NavigationBarThemeData(backgroundColor: panel.withValues(alpha: 0.7)),
  );
}

class Backdrop extends StatelessWidget {
  final Widget child;
  const Backdrop({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: dark
              ? const [Color(0xFF0F6E75), Color(0xFF17153B), Color(0xFF4B2A99)]
              : const [Color(0xFFC5EFEA), Color(0xFFF1EFFB), Color(0xFFDACBFA)],
        ),
      ),
      child: child,
    );
  }
}

class Glass extends StatelessWidget {
  final Widget child;
  const Glass({super.key, required this.child});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Material(
            color: Colors.white.withValues(alpha: dark ? 0.10 : 0.70),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  runApp(ValueListenableBuilder(
    valueListenable: themeMode,
    builder: (_, mode, __) => MaterialApp(
      title: 'WG Flat',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: mode,
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (_, s) => ValueListenableBuilder(
          valueListenable: joining,
          builder: (_, busy, __) => busy || s.data == null ? const SignIn() : const Home(),
        ),
      ),
    ),
  ));
}

class SignIn extends StatefulWidget {
  const SignIn({super.key});
  @override
  State<SignIn> createState() => _SignInState();
}

class _SignInState extends State<SignIn> {
  final name = TextEditingController(), code = TextEditingController();
  final user = TextEditingController(), pass = TextEditingController();

  Future<void> run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (!mounted) return;
      showDialog(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Sign-in error'),
          content: SingleChildScrollView(child: SelectableText('Check your details and connection.\n$e')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Backdrop(
        child: Scaffold(
          body: Center(
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(24), children: [
              Glass(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    Text('Member', style: Theme.of(context).textTheme.titleLarge),
                    TextField(controller: name, decoration: const InputDecoration(labelText: 'Your name')),
                    TextField(controller: code, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Invite code')),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        final n = name.text.trim(), c = code.text.trim().toUpperCase();
                        if (n.isNotEmpty && c.length == 8) run(() => join(n, c));
                      },
                      child: const Text('Join the flat'),
                    ),
                  ]),
                ),
              ),
              Glass(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(children: [
                    Text('Admin', style: Theme.of(context).textTheme.titleLarge),
                    TextField(controller: user, autocorrect: false, decoration: const InputDecoration(labelText: 'Username')),
                    TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        final u = user.text.trim().toLowerCase();
                        if (u.isNotEmpty && pass.text.isNotEmpty) {
                          run(() => FirebaseAuth.instance.signInWithEmailAndPassword(email: '$u@wgflat.invalid', password: pass.text));
                        }
                      },
                      child: const Text('Sign in'),
                    ),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );
}
