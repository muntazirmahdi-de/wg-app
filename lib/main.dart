import 'dart:ui';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'firebase_options.dart';
import 'screens.dart';

final themeMode = ValueNotifier(ThemeMode.system);

ThemeData theme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF6D3FD1), brightness: b),
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, scrolledUnderElevation: 0),
      navigationBarTheme: NavigationBarThemeData(backgroundColor: Colors.white.withValues(alpha: 0.1)),
    );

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
            color: Colors.white.withValues(alpha: dark ? 0.12 : 0.55),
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
      title: 'WG',
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      themeMode: mode,
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (_, s) => s.data == null ? const SignIn() : const Home(),
      ),
    ),
  ));
}

class SignIn extends StatelessWidget {
  const SignIn({super.key});
  @override
  Widget build(BuildContext context) => Backdrop(child: Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () async {
              try {
                await FirebaseAuth.instance.signInWithProvider(GoogleAuthProvider());
              } catch (e) {
                if (!context.mounted) return;
                showDialog(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('Sign-in error'),
                    content: SingleChildScrollView(child: SelectableText('$e')),
                  ),
                );
              }
            },
            child: const Text('Sign in with Google'),
          ),
        ),
      ));
}
