"""Data awal: Kebun Raya Balikpapan sebagai kebun raya default.

Lalu setiap laporan mobile yang sudah ada diberikan ke kebun raya tersebut
dengan status "Menunggu penilaian". Tabel milik app lain tidak diubah.

Koordinat pusat: 1°8'11" LS, 116°51'29" BT (Karang Joang, Balikpapan Utara).
"""

import math

from django.db import migrations

CENTER_LAT = -1.13639
CENTER_LON = 116.85806
RADIUS_KM = 50


def _distance_km(lat1, lon1, lat2, lon2):
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lambda = math.radians(lon2 - lon1)
    a = math.sin(d_phi / 2) ** 2 + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2) ** 2
    return 2 * 6371.0088 * math.asin(math.sqrt(a))


def seed(apps, schema_editor):
    BotanicalGarden = apps.get_model("kebun_raya", "BotanicalGarden")
    GardenAssessment = apps.get_model("kebun_raya", "GardenAssessment")
    MobileReport = apps.get_model("api", "MobileReport")

    garden, _ = BotanicalGarden.objects.get_or_create(
        slug="balikpapan",
        defaults={
            "name": "Kebun Raya Balikpapan",
            "address": (
                "Jl. Soekarno-Hatta KM 15, Karang Joang, Balikpapan Utara, "
                "Kota Balikpapan, Kalimantan Timur"
            ),
            "center_latitude": CENTER_LAT,
            "center_longitude": CENTER_LON,
            "radius_km": RADIUS_KM,
            "is_default": not BotanicalGarden.objects.filter(is_default=True).exists(),
            "is_active": True,
        },
    )

    existing = set(GardenAssessment.objects.values_list("report_id", flat=True))
    for report in MobileReport.objects.exclude(pk__in=existing).only("pk", "latitude", "longitude"):
        distance = None
        method = "DEFAULT"
        if report.latitude is not None and report.longitude is not None:
            distance = round(
                _distance_km(garden.center_latitude, garden.center_longitude,
                             report.latitude, report.longitude),
                2,
            )
            if distance <= garden.radius_km:
                method = "LOCATION"
        GardenAssessment.objects.create(
            report_id=report.pk,
            garden=garden,
            assignment_method=method,
            distance_km=distance,
        )


def unseed(apps, schema_editor):
    # Data dihapus bersama tabelnya saat migrasi 0001 dibatalkan.
    pass


class Migration(migrations.Migration):
    dependencies = [
        ("kebun_raya", "0001_initial"),
    ]

    operations = [
        migrations.RunPython(seed, unseed),
    ]
