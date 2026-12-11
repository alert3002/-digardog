// Generated from Firebase project digardog-13561 (Android + iOS apps).

import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// True when Android/iOS options look configured (non-placeholder).
bool get kFirebaseConfigured {
  final o = DefaultFirebaseOptions.currentPlatform;
  return o.apiKey.isNotEmpty &&
      o.apiKey != 'YOUR_API_KEY' &&
      o.projectId.isNotEmpty &&
      o.projectId != 'YOUR_PROJECT_ID' &&
      o.appId.isNotEmpty &&
      !o.appId.contains('YOUR_');
}

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      default:
        return android;
    }
  }

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCvZFzxPq6LlNFayih7qUgsnHHKtQj5i50',
    appId: '1:382298212300:android:f8d9fdb317303c9c037f69',
    messagingSenderId: '382298212300',
    projectId: 'digardog-13561',
    storageBucket: 'digardog-13561.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyB-svcv0GvjkJ5iMmsFBwVI4C8sWH3AJZY',
    appId: '1:382298212300:ios:228981ace07f1458037f69',
    messagingSenderId: '382298212300',
    projectId: 'digardog-13561',
    storageBucket: 'digardog-13561.firebasestorage.app',
    iosBundleId: 'tj.digardog.digardog',
  );

  // Web app not registered yet — placeholders keep web builds from crashing.
  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCvZFzxPq6LlNFayih7qUgsnHHKtQj5i50',
    appId: '1:382298212300:web:0000000000000000000000',
    messagingSenderId: '382298212300',
    projectId: 'digardog-13561',
    storageBucket: 'digardog-13561.firebasestorage.app',
  );
}
