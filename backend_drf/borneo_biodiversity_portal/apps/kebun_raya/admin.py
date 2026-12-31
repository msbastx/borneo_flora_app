"""Bagian Kebun Raya di admin portal.

- Admin portal mengelola daftar kebun raya dan akun stafnya.
- Daftar laporan mobile di admin portal mendapat kolom, filter, dan aksi
  penilaian Kebun Raya. Kelas admin dari `mobile_review` tidak diubah, tetapi
  diwarisi lalu didaftarkan ulang, sama seperti cara `mobile_review` mewarisi
  admin milik app `api`.

Halaman panel Kebun Raya sendiri ada di `panel_admin.py`.
"""

from django.contrib import admin
from django.contrib import messages
from django.db.models import Count
from django.db.models import Q
from django.utils.html import format_html
from unfold.admin import ModelAdmin as UnfoldModelAdmin
from unfold.admin import StackedInline
from unfold.admin import TabularInline

from borneo_biodiversity_portal.apps.api.models import MobileReport
from borneo_biodiversity_portal.apps.mobile_review.admin import MobileReportReviewAdmin
from borneo_biodiversity_portal.apps.mobile_review.models import ReportReview
from borneo_biodiversity_portal.apps.mobile_review.models import review_for

from . import display
from . import panel_admin  # noqa: F401  (mendaftarkan halaman panel Kebun Raya)
from .models import BotanicalGarden
from .models import GardenAssessment
from .models import GardenStaff
from .models import assessment_for

Verdict = GardenAssessment.Verdict
MapRec = GardenAssessment.MapRecommendation
Decision = ReportReview.Decision


# ----------------------------------------------------------------------
# Daftar kebun raya dan staf
# ----------------------------------------------------------------------
class GardenStaffInline(TabularInline):
    model = GardenStaff
    extra = 0
    fields = ("user", "is_active", "created_at")
    readonly_fields = ("created_at",)
    autocomplete_fields = ("user",)
    verbose_name = "Staf (akun yang boleh masuk panel)"
    verbose_name_plural = "Staf (akun yang boleh masuk panel)"


@admin.register(BotanicalGarden)
class BotanicalGardenAdmin(UnfoldModelAdmin):
    list_display = (
        "name",
        "radius_km",
        "is_default",
        "is_active",
        "staff_count",
        "pending_count",
        "report_count",
    )
    list_filter = ("is_active", "is_default")
    search_fields = ("name", "slug", "address")
    prepopulated_fields = {"slug": ("name",)}
    inlines = (GardenStaffInline,)
    fieldsets = (
        (None, {"fields": ("name", "slug", "address", "is_active", "is_default")}),
        (
            "Wilayah kerja",
            {
                "fields": ("center_latitude", "center_longitude", "radius_km"),
                "description": (
                    "Laporan dengan koordinat di dalam lingkaran ini otomatis masuk ke "
                    "kebun raya ini. Bila beberapa wilayah tumpang tindih, kebun raya "
                    "terdekat yang dipilih."
                ),
            },
        ),
    )

    def get_queryset(self, request):
        return (
            super()
            .get_queryset(request)
            .annotate(
                _staff=Count("staff", filter=Q(staff__is_active=True), distinct=True),
                _reports=Count("assessments", distinct=True),
                _pending=Count(
                    "assessments",
                    filter=Q(assessments__verdict=Verdict.PENDING),
                    distinct=True,
                ),
            )
        )

    @admin.display(description="Staf aktif", ordering="_staff")
    def staff_count(self, obj):
        return obj._staff

    @admin.display(description="Laporan", ordering="_reports")
    def report_count(self, obj):
        return obj._reports

    @admin.display(description="Belum dinilai", ordering="_pending")
    def pending_count(self, obj):
        return obj._pending


# ----------------------------------------------------------------------
# Penilaian Kebun Raya di daftar laporan mobile admin portal
# ----------------------------------------------------------------------
class GardenAssessmentPortalInline(StackedInline):
    model = GardenAssessment
    fk_name = "report"
    can_delete = False
    extra = 0
    max_num = 1
    verbose_name = "Penilaian Kebun Raya"
    verbose_name_plural = "Penilaian Kebun Raya"
    fields = (
        "garden",
        "assignment_info",
        "verdict_info",
        "map_info",
        "suggestion_info",
        "note_info",
        "assessed_info",
    )
    readonly_fields = (
        "assignment_info",
        "verdict_info",
        "map_info",
        "suggestion_info",
        "note_info",
        "assessed_info",
    )

    def has_add_permission(self, request, obj=None):
        return False

    @admin.display(description="Cara penugasan")
    def assignment_info(self, obj):
        distance = f" · {obj.distance_km:.1f} km" if obj.distance_km is not None else ""
        return f"{obj.get_assignment_method_display()}{distance}"

    @admin.display(description="Penilaian Kebun Raya")
    def verdict_info(self, obj):
        return display.verdict_badge(obj)

    @admin.display(description="Rekomendasi peta")
    def map_info(self, obj):
        return display.map_badge(obj)

    @admin.display(description="Usulan perubahan")
    def suggestion_info(self, obj):
        return _suggestion_text(obj)

    @admin.display(description="Catatan Kebun Raya")
    def note_info(self, obj):
        return obj.note or "-"

    @admin.display(description="Dinilai oleh")
    def assessed_info(self, obj):
        if obj.assessed_by is None:
            return "-"
        return f"{obj.assessed_by} · {display.datetime_text(obj.assessed_at)}"


def _suggestion_text(assessment):
    parts = []
    report = assessment.report
    if (
        assessment.suggested_species_id
        and assessment.suggested_species_id != report.species_id
    ):
        parts.append(
            format_html(
                "Spesies → <em>{}</em>", assessment.suggested_species.scientific_name
            ),
        )
    if (
        assessment.suggested_report_type
        and assessment.suggested_report_type != report.report_type
    ):
        parts.append(
            f"Jenis laporan → {assessment.get_suggested_report_type_display()}"
        )
    if not parts:
        return "Tidak ada"
    return format_html("<br>".join(["{}"] * len(parts)), *parts)


class GardenListFilter(admin.SimpleListFilter):
    title = "kebun raya"
    parameter_name = "kebun"

    def lookups(self, request, model_admin):
        return [(g.slug, g.name) for g in BotanicalGarden.objects.all()] + [
            ("_none", "Belum ada kebun raya"),
        ]

    def queryset(self, request, queryset):
        if self.value() == "_none":
            return queryset.filter(
                Q(garden_assessment__isnull=True)
                | Q(garden_assessment__garden__isnull=True),
            )
        if self.value():
            return queryset.filter(garden_assessment__garden__slug=self.value())
        return queryset


class GardenVerdictFilter(admin.SimpleListFilter):
    title = "penilaian Kebun Raya"
    parameter_name = "penilaian_kr"

    def lookups(self, request, model_admin):
        return list(Verdict.choices)

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(garden_assessment__verdict=self.value())
        return queryset


class GardenMapFilter(admin.SimpleListFilter):
    title = "rekomendasi peta Kebun Raya"
    parameter_name = "rekomendasi_peta"

    def lookups(self, request, model_admin):
        return list(MapRec.choices)

    def queryset(self, request, queryset):
        if self.value():
            return queryset.filter(garden_assessment__map_recommendation=self.value())
        return queryset


class WorkflowFilter(admin.SimpleListFilter):
    title = "tahap"
    parameter_name = "tahap"

    def lookups(self, request, model_admin):
        return [
            ("menunggu_kr", "Menunggu penilaian Kebun Raya"),
            ("menunggu_admin", "Sudah dinilai KR, menunggu keputusan admin"),
            ("selesai", "Sudah diputuskan admin portal"),
        ]

    def queryset(self, request, queryset):
        admin_pending = Q(review__isnull=True) | Q(review__decision=Decision.PENDING)
        if self.value() == "menunggu_kr":
            return queryset.filter(garden_assessment__verdict=Verdict.PENDING).filter(
                admin_pending
            )
        if self.value() == "menunggu_admin":
            return queryset.filter(
                garden_assessment__verdict__in=[Verdict.ACCEPTED, Verdict.REJECTED],
            ).filter(admin_pending)
        if self.value() == "selesai":
            return queryset.exclude(admin_pending)
        return queryset


admin.site.unregister(MobileReport)


@admin.register(MobileReport)
class PortalMobileReportAdmin(MobileReportReviewAdmin):
    inlines = (GardenAssessmentPortalInline, *MobileReportReviewAdmin.inlines)
    list_display = (
        *MobileReportReviewAdmin.list_display[:4],
        "garden_label",
        "garden_verdict",
        *MobileReportReviewAdmin.list_display[4:],
    )
    list_filter = (
        WorkflowFilter,
        GardenListFilter,
        GardenVerdictFilter,
        GardenMapFilter,
        *MobileReportReviewAdmin.list_filter,
    )
    search_fields = (*MobileReportReviewAdmin.search_fields, "garden_assessment__note")
    list_select_related = (
        *MobileReportReviewAdmin.list_select_related,
        "garden_assessment",
        "garden_assessment__garden",
        "garden_assessment__suggested_species",
    )
    actions = (
        "apply_garden_recommendation",
        *MobileReportReviewAdmin.actions,
        "reassign_garden_by_location",
    )

    @admin.display(description="Kebun raya", ordering="garden_assessment__garden__name")
    def garden_label(self, obj):
        assessment = getattr(obj, "garden_assessment", None)
        if assessment is None or assessment.garden is None:
            return "-"
        return assessment.garden.name

    @admin.display(description="Penilaian KR", ordering="garden_assessment__verdict")
    def garden_verdict(self, obj):
        assessment = getattr(obj, "garden_assessment", None)
        if assessment is None:
            return display.verdict_badge(None)
        text = display.verdict_badge(assessment)
        extras = []
        if assessment.map_recommendation == MapRec.RECOMMEND:
            extras.append("sarankan masuk peta")
        if assessment.suggested_species_id or assessment.suggested_report_type:
            extras.append("ada usulan perubahan")
        if assessment.note:
            extras.append("ada catatan")
        if not extras:
            return text
        return format_html("{}<br><small>{}</small>", text, ", ".join(extras))

    # ------------------------------------------------------------------
    # Simpan perubahan kebun raya (pindah manual)
    # ------------------------------------------------------------------
    def save_formset(self, request, form, formset, change):
        if formset.model is not GardenAssessment:
            return super().save_formset(request, form, formset, change)
        for inline_form in formset.forms:
            if "garden" in inline_form.changed_data:
                assessment = inline_form.instance
                assessment.assign_manually(
                    inline_form.cleaned_data.get("garden"), save=False
                )
        formset.save()
        return None

    # ------------------------------------------------------------------
    # Aksi
    # ------------------------------------------------------------------
    @admin.action(description="Terapkan rekomendasi Kebun Raya (keputusan akhir)")
    def apply_garden_recommendation(self, request, queryset):
        applied, skipped, on_map = 0, [], 0
        reports = queryset.select_related(
            "species",
            "garden_assessment",
            "garden_assessment__suggested_species",
        )
        for report in reports:
            assessment = getattr(report, "garden_assessment", None)
            if assessment is None or not assessment.is_assessed:
                skipped.append(f"#{report.pk}")
                continue

            fields = []
            if (
                assessment.suggested_species_id
                and assessment.suggested_species_id != report.species_id
            ):
                report.species = assessment.suggested_species
                fields.append("species")
            if (
                assessment.suggested_report_type
                and assessment.suggested_report_type != report.report_type
            ):
                report.report_type = assessment.suggested_report_type
                fields.append("report_type")
            if fields:
                # Memicu sinyal mobile_review agar titik peta ikut diperbarui.
                report.save(update_fields=[*fields, "updated_at"])

            review = review_for(report)
            if assessment.map_recommendation == MapRec.RECOMMEND:
                review.show_on_map = True
            elif assessment.map_recommendation == MapRec.NOT_RECOMMEND:
                review.show_on_map = False
            review.save(update_fields=["show_on_map", "updated_at"])
            decision = (
                Decision.ACCEPTED
                if assessment.verdict == Verdict.ACCEPTED
                else Decision.REJECTED
            )
            review.report = report
            review.set_decision(decision, user=request.user)
            applied += 1
            on_map += int(review.is_on_map)

        if applied:
            self.message_user(
                request,
                f"Rekomendasi Kebun Raya diterapkan pada {applied} laporan. "
                f"{on_map} titik tampil di peta.",
                messages.SUCCESS,
            )
        if skipped:
            self.message_user(
                request,
                "Dilewati karena belum dinilai Kebun Raya: " + ", ".join(skipped) + ".",
                messages.WARNING,
            )

    @admin.action(description="Tentukan ulang kebun raya berdasarkan lokasi")
    def reassign_garden_by_location(self, request, queryset):
        moved = 0
        for report in queryset:
            assessment = assessment_for(report)
            before = assessment.garden_id
            assessment.report = report
            assessment.assign_by_location()
            moved += int(before != assessment.garden_id)
        self.message_user(
            request,
            f"{queryset.count()} laporan diperiksa, {moved} pindah kebun raya.",
            messages.SUCCESS,
        )
