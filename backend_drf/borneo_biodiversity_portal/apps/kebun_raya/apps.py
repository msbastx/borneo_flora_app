from django.apps import AppConfig


class KebunRayaConfig(AppConfig):
    """Penilaian awal laporan aplikasi mobile oleh Kebun Raya.

    App ini hanya menambah tabel baru. Model `api.MobileReport` dan tinjauan
    kurator di `mobile_review` tidak diubah. Kebun Raya memberi penilaian dan
    rekomendasi, lalu admin portal membuat keputusan akhir.
    """

    default_auto_field = "django.db.models.BigAutoField"
    name = "borneo_biodiversity_portal.apps.kebun_raya"
    label = "kebun_raya"
    verbose_name = "Kebun Raya"

    def ready(self):
        from . import signals  # noqa: F401
