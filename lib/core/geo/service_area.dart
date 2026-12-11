import 'package:latlong2/latlong.dart';

/// DigarDog delivery area (Тоҷикистон). Emulator default GPS is Mountain View, CA.
const khujandCenter = LatLng(40.2839, 69.6277);

/// Rough Tajikistan bounds — rejects Android emulator / laptop fake USA coords.
bool isInServiceArea(double lat, double lng) {
  if (!lat.isFinite || !lng.isFinite) return false;
  if (lat.abs() < 0.5 && lng.abs() < 0.5) return false;
  return lat >= 36.5 && lat <= 41.2 && lng >= 67.2 && lng <= 75.3;
}

LatLng? serviceAreaPoint(double lat, double lng) =>
    isInServiceArea(lat, lng) ? LatLng(lat, lng) : null;
