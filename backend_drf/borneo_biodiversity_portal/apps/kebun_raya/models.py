"""Model Kebun Raya: daftar kebun raya, stafnya, dan penilaian laporan.

Alur laporan aplikasi mobile:

1. Laporan masuk lalu otomatis diberikan ke satu Kebun Raya berdasarkan lokasi.
2. Staf Kebun Raya menilai laporan di panel Kebun Raya (diterima atau ditolak),
   memberi rekomendasi peta, usulan spesies, koreksi jenis laporan, dan catatan.
3. Admin portal melihat penilaian itu lalu membuat keputusan akhir di
   `mobile_review.ReportReview`. Titik peta hanya dibuat oleh keputusan akhir.
"""

import math

from django.conf import settings
from django.db import models
from django.db.models import Q
from django.utils import timezone

from borneo_biodiversity_portal.apps.mobile_review.labels import REPORT_TYPE_CHOICES

EARTH_RADIUS_KM = 6371.0088


def distance_km(lat1, lon1, lat2, lon2):
    """Jarak dua titik di permukaan bumi (rumus haversine), dalam kilometer."""
    phi1, phi2 = math.radians(lat1), math.radians(lat2)
    d_phi = math.radians(lat2 - lat1)
    d_lambda = math.radians(lon2 - lon1)
    a = (
        math.sin(d_phi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(d_lambda / 2) ** 2
    )
    return 2 * EARTH_RADIUS_KM * math.asin(math.sqrt(a))


class BotanicalGarden(models.Model):
    name = models.CharField("nama kebun raya", max_length=150, unique=True)
    slug = models.SlugField("kode singkat", max_length=60, unique=True)
    address = models.TextField("alamat", blank=True)
    center_latitude = models.FloatField(
        "lintang titik pusat",
        help_text="Contoh: -1.13639 (selatan bernilai negatif).",
    )
    center_longitude = models.FloatField(
        "bujur titik pusat", help_text="Contoh: 116.85806."
    )
    radius_km = models.PositiveIntegerField(
        "radius wilayah kerja (km)",
        default=50,
        help_text="Laporan dengan koordinat di dalam radius ini masuk ke kebun raya ini.",
    )
    is_default = models.BooleanField(
        "kebun raya default",
        default=False,
        help_text=(
            "Menerima laporan tanpa koordinat dan laporan di luar wilayah kerja "
            "semua kebun raya. Hanya satu kebun raya yang boleh menjadi default."
        ),
    )
    is_active = models.BooleanField("aktif", default=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["name"]
        verbose_name = "kebun raya"
        verbose_name_plural = "kebun raya"
        constraints = [
            models.UniqueConstraint(
                fields=["is_default"],
                condition=Q(is_default=True),
                name="kebun_raya_single_default",
            ),
        ]

    def __str__(self):
        return self.name

    def distance_to(self, latitude, longitude):
        return distance_km(
            self.center_latitude, self.center_longitude, latitude, longitude
        )

    def covers(self, latitude, longitude):
        return self.distance_to(latitude, longitude) <= self.radius_km


class GardenStaff(models.Model):
    """Akun yang boleh masuk ke panel Kebun Raya untuk kebun raya tertentu.

    Peran pengguna portal (`User.role`) tidak diubah. Hak akses panel cukup
    ditentukan oleh keanggotaan di tabel ini.
    """

    garden = models.ForeignKey(
        BotanicalGarden,
        on_delete=models.CASCADE,
        related_name="staff",
        verbose_name="kebun raya",
    )
    user = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.CASCADE,
        related_name="garden_memberships",
        verbose_name="akun",
    )
    is_active = models.BooleanField("aktif", default=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = "staf kebun raya"
        verbose_name_plural = "staf kebun raya"
        constraints = [
            models.UniqueConstraint(
                fields=["garden", "user"], name="kebun_raya_unique_staff"
            ),
        ]

    def __str__(self):
        return f"{self.user} · {self.garden}"


def gardens_for(user):
    """Kebun raya yang boleh dikelola akun ini. Superuser boleh semuanya."""
    if user is None or not user.is_authenticated or not user.is_active:
        return BotanicalGarden.objects.none()
    if user.is_superuser:
        return BotanicalGarden.objects.all()
    return BotanicalGarden.objects.filter(
        is_active=True,
        staff__user=user,
        staff__is_active=True,
    ).distinct()


class GardenAssessment(models.Model):
    class Verdict(models.TextChoices):
        PENDING = "PENDING", "Menunggu penilaian"
        ACCEPTED = "ACCEPTED", "Diterima Kebun Raya"
        REJECTED = "REJECTED", "Ditolak Kebun Raya"

    class MapRecommendation(models.TextChoices):
        UNDECIDED = "UNDECIDED", "Belum ditentukan"
        RECOMMEND = "RECOMMEND", "Sarankan masuk peta"
        NOT_RECOMMEND = "NOT_RECOMMEND", "Jangan masukkan ke peta"

    class AssignmentMethod(models.TextChoices):
        LOCATION = "LOCATION", "Otomatis dari lokasi"
        DEFAULT = "DEFAULT", "Kebun raya default"
        MANUAL = "MANUAL", "Dipindahkan admin portal"
        UNASSIGNED = "UNASSIGNED", "Belum ada kebun raya"

    report = models.OneToOneField(
        "api.MobileReport",
        on_delete=models.CASCADE,
        primary_key=True,
        related_name="garden_assessment",
        verbose_name="laporan",
    )
    garden = models.ForeignKey(
        BotanicalGarden,
        on_delete=models.PROTECT,
        null=True,
        blank=True,
        related_name="assessments",
        verbose_name="kebun raya",
    )
    assignment_method = models.CharField(
        "cara penugasan",
        max_length=12,
        choices=AssignmentMethod.choices,
        default=AssignmentMethod.UNASSIGNED,
    )
    distance_km = models.FloatField("jarak dari kebun raya (km)", null=True, blank=True)

    verdict = models.CharField(
        "penilaian kebun raya",
        max_length=10,
        choices=Verdict.choices,
        default=Verdict.PENDING,
        db_index=True,
    )
    map_recommendation = models.CharField(
        "rekomendasi peta",
        max_length=14,
        choices=MapRecommendation.choices,
        default=MapRecommendation.UNDECIDED,
    )
    suggested_species = models.ForeignKey(
        "repository.Species",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
        verbose_name="usulan spesies",
        help_text="Isi bila spesies pada laporan kosong atau perlu diganti.",
    )
    suggested_report_type = models.CharField(
        "usulan jenis laporan",
        max_length=24,
        choices=REPORT_TYPE_CHOICES,
        blank=True,
        help_text="Kosongkan bila jenis laporan sudah benar.",
    )
    note = models.TextField(
        "catatan untuk admin portal",
        blank=True,
        help_text="Alasan penilaian, kondisi foto, atau hal lain yang perlu diketahui admin portal.",
    )
    assessed_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="+",
        verbose_name="dinilai oleh",
    )
    assessed_at = models.DateTimeField("waktu penilaian", null=True, blank=True)
    created_at = models.DateTimeField("masuk ke kebun raya", auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        ordering = ["-report__received_at"]
        verbose_name = "laporan masuk"
        verbose_name_plural = "laporan masuk"

    def __str__(self):
        return f"Laporan #{self.report_id}"

    # ------------------------------------------------------------------
    # Penugasan kebun raya
    # ------------------------------------------------------------------
    def assign_by_location(self, save=True):
        garden, method, distance = resolve_garden(
            self.report.latitude, self.report.longitude
        )
        self.garden = garden
        self.assignment_method = method
        self.distance_km = distance
        if save:
            self.save(
                update_fields=[
                    "garden",
                    "assignment_method",
                    "distance_km",
                    "updated_at",
                ]
            )
        return garden

    def assign_manually(self, garden, save=True):
        self.garden = garden
        self.assignment_method = self.AssignmentMethod.MANUAL
        report = self.report
        if (
            garden is not None
            and report.latitude is not None
            and report.longitude is not None
        ):
            self.distance_km = round(
                garden.distance_to(report.latitude, report.longitude), 2
            )
        else:
            self.distance_km = None
        if save:
            self.save(
                update_fields=[
                    "garden",
                    "assignment_method",
                    "distance_km",
                    "updated_at",
                ]
            )

    # ------------------------------------------------------------------
    # Penilaian
    # ------------------------------------------------------------------
    def set_verdict(self, verdict, *, user=None, save=True):
        self.verdict = verdict
        if verdict == self.Verdict.PENDING:
            self.assessed_by = None
            self.assessed_at = None
        else:
            self.assessed_by = user
            self.assessed_at = timezone.now()
        if verdict == self.Verdict.REJECTED:
            self.map_recommendation = self.MapRecommendation.NOT_RECOMMEND
        if save:
            self.save(
                update_fields=[
                    "verdict",
                    "map_recommendation",
                    "assessed_by",
                    "assessed_at",
                    "updated_at",
                ],
            )

    @property
    def is_assessed(self):
        return self.verdict != self.Verdict.PENDING

    @property
    def effective_species(self):
        """Spesies yang akan dipakai bila rekomendasi diterapkan."""
        return self.suggested_species or self.report.species

    @property
    def has_coordinates(self):
        return self.report.latitude is not None and self.report.longitude is not None

    def map_problems(self):
        """Alasan laporan belum bisa disarankan masuk peta (daftar kosong = bisa)."""
        problems = []
        if not self.has_coordinates:
            problems.append("laporan tidak memiliki koordinat")
        if self.effective_species is None:
            problems.append("spesies belum dipilih (isi usulan spesies)")
        return problems


def resolve_garden(latitude, longitude):
    """Tentukan kebun raya untuk sebuah koordinat.

    Mengembalikan `(garden, cara_penugasan, jarak_km)`. Bila koordinat berada di
    wilayah kerja beberapa kebun raya, yang terdekat dipilih. Bila tidak ada yang
    cocok, laporan masuk ke kebun raya default.
    """
    Method = GardenAssessment.AssignmentMethod
    gardens = list(BotanicalGarden.objects.filter(is_active=True))
    if latitude is not None and longitude is not None:
        nearest = None
        for garden in gardens:
            distance = garden.distance_to(latitude, longitude)
            if distance <= garden.radius_km and (
                nearest is None or distance < nearest[1]
            ):
                nearest = (garden, distance)
        if nearest is not None:
            return nearest[0], Method.LOCATION, round(nearest[1], 2)

    default = next((g for g in gardens if g.is_default), None)
    if default is None:
        return None, Method.UNASSIGNED, None
    distance = None
    if latitude is not None and longitude is not None:
        distance = round(default.distance_to(latitude, longitude), 2)
    return default, Method.DEFAULT, distance


def assessment_for(report):
    """Ambil penilaian Kebun Raya untuk laporan, atau buat baru beserta penugasannya."""
    assessment = GardenAssessment.objects.filter(report=report).first()
    if assessment is not None:
        return assessment
    garden, method, distance = resolve_garden(report.latitude, report.longitude)
    assessment, _ = GardenAssessment.objects.get_or_create(
        report=report,
        defaults={
            "garden": garden,
            "assignment_method": method,
            "distance_km": distance,
        },
    )
    return assessment
