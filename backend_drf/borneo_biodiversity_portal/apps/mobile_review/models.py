from django.conf import settings
from django.contrib.gis.geos import Point
from django.db import models
from django.db import transaction
from django.utils import timezone


class ReportSubmitter(models.Model):
    """Identitas singkat pelapor dari formulir awal aplikasi mobile."""

    report = models.OneToOneField(
        "api.MobileReport",
        on_delete=models.CASCADE,
        primary_key=True,
        related_name="submitter",
    )
    name = models.CharField("nama", max_length=120, blank=True)
    email = models.EmailField("email", blank=True)
    phone = models.CharField("nomor telepon", max_length=20, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        verbose_name = "Pelapor"
        verbose_name_plural = "Pelapor"

    def __str__(self):
        return self.name or self.email or "Anonim"


class ReportReview(models.Model):
    """Keputusan kurator atas satu laporan mobile.

    Laporan yang diterima, memiliki spesies, dan memiliki koordinat ditampilkan
    di peta distribusi sebagai satu `gis.Observation`. Titik itu dibuat, diperbarui,
    atau dihapus oleh `sync_map_point()`, sehingga peta selalu mengikuti keputusan
    terakhir kurator.
    """

    class Decision(models.TextChoices):
        PENDING = "PENDING", "Menunggu tinjauan"
        ACCEPTED = "ACCEPTED", "Diterima"
        REJECTED = "REJECTED", "Ditolak"

    report = models.OneToOneField(
        "api.MobileReport",
        on_delete=models.CASCADE,
        primary_key=True,
        related_name="review",
    )
    decision = models.CharField(
        "keputusan",
        max_length=10,
        choices=Decision.choices,
        default=Decision.PENDING,
        db_index=True,
    )
    show_on_map = models.BooleanField(
        "tampilkan di peta",
        default=True,
        help_text=(
            "Hanya berlaku untuk laporan yang diterima serta memiliki spesies dan "
            "koordinat. Matikan untuk menyembunyikan titik tanpa mengubah keputusan."
        ),
    )
    note = models.TextField("catatan kurator", blank=True)
    observation = models.OneToOneField(
        "borneo_gis.Observation",
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="mobile_review",
        help_text="Titik peta yang dibuat dari laporan ini.",
    )
    reviewed_by = models.ForeignKey(
        settings.AUTH_USER_MODEL,
        on_delete=models.SET_NULL,
        null=True,
        blank=True,
        related_name="mobile_report_reviews",
    )
    reviewed_at = models.DateTimeField(null=True, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)
    updated_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name = "Tinjauan laporan"
        verbose_name_plural = "Tinjauan laporan"

    def __str__(self):
        return f"{self.get_decision_display()} · {self.report_id}"

    # ------------------------------------------------------------------
    # Status peta
    # ------------------------------------------------------------------
    @property
    def has_species(self) -> bool:
        return self.report.species_id is not None

    @property
    def has_coordinates(self) -> bool:
        return self.report.latitude is not None and self.report.longitude is not None

    @property
    def map_eligible(self) -> bool:
        return self.has_species and self.has_coordinates

    @property
    def should_be_on_map(self) -> bool:
        return (
            self.decision == self.Decision.ACCEPTED
            and self.show_on_map
            and self.map_eligible
        )

    @property
    def is_on_map(self) -> bool:
        return self.observation_id is not None

    def _observation_date(self):
        moment = self.report.client_created_at or self.report.received_at or timezone.now()
        return timezone.localtime(moment).date()

    @transaction.atomic
    def sync_map_point(self):
        """Samakan titik peta dengan keputusan dan sakelar tampil di peta."""
        from borneo_biodiversity_portal.apps.gis.models import Observation

        report = self.report
        observation = self.observation

        if self.should_be_on_map:
            point = Point(report.longitude, report.latitude, srid=4326)
            if observation is None:
                observation = Observation.objects.create(
                    species_id=report.species_id,
                    point=point,
                    date=self._observation_date(),
                    count=1,
                    is_verified=True,
                    source_method=Observation.SourceMethod.GROUND,
                )
                self.observation = observation
                ReportReview.objects.filter(pk=self.pk).update(observation=observation)
            else:
                changed = []
                if observation.species_id != report.species_id:
                    observation.species_id = report.species_id
                    changed.append("species")
                if not observation.point.equals_exact(point, 1e-9):
                    observation.point = point
                    changed.append("point")
                if changed:
                    observation.save()
        elif observation is not None:
            self.observation = None
            ReportReview.objects.filter(pk=self.pk).update(observation=None)
            observation.delete()

    def set_decision(self, decision, *, user=None, save=True):
        self.decision = decision
        self.reviewed_by = user if decision != self.Decision.PENDING else None
        self.reviewed_at = timezone.now() if decision != self.Decision.PENDING else None
        if save:
            self.save(update_fields=["decision", "reviewed_by", "reviewed_at", "updated_at"])
            self.sync_map_point()


def review_for(report) -> ReportReview:
    """Ambil tinjauan laporan, atau buat baru berstatus PENDING."""
    review, _ = ReportReview.objects.get_or_create(report=report)
    return review
