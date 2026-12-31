from django.apps import AppConfig


class MobileReviewConfig(AppConfig):
    """Peninjauan laporan aplikasi mobile.

    App ini hanya menambah objek baru di samping app `api`. Model, migrasi,
    view, dan URL milik app `api` tidak diubah. Hubungan ke laporan dibuat
    lewat OneToOneField ke `api.MobileReport`.
    """

    default_auto_field = "django.db.models.BigAutoField"
    name = "borneo_biodiversity_portal.apps.mobile_review"
    label = "mobile_review"
    verbose_name = "Peninjauan Laporan Mobile"

    def ready(self):
        from . import signals  # noqa: F401
