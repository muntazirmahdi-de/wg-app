import 'package:firebase_core/firebase_core.dart';

// Replace the four PASTE values with yours from the Firebase console.
class DefaultFirebaseOptions {
  static const currentPlatform = FirebaseOptions(
    apiKey: 'PASTE_API_KEY',
    appId: 'PASTE_APP_ID',
    messagingSenderId: 'PASTE_PROJECT_NUMBER',
    projectId: 'PASTE_PROJECT_ID',
  );
}
