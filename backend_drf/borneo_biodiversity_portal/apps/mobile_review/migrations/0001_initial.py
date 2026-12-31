import django.db.models.deletion
from django.conf import settings
from django.db import migrations
from django.db import models


def create_reviews_for_existing_reports(apps, schema_editor):
    """Laporan yang sudah masuk sebelum app ini ada ikut masuk antrean tinjauan."""
    MobileReport = apps.get_model("api", "MobileReport")
    ReportReview = apps.get_model("mobile_review", "ReportReview")
    existing = set(ReportReview.objects.values_list("report_id", flat=True))
    ReportReview.objects.bulk_create(
        [
            ReportReview(report_id=pk)
            for pk in MobileReport.objects.values_list("pk", flat=True)
            if pk not in existing
        ],
        batch_size=500,
    )


class Migration(migrations.Migration):
    initial = True

    dependencies = [
        ("api", "0002_mobilereport_species_alter_mobilereport_report_type"),
        ("borneo_gis", "0011_environmentalindicatorparameter_reading_parameter"),
        migrations.swappable_dependency(settings.AUTH_USER_MODEL),
    ]

    operations = [
        migrations.CreateModel(
            name="ReportSubmitter",
            fields=[
                (
                    "report",
                    models.OneToOneField(
                        on_delete=django.db.models.deletion.CASCADE,
                        primary_key=True,
                        related_name="submitter",
                        serialize=False,
                        to="api.mobilereport",
                    ),
                ),
                ("name", models.CharField(blank=True, max_length=120, verbose_name="nama")),
                ("email", models.EmailField(blank=True, max_length=254, verbose_name="email")),
                ("created_at", models.DateTimeField(auto_now_add=True)),
            ],
            options={"verbose_name": "Pelapor", "verbose_name_plural": "Pelapor"},
        ),
        migrations.CreateModel(
            name="ReportReview",
            fields=[
                (
                    "report",
                    models.OneToOneField(
                        on_delete=django.db.models.deletion.CASCADE,
                        primary_key=True,
                        related_name="review",
                        serialize=False,
                        to="api.mobilereport",
                    ),
                ),
                (
                    "decision",
                    models.CharField(
                        choices=[
                            ("PENDING", "Menunggu tinjauan"),
                            ("ACCEPTED", "Diterima"),
                            ("REJECTED", "Ditolak"),
                        ],
                        db_index=True,
                        default="PENDING",
                        max_length=10,
                        verbose_name="keputusan",
                    ),
                ),
                (
                    "show_on_map",
                    models.BooleanField(
                        default=True,
                        help_text=(
                            "Hanya berlaku untuk laporan yang diterima serta memiliki spesies dan "
                            "koordinat. Matikan untuk menyembunyikan titik tanpa mengubah keputusan."
                        ),
                        verbose_name="tampilkan di peta",
                    ),
                ),
                ("note", models.TextField(blank=True, verbose_name="catatan kurator")),
                ("reviewed_at", models.DateTimeField(blank=True, null=True)),
                ("created_at", models.DateTimeField(auto_now_add=True)),
                ("updated_at", models.DateTimeField(auto_now=True)),
                (
                    "observation",
                    models.OneToOneField(
                        blank=True,
                        help_text="Titik peta yang dibuat dari laporan ini.",
                        null=True,
                        on_delete=django.db.models.deletion.SET_NULL,
                        related_name="mobile_review",
                        to="borneo_gis.observation",
                    ),
                ),
                (
                    "reviewed_by",
                    models.ForeignKey(
                        blank=True,
                        null=True,
                        on_delete=django.db.models.deletion.SET_NULL,
                        related_name="mobile_report_reviews",
                        to=settings.AUTH_USER_MODEL,
                    ),
                ),
            ],
            options={"verbose_name": "Tinjauan laporan", "verbose_name_plural": "Tinjauan laporan"},
        ),
        migrations.RunPython(create_reviews_for_existing_reports, migrations.RunPython.noop),
    ]
