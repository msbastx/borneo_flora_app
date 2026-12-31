/// Membulatkan koordinat ke grid 0,01 derajat agar lokasi presisi tidak terkirim.
///
/// Pergeseran maksimum 0,005 derajat per sumbu. Di sekitar khatulistiwa itu
/// sekitar 0,56 km per sumbu atau 0,79 km secara diagonal, sehingga selalu
/// berada di dalam radius 1 km yang dijanjikan kepada pengguna. Grid ini masih
/// menyamarkan titik tumbuh, tetapi cukup rapat untuk peta sebaran.
abstract final class CoordinateApproximator {
  /// Jumlah sel grid per derajat (1 / 0,01).
  static const int cellsPerDegree = 100;

  static ({double latitude, double longitude}) approximate(
    double latitude,
    double longitude,
  ) {
    double snap(double value) =>
        (value * cellsPerDegree).round() / cellsPerDegree;
    return (latitude: snap(latitude), longitude: snap(longitude));
  }
}
