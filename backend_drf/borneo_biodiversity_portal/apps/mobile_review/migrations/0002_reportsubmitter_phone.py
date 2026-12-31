from django.db import migrations
from django.db import models


class Migration(migrations.Migration):
    """Menambah kolom nomor telepon pada tabel pelapor milik app ini saja."""

    dependencies = [
        ("mobile_review", "0001_initial"),
    ]

    operations = [
        migrations.AddField(
            model_name="reportsubmitter",
            name="phone",
            field=models.CharField(blank=True, max_length=20, verbose_name="nomor telepon"),
        ),
    ]
