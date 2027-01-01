import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'firebase_options.dart';
import 'screens.dart';

final themeMode = ValueNotifier(ThemeMode.system);

ThemeData theme(Brightness b) => ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF15495A), brightness: b),
      cardTheme: const CardThemeData(elevation: 0),
    );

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
  Widget build(BuildContext context) => Scaffold(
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
      );
}
