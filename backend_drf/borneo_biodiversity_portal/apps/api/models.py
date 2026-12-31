from django.db import models


class MobileReport(models.Model):
    """Laporan dari aplikasi mobile, disimpan untuk ditinjau kurator.

    Laporan tidak otomatis menjadi Observation publik. Status lokasi di luar
    kawasan konservasi tetap pending sampai server memiliki dataset batas
    kawasan konservasi yang otoritatif.
    """

    class ReportType(models.TextChoices):
        UNKNOWN_IMAGE = "UNKNOWN_IMAGE", "Flora tidak dikenali"
        ENDEMIC_FINDING = "ENDEMIC_FINDING", "Temuan flora endemik"
        GENERIC_SIGHTING = "GENERIC_SIGHTING", "Generic sighting"

    class Status(models.TextChoices):
        RECEIVED = "RECEIVED", "Diterima"
        NEEDS_REVIEW = "NEEDS_REVIEW", "Menunggu verifikasi kurator"

    class LocationReviewStatus(models.TextChoices):
        NOT_APPLICABLE = "NOT_APPLICABLE", "Tidak berlaku"
        PENDING_BOUNDARY_VALIDATION = (
            "PENDING_BOUNDARY_VALIDATION",
            "Menunggu validasi batas kawasan konservasi",
        )

    client_id = models.CharField(max_length=64, unique=True, db_index=True)
    report_type = models.CharField(max_length=24, choices=ReportType.choices)
    image = models.ImageField(upload_to="mobile_reports/%Y/%m/")
    ai_key = models.IntegerField(null=True, blank=True)
    confidence = models.FloatField(null=True, blank=True)
    model_version = models.CharField(max_length=64, blank=True, default="")
    allow_training = models.BooleanField(default=False)
    latitude = models.FloatField(null=True, blank=True)
    longitude = models.FloatField(null=True, blank=True)
    coordinate_approximate = models.BooleanField(default=False)
    client_created_at = models.DateTimeField(null=True, blank=True)
    species_metadata_verified = models.BooleanField(default=False)
    outside_conservation = models.BooleanField(null=True, blank=True, default=None)
    location_review_status = models.CharField(
        max_length=40,
        choices=LocationReviewStatus.choices,
        default=LocationReviewStatus.NOT_APPLICABLE,
    )
    status = models.CharField(
        max_length=20,
        choices=Status.choices,
        default=Status.NEEDS_REVIEW,
    )
    received_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    # ------------------------------------------------------------------
    # Field untuk laporan sighting generik (bahan pengembangan model).
    # Ditaruh di sini, sejajar dengan field lain di atas.
    # ------------------------------------------------------------------

    species = models.ForeignKey(
        "repository.Species",
        null=True,
        blank=True,
        on_delete=models.SET_NULL,
        related_name="mobile_reports",
        help_text="Spesies hasil identifikasi pada laporan sighting generik.",
    )

    class Meta:
        ordering = ["-received_at"]
        verbose_name = "Laporan aplikasi mobile"
        verbose_name_plural = "Laporan aplikasi mobile"

    def __str__(self):
        return f"{self.get_report_type_display()} · {self.client_id}"

    @property
    def training_consent(self) -> bool:
        """Izin penggunaan citra untuk pengembangan model.

        Sengaja dibuat property, bukan kolom. `allow_training` sudah berasal
        dari payload klien, jadi tidak perlu menyimpan izin yang sama dua
        kali. Property ini dipakai supaya serializer admin dan API bisa
        membaca `training_consent` tanpa kolom tambahan.
        """
        return self.allow_training
