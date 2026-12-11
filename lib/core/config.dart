/// Production API. Override at build time:
/// flutter run --dart-define=API_BASE=http://127.0.0.1:8000/api
const _envApi = String.fromEnvironment('API_BASE', defaultValue: '');

const _prodApi = 'https://api.digardog.tj/api';

String get kApiBase {
  if (_envApi.isNotEmpty) return _envApi;
  return _prodApi;
}

String get kApiOrigin => kApiBase.replaceFirst(RegExp(r'/api/?$'), '');

String mediaUrl(String? url) {
  if (url == null || url.isEmpty) return '';
  if (url.startsWith('http://') || url.startsWith('https://')) return url;
  return '$kApiOrigin${url.startsWith('/') ? '' : '/'}$url';
}
