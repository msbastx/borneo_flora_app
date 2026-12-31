"""Halaman di panel Kebun Raya (`kebun_raya_site`).

Staf hanya melihat laporan milik kebun raya tempatnya terdaftar. Data laporan
dari aplikasi tidak bisa diubah di sini. Yang diisi staf hanya penilaian:
diterima/ditolak, rekomendasi peta, usulan spesies, usulan jenis laporan, dan
catatan untuk admin portal.
"""

from django import forms
from django.contrib import admin
from django.contrib import messages
from django.db.models import OuterRef
from django.db.models import Q
from django.db.models import Subquery
from django.utils import timezone
from unfold.admin import ModelAdmin as UnfoldModelAdmin

from borneo_biodiversity_portal.apps.mobile_review.labels import REPORT_TYPE_LABELS
from borneo_biodiversity_portal.apps.mobile_review.models import ReportReview
from borneo_biodiversity_portal.apps.repository.models import Species

from . import display
from .models import GardenAssessment
from .models import gardens_for
from .sites import can_use_panel
from .sites import kebun_raya_site

Verdict = GardenAssessment.Verdict
MapRec = GardenAssessment.MapRecommendation
Decision = ReportReview.Decision

PLANTAE = Q(
    genus__family__order__class_field__phylum_division__kingdom__name__iexact="Plantae"
)


# ----------------------------------------------------------------------
# Filter daftar
# ----------------------------------------------------------------------
class GardenFilter(admin.SimpleListFilter):
    title = "kebun raya"
    parameter_name = "kebun"

    def lookups(self, request, model_admin):
        return [(g.slug, g.name) for g in gardens_for(request.user)]

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(garden__slug=self.value())
        return queryset


class WorkflowFilter(admin.SimpleListFilter):
    title = "tahap"
    parameter_name = "tahap"

    def lookups(self, request, model_admin):
        return [
            ("perlu_dinilai", "Perlu dinilai Kebun Raya"),
            ("menunggu_admin", "Sudah dinilai, menunggu admin portal"),
            ("selesai", "Sudah diputuskan admin portal"),
        ]

    def queryset(self, request, queryset):
        pending_admin = Q(report__review__isnull=True) | Q(
            report__review__decision=Decision.PENDING
        )
        if self.value() == "perlu_dinilai":
            return queryset.filter(verdict=Verdict.PENDING)
        if self.value() == "menunggu_admin":
            return queryset.exclude(verdict=Verdict.PENDING).filter(pending_admin)
        if self.value() == "selesai":
            return queryset.exclude(pending_admin)
        return queryset


class ReportTypeFilter(admin.SimpleListFilter):
    title = "jenis laporan"
    parameter_name = "jenis"

    def lookups(self, request, model_admin):
        return list(REPORT_TYPE_LABELS.items())

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(report__report_type=self.value())
        return queryset


class PortalDecisionFilter(admin.SimpleListFilter):
    title = "keputusan admin portal"
    parameter_name = "admin_portal"

    def lookups(self, request, model_admin):
        return [
            ("PENDING", "Menunggu admin portal"),
            ("ACCEPTED", "Diterima admin portal"),
            ("REJECTED", "Ditolak admin portal"),
            ("ON_MAP", "Tampil di peta"),
        ]

    def queryset(self, request, queryset):
        value = self.value()
        if value == "PENDING":
            return queryset.filter(
                Q(report__review__isnull=True)
                | Q(report__review__decision=Decision.PENDING),
            )
        if value in (Decision.ACCEPTED, Decision.REJECTED):
            return queryset.filter(report__review__decision=value)
        if value == "ON_MAP":
            return queryset.filter(report__review__observation__isnull=False)
        return queryset


# ----------------------------------------------------------------------
# Form penilaian
# ----------------------------------------------------------------------
def _species_label(obj):
    if obj.common_name:
        return f"{obj.scientific_name} ({obj.common_name})"
    return obj.scientific_name


class AssessmentForm(forms.ModelForm):
    class Meta:
        model = GardenAssessment
        fields = (
            "verdict",
            "map_recommendation",
            "suggested_species",
            "suggested_report_type",
            "note",
        )

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        field = self.fields.get("suggested_species")
        if field is not None:
            field.queryset = Species.objects.filter(PLANTAE).order_by("scientific_name")
            field.label_from_instance = _species_label

    def clean(self):
        data = super().clean()
        verdict = data.get("verdict")
        recommendation = data.get("map_recommendation")
        if verdict == Verdict.REJECTED:
            # Laporan yang ditolak tidak pernah disarankan masuk peta.
            data["map_recommendation"] = MapRec.NOT_RECOMMEND
            return data
        if recommendation == MapRec.RECOMMEND:
            if verdict != Verdict.ACCEPTED:
                self.add_error(
                    "map_recommendation",
                    "Saran masuk peta hanya untuk laporan yang diterima Kebun Raya.",
                )
            report = self.instance.report
            if report.latitude is None or report.longitude is None:
                self.add_error(
                    "map_recommendation",
                    "Laporan ini tidak memiliki koordinat, jadi tidak bisa masuk peta.",
                )
            if data.get("suggested_species") is None and report.species_id is None:
                self.add_error(
                    "suggested_species",
                    "Pilih usulan spesies agar laporan bisa ditampilkan di peta.",
                )
        return data


# ----------------------------------------------------------------------
# Dasar hak akses panel
# ----------------------------------------------------------------------
class GardenPanelModelAdmin(UnfoldModelAdmin):
    """Hak akses panel ditentukan oleh keanggotaan staf, bukan izin Django."""

    def has_module_permission(self, request):
        return can_use_panel(request.user)

    def has_view_permission(self, request, obj=None):
        return can_use_panel(request.user)

    def has_change_permission(self, request, obj=None):
        return can_use_panel(request.user)

    def has_add_permission(self, request):
        return False

    def has_delete_permission(self, request, obj=None):
        return False


@admin.register(GardenAssessment, site=kebun_raya_site)
class IncomingReportAdmin(GardenPanelModelAdmin):
    form = AssessmentForm
    list_display = (
        "report_no",
        "photo",
        "report_type_col",
        "candidate",
        "confidence_col",
        "location_col",
        "verdict_col",
        "map_col",
        "portal_col",
        "received_col",
    )
    list_display_links = ("report_no", "photo")
    list_filter = (
        WorkflowFilter,
        GardenFilter,
        "verdict",
        "map_recommendation",
        ReportTypeFilter,
        PortalDecisionFilter,
    )
    search_fields = (
        "report__client_id",
        "report__species__scientific_name",
        "report__species__common_name",
        "suggested_species__scientific_name",
        "report__submitter__name",
        "note",
    )
    date_hierarchy = "report__received_at"
    list_per_page = 25
    list_select_related = (
        "report",
        "report__species",
        "report__review",
        "report__submitter",
        "garden",
        "suggested_species",
    )
    readonly_fields = (
        "photo_large",
        "report_type_detail",
        "candidate_detail",
        "confidence_detail",
        "model_version_detail",
        "training_detail",
        "taken_at",
        "received_detail",
        "coordinates",
        "reporter",
        "garden_detail",
        "assessed_detail",
        "portal_detail",
    )
    fieldsets = (
        ("Foto laporan", {"fields": ("photo_large",)}),
        (
            "Data dari aplikasi mobile",
            {
                "fields": (
                    "report_type_detail",
                    "candidate_detail",
                    "confidence_detail",
                    "model_version_detail",
                    "training_detail",
                    "taken_at",
                    "received_detail",
                    "coordinates",
                    "reporter",
                ),
                "description": "Data ini dikirim aplikasi dan tidak dapat diubah.",
            },
        ),
        (
            "Penilaian Kebun Raya",
            {
                "fields": (
                    "verdict",
                    "map_recommendation",
                    "suggested_species",
                    "suggested_report_type",
                    "note",
                ),
                "description": (
                    "Penilaian ini diteruskan ke admin portal sebagai rekomendasi. "
                    "Titik peta baru dibuat setelah admin portal menerima laporan."
                ),
            },
        ),
        ("Status di admin portal", {"fields": ("portal_detail",)}),
        (
            "Penugasan",
            {"classes": ("collapse",), "fields": ("garden_detail", "assessed_detail")},
        ),
    )
    actions = (
        "accept_reports",
        "reject_reports",
        "reset_reports",
        "recommend_for_map",
        "not_for_map",
    )

    # ------------------------------------------------------------------
    # Data
    # ------------------------------------------------------------------
    def get_queryset(self, request):
        ai_species = Species.objects.filter(ai_key=OuterRef("report__ai_key")).values(
            "scientific_name",
        )[:1]
        queryset = (
            super().get_queryset(request).annotate(ai_species_name=Subquery(ai_species))
        )
        if request.user.is_superuser:
            return queryset
        return queryset.filter(garden__in=gardens_for(request.user))

    # ------------------------------------------------------------------
    # Kolom daftar
    # ------------------------------------------------------------------
    @admin.display(description="No.", ordering="report_id")
    def report_no(self, obj):
        return f"#{obj.report_id}"

    @admin.display(description="Foto")
    def photo(self, obj):
        return display.thumbnail(obj.report)

    @admin.display(description="Jenis laporan", ordering="report__report_type")
    def report_type_col(self, obj):
        return REPORT_TYPE_LABELS.get(obj.report.report_type, obj.report.report_type)

    @admin.display(description="Spesies / tebakan AI")
    def candidate(self, obj):
        return display.candidate_text(obj.report, getattr(obj, "ai_species_name", None))

    @admin.display(description="Keyakinan AI", ordering="report__confidence")
    def confidence_col(self, obj):
        return display.confidence_text(obj.report)

    @admin.display(description="Lokasi")
    def location_col(self, obj):
        if not obj.has_coordinates:
            return "Tanpa koordinat"
        if obj.distance_km is None:
            return "Ada koordinat"
        return f"{obj.distance_km:.1f} km dari KR"

    @admin.display(description="Penilaian KR", ordering="verdict")
    def verdict_col(self, obj):
        return display.verdict_badge(obj)

    @admin.display(description="Rekomendasi peta", ordering="map_recommendation")
    def map_col(self, obj):
        return display.map_badge(obj)

    @admin.display(description="Admin portal")
    def portal_col(self, obj):
        return display.portal_status(obj.report)

    @admin.display(description="Diterima", ordering="report__received_at")
    def received_col(self, obj):
        return obj.report.received_at

    # ------------------------------------------------------------------
    # Kolom detail
    # ------------------------------------------------------------------
    @admin.display(description="Foto")
    def photo_large(self, obj):
        return display.image_preview(obj.report)

    @admin.display(description="Jenis laporan")
    def report_type_detail(self, obj):
        return display.report_type_detail(obj.report)

    @admin.display(description="Spesies / tebakan AI")
    def candidate_detail(self, obj):
        report = obj.report
        ai_name = None
        if report.ai_key is not None:
            ai_name = (
                Species.objects.filter(ai_key=report.ai_key)
                .values_list(
                    "scientific_name",
                    flat=True,
                )
                .first()
            )
        if report.species_id is None and ai_name is None:
            if report.ai_key is None:
                return "-"
            return display.format_html(
                "Kelas AI #{} belum terhubung ke spesies di katalog.",
                report.ai_key,
            )
        text = display.candidate_text(report, ai_name)
        if report.ai_key is None:
            return text
        return display.format_html(
            "{}<br><small>Nomor kelas model AI: {}</small>", text, report.ai_key
        )

    @admin.display(description="Keyakinan model AI")
    def confidence_detail(self, obj):
        return display.confidence_text(obj.report)

    @admin.display(description="Versi model AI")
    def model_version_detail(self, obj):
        return obj.report.model_version or "-"

    @admin.display(description="Boleh dipakai melatih AI", boolean=True)
    def training_detail(self, obj):
        return obj.report.allow_training

    @admin.display(description="Waktu foto diambil")
    def taken_at(self, obj):
        return display.datetime_text(obj.report.client_created_at)

    @admin.display(description="Diterima server")
    def received_detail(self, obj):
        return display.datetime_text(obj.report.received_at)

    @admin.display(description="Koordinat")
    def coordinates(self, obj):
        return display.coordinates_link(obj.report)

    @admin.display(description="Pelapor")
    def reporter(self, obj):
        return display.reporter_detail(obj.report)

    @admin.display(description="Kebun raya")
    def garden_detail(self, obj):
        garden = obj.garden.name if obj.garden else "Belum ada"
        distance = f" · {obj.distance_km:.1f} km" if obj.distance_km is not None else ""
        return f"{garden} ({obj.get_assignment_method_display()}){distance}"

    @admin.display(description="Dinilai oleh")
    def assessed_detail(self, obj):
        if obj.assessed_by is None:
            return "-"
        return f"{obj.assessed_by} · {display.datetime_text(obj.assessed_at)}"

    @admin.display(description="Keputusan admin portal")
    def portal_detail(self, obj):
        review = display.portal_review(obj.report)
        status = display.portal_status(obj.report)
        if review is None or not review.note:
            return status
        return display.format_html(
            "{}<br><small>Catatan admin: {}</small>", status, review.note
        )

    # ------------------------------------------------------------------
    # Simpan
    # ------------------------------------------------------------------
    def save_model(self, request, obj, form, change):
        if "verdict" in form.changed_data:
            obj.set_verdict(obj.verdict, user=request.user, save=False)
        elif form.changed_data and obj.is_assessed:
            obj.assessed_by = request.user
        super().save_model(request, obj, form, change)

    # ------------------------------------------------------------------
    # Aksi massal
    # ------------------------------------------------------------------
    def _set_verdict(self, request, queryset, verdict, done):
        count = 0
        for assessment in queryset.select_related("report"):
            assessment.set_verdict(verdict, user=request.user)
            count += 1
        self.message_user(request, f"{count} laporan {done}.", messages.SUCCESS)

    @admin.action(description="Terima laporan terpilih")
    def accept_reports(self, request, queryset):
        self._set_verdict(request, queryset, Verdict.ACCEPTED, "diterima Kebun Raya")

    @admin.action(description="Tolak laporan terpilih")
    def reject_reports(self, request, queryset):
        self._set_verdict(request, queryset, Verdict.REJECTED, "ditolak Kebun Raya")

    @admin.action(description="Kembalikan ke 'menunggu penilaian'")
    def reset_reports(self, request, queryset):
        self._set_verdict(request, queryset, Verdict.PENDING, "dikembalikan ke antrean")

    @admin.action(description="Sarankan masuk peta")
    def recommend_for_map(self, request, queryset):
        done, skipped = 0, []
        for assessment in queryset.select_related(
            "report", "report__species", "suggested_species"
        ):
            problems = assessment.map_problems()
            if assessment.verdict != Verdict.ACCEPTED:
                problems.insert(0, "belum diterima Kebun Raya")
            if problems:
                skipped.append(f"#{assessment.report_id}: {', '.join(problems)}")
                continue
            assessment.map_recommendation = MapRec.RECOMMEND
            assessment.save(update_fields=["map_recommendation", "updated_at"])
            done += 1
        if done:
            self.message_user(
                request, f"{done} laporan disarankan masuk peta.", messages.SUCCESS
            )
        if skipped:
            self.message_user(
                request,
                "Dilewati: " + "; ".join(skipped) + ".",
                messages.WARNING,
            )

    @admin.action(description="Jangan masukkan ke peta")
    def not_for_map(self, request, queryset):
        count = queryset.update(
            map_recommendation=MapRec.NOT_RECOMMEND,
            updated_at=timezone.now(),
        )
        self.message_user(
            request, f"{count} laporan ditandai tidak masuk peta.", messages.SUCCESS
        )
