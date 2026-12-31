from django.db import migrations, models


class Migration(migrations.Migration):
    initial = True

    dependencies = []

    operations = [
        migrations.CreateModel(
            name="MobileReport",
            fields=[
                ("id", models.BigAutoField(auto_created=True, primary_key=True, serialize=False, verbose_name="ID")),
                ("client_id", models.CharField(db_index=True, max_length=64, unique=True)),
                ("report_type", models.CharField(choices=[("UNKNOWN_IMAGE", "Flora tidak dikenali"), ("ENDEMIC_FINDING", "Temuan flora endemik")], max_length=24)),
                ("image", models.ImageField(upload_to="mobile_reports/%Y/%m/")),
                ("ai_key", models.IntegerField(blank=True, null=True)),
                ("confidence", models.FloatField(blank=True, null=True)),
                ("model_version", models.CharField(blank=True, default="", max_length=64)),
                ("allow_training", models.BooleanField(default=False)),
                ("latitude", models.FloatField(blank=True, null=True)),
                ("longitude", models.FloatField(blank=True, null=True)),
                ("coordinate_approximate", models.BooleanField(default=False)),
                ("client_created_at", models.DateTimeField(blank=True, null=True)),
                ("species_metadata_verified", models.BooleanField(default=False)),
                ("outside_conservation", models.BooleanField(blank=True, default=None, null=True)),
                ("location_review_status", models.CharField(choices=[("NOT_APPLICABLE", "Tidak berlaku"), ("PENDING_BOUNDARY_VALIDATION", "Menunggu validasi batas kawasan konservasi")], default="NOT_APPLICABLE", max_length=40)),
                ("status", models.CharField(choices=[("RECEIVED", "Diterima"), ("NEEDS_REVIEW", "Menunggu verifikasi kurator")], default="NEEDS_REVIEW", max_length=20)),
                ("received_at", models.DateTimeField(auto_now_add=True)),
                ("updated_at", models.DateTimeField(auto_now=True)),
            ],
            options={
                "verbose_name": "Laporan aplikasi mobile",
                "verbose_name_plural": "Laporan aplikasi mobile",
                "ordering": ["-received_at"],
            },
        ),
    ]
