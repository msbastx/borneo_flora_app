"""Mengisi `Species.ai_key` dari daftar kelas model on-device.

Aplikasi mobile mencari metadata spesies dengan `ai_key` (indeks kelas model).
Bila kolom itu kosong, aplikasi tidak dapat memverifikasi hasil identifikasi,
sehingga laporan temuan endemik dan foto dataset tidak pernah dikirim.

Perintah ini hanya MENGISI `ai_key` yang masih kosong. Nilai yang sudah ada
tidak pernah ditimpa. Tanpa `--apply`, perintah hanya menampilkan rencana.

    python manage.py assign_model_ai_keys            # uji coba
    python manage.py assign_model_ai_keys --apply    # simpan
"""

from pathlib import Path

from django.conf import settings
from django.core.management.base import BaseCommand
from django.core.management.base import CommandError
from django.db import transaction

from borneo_biodiversity_portal.apps.repository.models import Species

DEFAULT_CLASS_FILE = (
    Path(settings.APPS_DIR) / "apps" / "identifier" / "class_names.txt"
)
KINGDOM_PATH = "genus__family__order__class_field__phylum_division__kingdom__name__iexact"


def binomial(label: str) -> str:
    return " ".join(label.split()[:2])


class Command(BaseCommand):
    help = "Isi Species.ai_key yang kosong berdasarkan urutan class_names.txt model mobile."

    def add_arguments(self, parser):
        parser.add_argument(
            "--file",
            default=str(DEFAULT_CLASS_FILE),
            help="Berkas class_names.txt (satu label per baris, urutan = indeks kelas).",
        )
        parser.add_argument(
            "--apply",
            action="store_true",
            help="Simpan perubahan. Tanpa opsi ini hanya uji coba.",
        )

    def handle(self, *args, **options):
        path = Path(options["file"])
        if not path.exists():
            raise CommandError(f"Berkas tidak ditemukan: {path}")
        labels = [line.strip() for line in path.read_text(encoding="utf-8").splitlines() if line.strip()]

        plants = Species.objects.filter(**{KINGDOM_PATH: "Plantae"})
        taken = dict(
            Species.objects.exclude(ai_key__isnull=True).values_list("ai_key", "pk")
        )

        plan, already, conflict, missing = [], [], [], []
        for index, label in enumerate(labels):
            exact = list(plants.filter(scientific_name__iexact=label))
            candidates = exact or list(
                plants.filter(scientific_name__istartswith=binomial(label))
            )
            if not candidates:
                missing.append((index, label))
                continue
            if len(candidates) > 1:
                conflict.append((index, label, "lebih dari satu spesies cocok"))
                continue
            species = candidates[0]
            if species.ai_key == index:
                already.append((index, species))
                continue
            if species.ai_key is not None:
                conflict.append((index, label, f"spesies sudah memakai ai_key={species.ai_key}"))
                continue
            if index in taken:
                conflict.append((index, label, f"ai_key={index} sudah dipakai spesies id={taken[index]}"))
                continue
            plan.append((index, species))
            taken[index] = species.pk

        for index, species in plan:
            self.stdout.write(f"  set  ai_key={index:>2}  ->  #{species.pk} {species.scientific_name}")
        for index, label, reason in conflict:
            self.stdout.write(self.style.WARNING(f"  skip ai_key={index:>2}  {label}: {reason}"))
        for index, label in missing:
            self.stdout.write(self.style.WARNING(f"  none ai_key={index:>2}  {label}: tidak ada di katalog Plantae"))

        if options["apply"] and plan:
            with transaction.atomic():
                for index, species in plan:
                    Species.objects.filter(pk=species.pk, ai_key__isnull=True).update(ai_key=index)

        verb = "Disimpan" if options["apply"] else "Akan diisi (uji coba, tambahkan --apply)"
        self.stdout.write(self.style.SUCCESS(
            f"{verb}: {len(plan)} | sudah benar: {len(already)} | dilewati: {len(conflict)} | "
            f"tidak ditemukan: {len(missing)} | total kelas: {len(labels)}"
        ))
