from django.db.models.signals import post_save
from django.dispatch import receiver

from borneo_biodiversity_portal.apps.api.models import MobileReport

from .models import assessment_for


@receiver(post_save, sender=MobileReport, dispatch_uid="kebun_raya_assign_new_report")
def assign_new_report_to_garden(sender, instance, created, raw=False, **kwargs):
    """Laporan baru langsung diberikan ke kebun raya sesuai lokasinya."""
    if not created or raw:
        return
    assessment_for(instance)
