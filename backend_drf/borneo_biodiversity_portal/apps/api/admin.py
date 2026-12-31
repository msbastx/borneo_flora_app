from django.contrib import admin

from .models import MobileReport


@admin.register(MobileReport)
class MobileReportAdmin(admin.ModelAdmin):
    list_display = (
        "id",
        "report_type",
        "status",
        "location_review_status",
        "species",
        "ai_key",
        "confidence",
        "allow_training",
        "training_consent",
        "client_id",
        "received_at",
    )
    # list_filter hanya boleh kolom nyata. `training_consent` adalah
    # property, jadi tidak boleh masuk ke sini; `allow_training` sudah
    # mewakili filter izin pelatihan.
    list_filter = ("report_type", "status", "location_review_status", "allow_training")
    search_fields = ("client_id", "ai_key", "model_version", "species__scientific_name")
    readonly_fields = ("client_id", "received_at", "updated_at")
    date_hierarchy = "received_at"
