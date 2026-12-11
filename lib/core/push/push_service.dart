import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../../firebase_options.dart';
import '../api/api_client.dart';

const _androidChannel = AndroidNotificationChannel(
  'digardog_orders',
  'DigarDog заказы',
  description: 'Статусы заказов и доставки',
  importance: Importance.high,
);

final FlutterLocalNotificationsPlugin _local = FlutterLocalNotificationsPlugin();

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  if (Firebase.apps.isEmpty && kFirebaseConfigured) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }
}

class PushService {
  PushService._();
  static final PushService instance = PushService._();

  ApiClient? _api;
  String? _token;
  bool _ready = false;
  void Function(RemoteMessage message)? onOpened;

  Future<void> init({ApiClient? api}) async {
    _api = api;
    if (!kFirebaseConfigured) {
      debugPrint('PushService: Firebase not configured — skip');
      return;
    }
    if (_ready) {
      if (api != null) await syncToken();
      return;
    }

    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
      }
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const iosInit = DarwinInitializationSettings();
      await _local.initialize(
        settings: const InitializationSettings(android: androidInit, iOS: iosInit),
      );

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final androidPlugin = _local
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.createNotificationChannel(_androidChannel);
        await androidPlugin?.requestNotificationsPermission();
      }

      final messaging = FirebaseMessaging.instance;
      await messaging.requestPermission(alert: true, badge: true, sound: true);
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onMessage.listen(_showForeground);
      FirebaseMessaging.onMessageOpenedApp.listen((m) => onOpened?.call(m));
      final initial = await messaging.getInitialMessage();
      if (initial != null) {
        onOpened?.call(initial);
      }

      messaging.onRegistered.listen((token) async {
        _token = token;
        await _register(token);
      });
      // Fallback for older plugin paths still emitting classic FCM tokens.
      // ignore: deprecated_member_use
      messaging.onTokenRefresh.listen((token) async {
        _token = token;
        await _register(token);
      });

      await messaging.register();

      _ready = true;
      await syncToken();
    } catch (e, st) {
      debugPrint('PushService init failed: $e\n$st');
    }
  }

  Future<void> bindApi(ApiClient api) async {
    _api = api;
    await syncToken();
  }

  Future<void> syncToken() async {
    if (!_ready || _api == null || _api!.access == null) return;
    try {
      if (_token != null && _token!.isNotEmpty) {
        await _register(_token!);
        return;
      }
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) return;
      _token = token;
      await _register(token);
    } catch (e) {
      debugPrint('PushService syncToken: $e');
    }
  }

  Future<void> unregister() async {
    final token = _token;
    final api = _api;
    if (api == null || token == null) return;
    try {
      await api.unregisterDeviceToken(token);
    } catch (_) {}
    try {
      await FirebaseMessaging.instance.unregister();
    } catch (_) {}
  }

  String get _platformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.iOS:
        return 'ios';
      default:
        return 'android';
    }
  }

  Future<void> _register(String token) async {
    final api = _api;
    if (api == null || api.access == null) return;
    try {
      await api.registerDeviceToken(token, _platformName);
    } catch (e) {
      debugPrint('PushService register: $e');
    }
  }

  Future<void> _showForeground(RemoteMessage message) async {
    final n = message.notification;
    final title = n?.title ?? message.data['title']?.toString() ?? 'DigarDog';
    final body = n?.body ?? message.data['body']?.toString() ?? '';
    await _local.show(
      id: message.hashCode,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _androidChannel.id,
          _androidChannel.name,
          channelDescription: _androidChannel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: '@mipmap/ic_launcher',
        ),
        iOS: const DarwinNotificationDetails(),
      ),
      payload: message.data['order_id']?.toString(),
    );
  }
}
