"""Label bahasa Indonesia yang mudah dipahami untuk laporan aplikasi mobile.

Model `api.MobileReport` milik portal tidak diubah. Nilai di database tetap
sama (contoh `GENERIC_SIGHTING`). Label di bawah hanya dipakai saat menampilkan
data di admin portal dan panel Kebun Raya.
"""

REPORT_TYPE_LABELS = {
    "UNKNOWN_IMAGE": "Flora tidak dikenali",
    "ENDEMIC_FINDING": "Temuan flora endemik",
    "GENERIC_SIGHTING": "Flora generik",
}

REPORT_TYPE_HELP = {
    "UNKNOWN_IMAGE": (
        "Model AI tidak yakin dengan foto ini. Pengguna mengirimnya agar "
        "diperiksa langsung oleh manusia."
    ),
    "ENDEMIC_FINDING": (
        "Model AI mengenali flora endemik Kalimantan. Pengguna menyetujui "
        "pengiriman foto beserta lokasinya."
    ),
    "GENERIC_SIGHTING": (
        "Flora umum (bukan endemik) yang dikenali model AI. Fotonya dikirim "
        "untuk menambah dataset pelatihan model."
    ),
}

REPORT_TYPE_CHOICES = list(REPORT_TYPE_LABELS.items())

# Nama kolom `api.MobileReport` dalam bahasa sehari-hari.
FIELD_LABELS = {
    "id": "No.",
    "client_id": "ID laporan dari aplikasi",
    "report_type": "Jenis laporan",
    "image": "Foto",
    "species": "Spesies",
    "ai_key": "Nomor kelas model AI",
    "confidence": "Tingkat keyakinan model AI",
    "model_version": "Versi model AI",
    "allow_training": "Boleh dipakai melatih AI",
    "latitude": "Lintang (latitude)",
    "longitude": "Bujur (longitude)",
    "coordinate_approximate": "Koordinat dibulatkan",
    "client_created_at": "Waktu foto diambil",
    "species_metadata_verified": "Data spesies sudah terverifikasi",
    "outside_conservation": "Di luar kawasan konservasi",
    "location_review_status": "Status pemeriksaan lokasi",
    "status": "Status laporan",
    "received_at": "Diterima server",
    "updated_at": "Terakhir diperbarui",
}

FIELD_HELP = {
    "species": (
        "Spesies flora pada laporan ini. Wajib diisi agar laporan dapat tampil "
        "di peta persebaran."
    ),
}


def report_type_label(value):
    return REPORT_TYPE_LABELS.get(value, value or "-")


def confidence_label(value):
    if value is None:
        return "-"
    return f"{value * 100:.1f}%"
