import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config.dart';

class ApiException implements Exception {
  ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

List<dynamic> asList(dynamic data) {
  if (data is List) return data;
  if (data is Map && data['results'] is List) return data['results'] as List;
  return const [];
}

String errorMessage(Object error, [String fallback = 'Ошибка']) {
  if (error is ApiException) return error.message;
  if (error is DioException) {
    final code = error.response?.statusCode;
    final data = error.response?.data;
    if (data is Map) {
      if (data['detail'] != null) return '${data['detail']}';
      if (data.isNotEmpty) {
        final entry = data.entries.first;
        final value = entry.value;
        final msg = value is List ? '${value.first}' : '$value';
        return entry.key == 'non_field_errors' ? msg : '${entry.key}: $msg';
      }
    }
    if (code == 502 || code == 503 || code == 504) {
      return 'Сервер временно недоступен. Попробуйте позже';
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return 'Нет связи с сервером';
    }
    // Never surface raw Dio English stack text in UI.
    if ((error.message ?? '').contains('status code of')) {
      return code != null ? 'Ошибка сервера ($code)' : fallback;
    }
    return error.message ?? fallback;
  }
  return fallback;
}

class ApiClient {
  ApiClient(this.prefs) {
    public = Dio(BaseOptions(baseUrl: kApiBase, connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 20)));
    authed = Dio(BaseOptions(baseUrl: kApiBase, connectTimeout: const Duration(seconds: 20), receiveTimeout: const Duration(seconds: 60)));
    authed.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        final token = access;
        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(options);
      },
      onError: (error, handler) async {
        if (error.response?.statusCode == 401 && refresh != null && error.requestOptions.extra['retried'] != true) {
          try {
            final data = await _refresh();
            error.requestOptions.extra['retried'] = true;
            error.requestOptions.headers['Authorization'] = 'Bearer ${data['access']}';
            final clone = await authed.fetch(error.requestOptions);
            return handler.resolve(clone);
          } catch (_) {
            await clearTokens();
          }
        }
        handler.next(error);
      },
    ));
  }

  final SharedPreferences prefs;
  late final Dio public;
  late final Dio authed;

  static const _accessKey = 'dd_access';
  static const _refreshKey = 'dd_refresh';

  String? get access => prefs.getString(_accessKey);
  String? get refresh => prefs.getString(_refreshKey);

  Future<void> setTokens(String? accessToken, String? refreshToken) async {
    if (accessToken != null) await prefs.setString(_accessKey, accessToken);
    if (refreshToken != null) await prefs.setString(_refreshKey, refreshToken);
  }

  Future<void> clearTokens() async {
    await prefs.remove(_accessKey);
    await prefs.remove(_refreshKey);
  }

  Future<Map<String, dynamic>> _refresh() async {
    final dio = Dio(BaseOptions(baseUrl: kApiBase));
    final res = await dio.post('/auth/token/refresh/', data: {'refresh': refresh});
    final data = Map<String, dynamic>.from(res.data as Map);
    await setTokens(data['access']?.toString(), data['refresh']?.toString() ?? refresh);
    return data;
  }

  /// Sync cache read like `utils/apiCache.js` `peekCache` (any age).
  dynamic peekCache(String path, [Map<String, dynamic>? params]) {
    final raw = prefs.getString('dd_api_v1:$path?${_q(params)}');
    if (raw == null) return null;
    try {
      final entry = jsonDecode(raw);
      return entry is Map ? entry['data'] : null;
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> _cachedGet(String path, {Map<String, dynamic>? params, bool auth = false}) async {
    final key = 'dd_api_v1:$path?${_q(params)}';
    final raw = prefs.getString(key);
    Map<String, dynamic>? entry;
    if (raw != null) {
      try {
        entry = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {}
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    if (entry != null && (entry['exp'] as int? ?? 0) > now) return entry['data'];

    Future<dynamic> fetch() async {
      final dio = auth ? authed : public;
      final res = await dio.get(path, queryParameters: params);
      final data = res.data;
      final packed = jsonEncode({'data': data, 'exp': now + 3 * 60 * 1000, 'saved': now});
      try {
        await prefs.setString(key, packed);
      } catch (_) {}
      return data;
    }

    if (entry != null && now - (entry['saved'] as int? ?? 0) < 24 * 60 * 60 * 1000) {
      fetch().catchError((_) {});
      return entry['data'];
    }
    return fetch();
  }

  String _q(Map<String, dynamic>? params) {
    if (params == null || params.isEmpty) return '';
    final keys = params.keys.toList()..sort();
    return keys.map((k) => '$k=${params[k] ?? ''}').join('&');
  }

  Future<List<Map<String, dynamic>>> locations(Map<String, dynamic> params) async {
    final data = await _cachedGet('/locations/', params: params);
    return asList(data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> location(int id, Map<String, dynamic> params) async {
    final data = await _cachedGet('/locations/$id/', params: params);
    return Map<String, dynamic>.from(data as Map);
  }

  Future<List<Map<String, dynamic>>> categories(Map<String, dynamic> params) async {
    final data = await _cachedGet('/categories/', params: params);
    return asList(data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> products(Map<String, dynamic> params) async {
    final data = await _cachedGet('/products/', params: params);
    return asList(data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> discounts(Map<String, dynamic> params) async {
    final data = await _cachedGet('/discounts/', params: params);
    return asList(data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> geocodeSearch(String q, String lang) async {
    final res = await public.get('/geocode/search/', queryParameters: {'q': q, 'lang': lang});
    return asList(res.data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> geocodeReverse(double lat, double lng, String lang) async {
    final res = await public.get('/geocode/reverse/', queryParameters: {'lat': lat, 'lng': lng, 'lang': lang});
    return res.data is Map ? Map<String, dynamic>.from(res.data as Map) : {};
  }

  Future<Map<String, dynamic>> validatePromo(Map<String, dynamic> payload) async {
    final res = await public.post('/promo/validate/', data: payload);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<Map<String, dynamic>> createOrder(Map<String, dynamic> payload, {String? receiptPath}) async {
    final dio = access == null ? public : authed;
    if (receiptPath != null && receiptPath.isNotEmpty) {
      final map = <String, dynamic>{};
      payload.forEach((k, v) {
        if (v == null) return;
        if (k == 'items') {
          map[k] = jsonEncode(v);
        } else {
          map[k] = v;
        }
      });
      map['payment_receipt'] = await MultipartFile.fromFile(receiptPath);
      final res = await dio.post('/orders/', data: FormData.fromMap(map));
      return Map<String, dynamic>.from(res.data as Map);
    }
    final res = await dio.post('/orders/', data: payload);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<List<Map<String, dynamic>>> myOrders() async {
    final res = await authed.get('/orders/mine/');
    return asList(res.data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<List<Map<String, dynamic>>> courierOrders(String scope) async {
    final res = await authed.get('/orders/courier/', queryParameters: {'scope': scope});
    return asList(res.data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> courierSetStatus(
    int id,
    String status, {
    String? photoPath,
    double? lat,
    double? lng,
  }) async {
    if (photoPath != null) {
      final map = <String, dynamic>{
        'status': status,
        'photo': await MultipartFile.fromFile(photoPath),
      };
      if (lat != null) map['lat'] = lat;
      if (lng != null) map['lng'] = lng;
      final res = await authed.post('/orders/$id/courier-status/', data: FormData.fromMap(map));
      return Map<String, dynamic>.from(res.data as Map);
    }
    final payload = <String, dynamic>{'status': status};
    if (lat != null) payload['lat'] = lat;
    if (lng != null) payload['lng'] = lng;
    final res = await authed.post('/orders/$id/courier-status/', data: payload);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<void> courierLocation(int id, double lat, double lng) async {
    await authed.post('/orders/$id/courier-location/', data: {'lat': lat, 'lng': lng});
  }

  /// Road route kitchen/courier → client (`GET /api/route/`).
  Future<Map<String, dynamic>?> roadRoute({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
  }) async {
    try {
      final res = await public.get('/route/', queryParameters: {
        'from_lat': fromLat,
        'from_lng': fromLng,
        'to_lat': toLat,
        'to_lng': toLng,
      });
      if (res.data is Map) return Map<String, dynamic>.from(res.data as Map);
    } catch (_) {}
    return null;
  }

  Future<void> smsRequest(String phone) async {
    await public.post('/auth/sms/request/', data: {'phone': phone});
  }

  Future<Map<String, dynamic>> smsVerify(String phone, String code) async {
    final res = await public.post('/auth/sms/verify/', data: {'phone': phone, 'code': code});
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    final res = await public.post('/auth/token/', data: {'username': username, 'password': password});
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<Map<String, dynamic>> me() async {
    final res = await authed.get('/auth/me/');
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<void> registerDeviceToken(String token, String platform) async {
    await authed.post('/auth/device-token/', data: {'token': token, 'platform': platform});
  }

  Future<void> unregisterDeviceToken(String token) async {
    await authed.delete('/auth/device-token/', data: {'token': token});
  }

  /// [payload] is a JSON map or a [FormData] (avatar upload).
  Future<Map<String, dynamic>> updateMe(Object payload) async {
    final res = await authed.patch('/auth/me/', data: payload);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<void> deleteMe() async {
    await authed.delete('/auth/me/');
  }

  Future<List<Map<String, dynamic>>> adminList(String path, [Map<String, dynamic>? params]) async {
    final res = await authed.get('/$path/', queryParameters: params);
    return asList(res.data).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>> adminPatch(String path, int id, Map<String, dynamic> payload) async {
    final res = await authed.patch('/$path/$id/', data: payload);
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<Map<String, dynamic>> iikoStatus() async {
    final res = await authed.get('/iiko/status/');
    return Map<String, dynamic>.from(res.data as Map);
  }

  Future<Map<String, dynamic>> iikoSync() async {
    final res = await authed.post('/iiko/sync/');
    return Map<String, dynamic>.from(res.data as Map);
  }
}
