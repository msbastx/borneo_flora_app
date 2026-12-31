"""Menghapus laporan mobile yang dibuat oleh pengujian blackbox.

Laporan uji dikenali dari salah satu ciri berikut:

- `client_id` diawali `bbt-` (dibuat skrip pengujian REST API), atau
- nama pelapor diawali `[BBT]` (dibuat tes integrasi aplikasi di HP).

Tanpa `--apply`, perintah hanya menampilkan daftar laporan yang akan dihapus.
Dengan `--apply`, laporan dihapus beserta berkas fotonya. Tinjauan kurator,
penilaian Kebun Raya, data pelapor, dan titik peta buatan laporan itu ikut
terhapus lewat relasi dan sinyal yang sudah ada.

    python manage.py hapus_laporan_uji            # lihat dulu
    python manage.py hapus_laporan_uji --apply    # hapus
"""

from django.core.management.base import BaseCommand
from django.db import transaction
from django.db.models import Q

from borneo_biodiversity_portal.apps.api.models import MobileReport

DEFAULT_CLIENT_PREFIX = "bbt-"
DEFAULT_REPORTER_PREFIX = "[BBT]"


class Command(BaseCommand):
    help = "Hapus laporan mobile hasil pengujian blackbox (client_id bbt- atau pelapor [BBT])."

    def add_arguments(self, parser):
        parser.add_argument(
            "--client-prefix",
            default=DEFAULT_CLIENT_PREFIX,
            help=f"Awalan client_id laporan uji (default: {DEFAULT_CLIENT_PREFIX}).",
        )
        parser.add_argument(
            "--reporter-prefix",
            default=DEFAULT_REPORTER_PREFIX,
            help=f"Awalan nama pelapor laporan uji (default: {DEFAULT_REPORTER_PREFIX}).",
        )
        parser.add_argument(
            "--apply",
            action="store_true",
            help="Hapus sungguhan. Tanpa opsi ini hanya uji coba.",
        )

    def handle(self, *args, **options):
        client_prefix = options["client_prefix"].strip()
        reporter_prefix = options["reporter_prefix"].strip()
        if len(client_prefix) < 3 or len(reporter_prefix) < 3:  # noqa: PLR2004
            self.stderr.write("Awalan terlalu pendek. Minimal 3 karakter agar tidak salah hapus.")
            return

        reports = (
            MobileReport.objects.filter(
                Q(client_id__startswith=client_prefix)
                | Q(submitter__name__startswith=reporter_prefix)
            )
            .select_related("submitter")
            .order_by("pk")
        )
        total = reports.count()
        if total == 0:
            self.stdout.write("Tidak ada laporan uji.")
            return

        for report in reports:
            submitter = getattr(report, "submitter", None)
            name = submitter.name if submitter else "-"
            self.stdout.write(
                f"  #{report.pk}  {report.report_type:<17} {report.client_id:<40} pelapor: {name}"
            )

        if not options["apply"]:
            self.stdout.write(
                self.style.WARNING(
                    f"{total} laporan uji ditemukan. Jalankan ulang dengan --apply untuk menghapus."
                )
            )
            return

        files = [r.image.name for r in reports if r.image]
        with transaction.atomic():
            for report in reports:
                report.delete()

        removed_files = 0
        storage = MobileReport._meta.get_field("image").storage  # noqa: SLF001
        for name in files:
            try:
                if storage.exists(name):
                    storage.delete(name)
                    removed_files += 1
            except OSError:
                continue

        self.stdout.write(
            self.style.SUCCESS(f"{total} laporan uji dihapus, {removed_files} berkas foto dihapus.")
        )
