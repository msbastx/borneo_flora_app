import 'dart:async';

import 'package:connectivity_plus_platform_interface/connectivity_plus_platform_interface.dart';
import 'package:geolocator_platform_interface/geolocator_platform_interface.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// Pengganti galeri/kamera. Tes menentukan berkas yang "dipilih" pengguna.
///
/// Nilai `null` pada antrean meniru pengguna yang menutup galeri tanpa memilih.
class FakeImagePicker extends ImagePickerPlatform {
  final List<String?> _queue = [];
  int calls = 0;

  void enqueue(String? path) => _queue.add(path);

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    calls++;
    if (_queue.isEmpty) return null;
    final String? path = _queue.removeAt(0);
    return path == null ? null : XFile(path);
  }
}

/// Pengganti GPS dengan izin lokasi yang sudah diberikan.
class FakeGeolocator extends GeolocatorPlatform {
  FakeGeolocator({required this.latitude, required this.longitude});

  final double latitude;
  final double longitude;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    return Position(
      latitude: latitude,
      longitude: longitude,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 20,
      altitudeAccuracy: 1,
      heading: 0,
      headingAccuracy: 1,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

/// Status jaringan yang bisa dimatikan dan dinyalakan oleh tes.
///
/// Hanya memengaruhi pemeriksaan jaringan di aplikasi. Permintaan HTTP tetap
/// memakai jaringan asli perangkat, jadi saat dinyalakan lagi laporan benar-benar
/// terkirim ke server.
class FakeConnectivity extends ConnectivityPlatform {
  List<ConnectivityResult> _state = const [ConnectivityResult.wifi];
  final StreamController<List<ConnectivityResult>> _changes =
      StreamController<List<ConnectivityResult>>.broadcast();

  bool get isOnline => !_state.contains(ConnectivityResult.none);

  void setOnline(bool online) {
    _state = online
        ? const [ConnectivityResult.wifi]
        : const [ConnectivityResult.none];
    _changes.add(_state);
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => _state;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged => _changes.stream;
}
