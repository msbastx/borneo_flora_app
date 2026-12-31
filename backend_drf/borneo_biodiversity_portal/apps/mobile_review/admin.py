"""Admin peninjauan laporan aplikasi mobile.

`MobileReportAdmin` milik app `api` tidak diubah. Kelas di bawah mewarisinya,
menambah pratinjau foto, data pelapor, keputusan kurator, dan sakelar peta, lalu
didaftarkan ulang untuk model yang sama.
"""

import io
import os
import zipfile

from django.contrib import admin
from django.contrib import messages
from django.http import HttpResponse
from django.utils.html import format_html
from unfold.admin import ModelAdmin as UnfoldModelAdmin
from unfold.admin import StackedInline

from borneo_biodiversity_portal.apps.api.admin import MobileReportAdmin
from borneo_biodiversity_portal.apps.api.models import MobileReport

from .labels import FIELD_HELP
from .labels import FIELD_LABELS
from .labels import REPORT_TYPE_HELP
from .labels import REPORT_TYPE_LABELS
from .labels import confidence_label
from .models import ReportReview
from .models import ReportSubmitter
from .models import review_for

Decision = ReportReview.Decision


class ReportReviewInline(StackedInline):
    model = ReportReview
    fk_name = "report"
    can_delete = False
    extra = 0
    min_num = 1
    max_num = 1
    verbose_name = "Tinjauan kurator"
    verbose_name_plural = "Tinjauan kurator"
    fields = ("decision", "show_on_map", "note", "map_status", "reviewed_by", "reviewed_at")
    readonly_fields = ("map_status", "reviewed_by", "reviewed_at")

    @admin.display(description="Status peta")
    def map_status(self, obj):
        return _map_status_text(obj)


class ReportSubmitterInline(StackedInline):
    model = ReportSubmitter
    fk_name = "report"
    can_delete = False
    extra = 0
    max_num = 1
    verbose_name = "Pelapor"
    verbose_name_plural = "Pelapor"
    fields = ("name", "email", "phone", "created_at")
    readonly_fields = ("name", "email", "phone", "created_at")

    def has_add_permission(self, request, obj=None):
        return False


def _map_status_text(review):
    if review is None or review.pk is None:
        return "Belum ditinjau."
    if review.is_on_map:
        return "Tampil di peta distribusi."
    if review.decision != Decision.ACCEPTED:
        return "Tidak tampil: laporan belum diterima."
    if not review.show_on_map:
        return "Disembunyikan oleh kurator."
    if not review.has_species:
        return "Tidak tampil: pilih spesies laporan terlebih dahulu."
    if not review.has_coordinates:
        return "Tidak tampil: laporan tanpa koordinat."
    return "Belum tampil."


class ReportTypeFilter(admin.SimpleListFilter):
    """Filter jenis laporan dengan label yang mudah dipahami."""

    title = "jenis laporan"
    parameter_name = "report_type__exact"

    def lookups(self, request, model_admin):
        return list(REPORT_TYPE_LABELS.items())

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(report_type=self.value())
        return queryset


def _yes_no_filter(field, title):
    class YesNoFilter(admin.SimpleListFilter):
        parameter_name = f"{field}__exact"

        def lookups(self, request, model_admin):
            return [("1", "Ya"), ("0", "Tidak")]

        def queryset(self, request, queryset):
            if self.value() in ("1", "0"):
                return queryset.filter(**{field: self.value() == "1"})
            return queryset

    YesNoFilter.title = title
    YesNoFilter.__name__ = f"{field.title().replace('_', '')}Filter"
    return YesNoFilter


class DecisionFilter(admin.SimpleListFilter):
    title = "keputusan admin portal"
    parameter_name = "review__decision__exact"

    def lookups(self, request, model_admin):
        return list(Decision.choices)

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(review__decision=self.value())
        return queryset


admin.site.unregister(MobileReport)


@admin.register(MobileReport)
class MobileReportReviewAdmin(MobileReportAdmin, UnfoldModelAdmin):
    inlines = (ReportReviewInline, ReportSubmitterInline)
    list_display = (
        "report_no",
        "thumbnail",
        "report_type_label",
        "species_label",
        "reporter",
        "decision_label",
        "on_map",
        "training_label",
        "received_label",
    )
    list_display_links = ("report_no", "thumbnail")
    list_filter = (
        ReportTypeFilter,
        DecisionFilter,
        _yes_no_filter("review__show_on_map", "sakelar tampil di peta"),
        _yes_no_filter("allow_training", "boleh dipakai melatih AI"),
        _yes_no_filter("coordinate_approximate", "koordinat dibulatkan"),
    )
    search_fields = (
        "client_id",
        "ai_key",
        "model_version",
        "species__scientific_name",
        "species__common_name",
        "submitter__name",
        "submitter__email",
        "submitter__phone",
    )
    list_select_related = ("species", "review", "submitter")
    autocomplete_fields = ()
    # Kolom bawaan model ditampilkan lewat fungsi di bawah agar labelnya
    # berbahasa Indonesia tanpa mengubah model `api.MobileReport`.
    readonly_fields = (
        "client_id_label",
        "report_type_detail",
        "image_preview",
        "coordinates_link",
        "ai_key_label",
        "confidence_detail",
        "model_version_label",
        "training_detail",
        "latitude_label",
        "longitude_label",
        "approximate_label",
        "taken_at_label",
        "received_label",
        "updated_label",
    )
    fieldsets = (
        ("Foto", {"fields": ("image_preview",)}),
        (
            "Hasil identifikasi",
            {
                "fields": (
                    "report_type_detail",
                    "species",
                    "ai_key_label",
                    "confidence_detail",
                    "model_version_label",
                    "training_detail",
                ),
                "description": (
                    "Pilih spesies bila laporan flora tidak dikenali ternyata sudah ada "
                    "di katalog. Laporan hanya tampil di peta bila memiliki spesies."
                ),
            },
        ),
        (
            "Lokasi",
            {
                "fields": (
                    "coordinates_link",
                    "latitude_label",
                    "longitude_label",
                    "approximate_label",
                )
            },
        ),
        (
            "Metadata",
            {
                "classes": ("collapse",),
                "fields": (
                    "client_id_label",
                    "status",
                    "location_review_status",
                    "taken_at_label",
                    "received_label",
                    "updated_label",
                ),
            },
        ),
    )
    actions = (
        "accept_reports",
        "reject_reports",
        "reset_reports",
        "show_on_map",
        "hide_from_map",
        "download_training_images",
    )

    # ------------------------------------------------------------------
    # Kolom daftar
    # ------------------------------------------------------------------
    @admin.display(description="No.", ordering="id")
    def report_no(self, obj):
        return f"#{obj.pk}"

    @admin.display(description="Jenis laporan", ordering="report_type")
    def report_type_label(self, obj):
        return REPORT_TYPE_LABELS.get(obj.report_type, obj.report_type)

    @admin.display(description="Spesies", ordering="species__scientific_name")
    def species_label(self, obj):
        if not obj.species_id:
            return "-"
        return format_html("<em>{}</em>", obj.species.scientific_name)

    @admin.display(description="Boleh latih AI", boolean=True, ordering="allow_training")
    def training_label(self, obj):
        return obj.allow_training

    @admin.display(description="Diterima server", ordering="received_at")
    def received_label(self, obj):
        return obj.received_at

    @admin.display(description="Foto")
    def thumbnail(self, obj):
        if not obj.image:
            return "-"
        return format_html(
            '<img src="{}" alt="" style="width:56px;height:56px;object-fit:cover;'
            'border-radius:6px;">',
            obj.image.url,
        )

    @admin.display(description="Pelapor")
    def reporter(self, obj):
        submitter = getattr(obj, "submitter", None)
        if submitter is None:
            return "-"
        contact = " · ".join(v for v in (submitter.email, submitter.phone) if v)
        if contact:
            return format_html("{}<br><small>{}</small>", submitter.name or "-", contact)
        return submitter.name or "-"

    @admin.display(description="Keputusan", ordering="review__decision")
    def decision_label(self, obj):
        review = getattr(obj, "review", None)
        decision = review.decision if review else Decision.PENDING
        colors = {
            Decision.PENDING: "#b45309",
            Decision.ACCEPTED: "#15803d",
            Decision.REJECTED: "#b91c1c",
        }
        return format_html(
            '<span style="color:{};font-weight:600;">{}</span>',
            colors[decision],
            Decision(decision).label,
        )

    @admin.display(description="Di peta", boolean=True)
    def on_map(self, obj):
        review = getattr(obj, "review", None)
        return bool(review and review.is_on_map)

    # ------------------------------------------------------------------
    # Kolom detail
    # ------------------------------------------------------------------
    @admin.display(description="Jenis laporan")
    def report_type_detail(self, obj):
        return format_html(
            "<strong>{}</strong><br><small>{}</small>",
            REPORT_TYPE_LABELS.get(obj.report_type, obj.report_type),
            REPORT_TYPE_HELP.get(obj.report_type, ""),
        )

    @admin.display(description=FIELD_LABELS["client_id"])
    def client_id_label(self, obj):
        return obj.client_id

    @admin.display(description=FIELD_LABELS["ai_key"])
    def ai_key_label(self, obj):
        return "-" if obj.ai_key is None else obj.ai_key

    @admin.display(description=FIELD_LABELS["confidence"])
    def confidence_detail(self, obj):
        return confidence_label(obj.confidence)

    @admin.display(description=FIELD_LABELS["model_version"])
    def model_version_label(self, obj):
        return obj.model_version or "-"

    @admin.display(description=FIELD_LABELS["allow_training"], boolean=True)
    def training_detail(self, obj):
        return obj.allow_training

    @admin.display(description=FIELD_LABELS["latitude"])
    def latitude_label(self, obj):
        return "-" if obj.latitude is None else obj.latitude

    @admin.display(description=FIELD_LABELS["longitude"])
    def longitude_label(self, obj):
        return "-" if obj.longitude is None else obj.longitude

    @admin.display(description=FIELD_LABELS["coordinate_approximate"], boolean=True)
    def approximate_label(self, obj):
        return obj.coordinate_approximate

    @admin.display(description=FIELD_LABELS["client_created_at"])
    def taken_at_label(self, obj):
        return obj.client_created_at or "-"

    @admin.display(description=FIELD_LABELS["updated_at"])
    def updated_label(self, obj):
        return obj.updated_at

    def lookup_allowed(self, lookup, value, request=None):
        # Filter kustom di atas memakai nama parameter lama (contoh
        # `review__decision__exact`) agar tautan yang sudah ada tetap berlaku.
        custom = {
            f.parameter_name
            for f in self.list_filter
            if isinstance(f, type) and issubclass(f, admin.SimpleListFilter)
        }
        if lookup in custom:
            return True
        return super().lookup_allowed(lookup, value, request)

    def get_form(self, request, obj=None, change=False, **kwargs):
        form = super().get_form(request, obj, change=change, **kwargs)
        for name, field in form.base_fields.items():
            if name in FIELD_LABELS:
                field.label = FIELD_LABELS[name]
            if name in FIELD_HELP:
                field.help_text = FIELD_HELP[name]
        return form

    @admin.display(description="Pratinjau foto")
    def image_preview(self, obj):
        if not obj.image:
            return "Tidak ada foto."
        return format_html(
            '<a href="{0}" target="_blank" rel="noopener">'
            '<img src="{0}" alt="Foto laporan" style="max-width:480px;max-height:480px;'
            'border-radius:8px;"></a>',
            obj.image.url,
        )

    @admin.display(description="Koordinat")
    def coordinates_link(self, obj):
        if obj.latitude is None or obj.longitude is None:
            return "Tidak ada koordinat."
        # format_html meng-escape argumen menjadi teks, jadi angka diformat lebih dulu.
        lat = f"{obj.latitude:.5f}"
        lng = f"{obj.longitude:.5f}"
        return format_html(
            '{}, {} · <a href="https://www.openstreetmap.org/?mlat={}&amp;mlon={}#map=14/{}/{}" '
            'target="_blank" rel="noopener">buka di peta</a>',
            lat, lng, lat, lng, lat, lng,
        )

    # ------------------------------------------------------------------
    # Penyimpanan form detail
    # ------------------------------------------------------------------
    def has_add_permission(self, request):
        # Laporan hanya berasal dari aplikasi mobile.
        return False

    def save_formset(self, request, form, formset, change):
        if formset.model is not ReportReview:
            return super().save_formset(request, form, formset, change)

        before = {}
        for inline_form in formset.forms:
            instance = inline_form.instance
            if instance.pk:
                before[instance.pk] = ReportReview.objects.filter(pk=instance.pk).values_list(
                    "decision", flat=True
                ).first()

        instances = formset.save(commit=False)
        for review in instances:
            if before.get(review.pk) != review.decision:
                review.set_decision(review.decision, user=request.user, save=False)
            review.save()
            review.sync_map_point()
        formset.save_m2m()
        return None

    def save_related(self, request, form, formsets, change):
        super().save_related(request, form, formsets, change)
        review_for(form.instance).sync_map_point()

    # ------------------------------------------------------------------
    # Aksi massal
    # ------------------------------------------------------------------
    def _apply_decision(self, request, queryset, decision, done_text):
        on_map = 0
        for report in queryset.select_related("species"):
            review = review_for(report)
            review.set_decision(decision, user=request.user)
            on_map += int(review.is_on_map)
        self.message_user(
            request,
            f"{queryset.count()} laporan {done_text}. {on_map} titik tampil di peta.",
            messages.SUCCESS,
        )

    @admin.action(description="Terima laporan terpilih")
    def accept_reports(self, request, queryset):
        self._apply_decision(request, queryset, Decision.ACCEPTED, "diterima")
        skipped = sum(1 for r in queryset if not review_for(r).map_eligible)
        if skipped:
            self.message_user(
                request,
                f"{skipped} laporan diterima tetapi tidak tampil di peta karena tidak "
                "memiliki spesies atau koordinat.",
                messages.WARNING,
            )

    @admin.action(description="Tolak laporan terpilih")
    def reject_reports(self, request, queryset):
        self._apply_decision(request, queryset, Decision.REJECTED, "ditolak")

    @admin.action(description="Kembalikan ke status menunggu tinjauan")
    def reset_reports(self, request, queryset):
        self._apply_decision(request, queryset, Decision.PENDING, "dikembalikan ke antrean")

    def _set_visibility(self, request, queryset, visible):
        for report in queryset:
            review = review_for(report)
            review.show_on_map = visible
            review.save(update_fields=["show_on_map", "updated_at"])
            review.sync_map_point()
        state = "ditampilkan" if visible else "disembunyikan"
        self.message_user(request, f"Titik {queryset.count()} laporan {state}.", messages.SUCCESS)

    @admin.action(description="Tampilkan di peta distribusi")
    def show_on_map(self, request, queryset):
        self._set_visibility(request, queryset, True)

    @admin.action(description="Sembunyikan dari peta distribusi")
    def hide_from_map(self, request, queryset):
        self._set_visibility(request, queryset, False)

    @admin.action(description="Unduh foto untuk dataset (.zip, hanya yang diizinkan pengguna)")
    def download_training_images(self, request, queryset):
        allowed = queryset.filter(allow_training=True)
        skipped = queryset.count() - allowed.count()
        if skipped:
            self.message_user(
                request,
                f"{skipped} foto dilewati karena pengguna tidak mengizinkan pemakaian "
                "untuk pelatihan model.",
                messages.WARNING,
            )
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            for report in allowed.select_related("species"):
                if not report.image:
                    continue
                label = (
                    report.species.scientific_name.replace(" ", "_")
                    if report.species_id
                    else f"unknown_ai{report.ai_key if report.ai_key is not None else 'x'}"
                )
                _, ext = os.path.splitext(report.image.name)
                try:
                    with report.image.open("rb") as handle:
                        archive.writestr(f"{label}/{report.client_id}{ext}", handle.read())
                except OSError:
                    continue
        response = HttpResponse(buffer.getvalue(), content_type="application/zip")
        response["Content-Disposition"] = "attachment; filename=mobile_report_images.zip"
        return response
