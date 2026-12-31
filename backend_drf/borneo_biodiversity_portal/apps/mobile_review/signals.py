from django.db.models.signals import post_save
from django.db.models.signals import pre_delete
from django.dispatch import receiver

from borneo_biodiversity_portal.apps.api.models import MobileReport
from borneo_biodiversity_portal.apps.repository.models import Species

from .models import ReportReview


def _species_for_endemic_finding(report):
    """Endpoint `findings` hanya menyimpan `ai_key`. Spesiesnya dicari di sini.

    Hanya untuk temuan endemik: aplikasi mengirimnya setelah metadata server
    memastikan spesies tersebut. Citra tidak dikenali sengaja tidak dicocokkan,
    karena tebakan model untuk citra itu belum dapat dipercaya.
    """
    if (
        report.report_type != MobileReport.ReportType.ENDEMIC_FINDING
        or report.species_id is not None
        or report.ai_key is None
    ):
        return None
    return Species.objects.filter(ai_key=report.ai_key).order_by("id").first()


@receiver(post_save, sender=MobileReport, dispatch_uid="mobile_review_create_review")
def create_review_for_new_report(sender, instance, created, raw=False, **kwargs):
    """Setiap laporan baru langsung masuk antrean tinjauan (PENDING)."""
    if not created or raw:
        return
    species = _species_for_endemic_finding(instance)
    if species is not None:
        # update() tidak memicu post_save lagi.
        MobileReport.objects.filter(pk=instance.pk).update(species=species)
        instance.species = species
    ReportReview.objects.get_or_create(report=instance)


@receiver(post_save, sender=MobileReport, dispatch_uid="mobile_review_sync_point")
def keep_map_point_in_sync(sender, instance, created, raw=False, **kwargs):
    """Jika kurator mengganti spesies atau koordinat laporan, titik peta ikut diperbarui."""
    if created or raw:
        return
    review = ReportReview.objects.filter(report=instance).select_related("observation").first()
    if review is not None:
        review.report = instance
        review.sync_map_point()


@receiver(pre_delete, sender=ReportReview, dispatch_uid="mobile_review_remove_point")
def remove_map_point_with_review(sender, instance, **kwargs):
    """Menghapus laporan (atau tinjauannya) ikut menghapus titik peta buatannya.

    Hanya titik yang dibuat dari laporan ini yang dihapus. Observasi lain di
    peta tidak tersentuh.
    """
    if instance.observation_id is not None:
        from borneo_biodiversity_portal.apps.gis.models import Observation

        Observation.objects.filter(pk=instance.observation_id).delete()
