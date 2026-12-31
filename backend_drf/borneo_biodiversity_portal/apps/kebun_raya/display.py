"""Potongan tampilan yang dipakai panel Kebun Raya dan admin portal."""

from django.utils import timezone
from django.utils.formats import date_format
from django.utils.html import format_html
from django.utils.html import format_html_join

from borneo_biodiversity_portal.apps.mobile_review.labels import REPORT_TYPE_HELP
from borneo_biodiversity_portal.apps.mobile_review.labels import confidence_label
from borneo_biodiversity_portal.apps.mobile_review.labels import report_type_label
from borneo_biodiversity_portal.apps.mobile_review.models import ReportReview

from .models import GardenAssessment

Verdict = GardenAssessment.Verdict
MapRec = GardenAssessment.MapRecommendation
Decision = ReportReview.Decision

GREEN = "#15803d"
RED = "#b91c1c"
AMBER = "#b45309"
GREY = "#6b7280"

VERDICT_COLORS = {
    Verdict.PENDING: AMBER,
    Verdict.ACCEPTED: GREEN,
    Verdict.REJECTED: RED,
}
MAP_COLORS = {
    MapRec.UNDECIDED: GREY,
    MapRec.RECOMMEND: GREEN,
    MapRec.NOT_RECOMMEND: RED,
}
DECISION_COLORS = {
    Decision.PENDING: AMBER,
    Decision.ACCEPTED: GREEN,
    Decision.REJECTED: RED,
}


def datetime_text(value):
    """Tanggal dan jam lokal, contoh 02/12/2026 08:49."""
    if not value:
        return "-"
    return date_format(timezone.localtime(value), "d/m/Y H:i")


def badge(text, color):
    return format_html('<span style="color:{};font-weight:600;">{}</span>', color, text)


def thumbnail(report, size=56):
    if not report.image:
        return "-"
    return format_html(
        '<img src="{}" alt="" loading="lazy" style="width:{}px;height:{}px;'
        'object-fit:cover;border-radius:6px;">',
        report.image.url,
        size,
        size,
    )


def image_preview(report):
    if not report.image:
        return "Tidak ada foto."
    return format_html(
        '<a href="{0}" target="_blank" rel="noopener">'
        '<img src="{0}" alt="Foto laporan" style="max-width:480px;max-height:480px;'
        'border-radius:8px;"></a>',
        report.image.url,
    )


def report_type_detail(report):
    return format_html(
        "<strong>{}</strong><br><small>{}</small>",
        report_type_label(report.report_type),
        REPORT_TYPE_HELP.get(report.report_type, ""),
    )


def coordinates_link(report):
    if report.latitude is None or report.longitude is None:
        return "Tidak ada koordinat."
    lat = f"{report.latitude:.5f}"
    lng = f"{report.longitude:.5f}"
    note = " (dibulatkan oleh pengguna)" if report.coordinate_approximate else ""
    return format_html(
        '{}, {}{} · <a href="https://www.openstreetmap.org/?mlat={}&amp;mlon={}#map=14/{}/{}" '
        'target="_blank" rel="noopener">buka di peta</a>',
        lat,
        lng,
        note,
        lat,
        lng,
        lat,
        lng,
    )


def reporter_detail(report):
    submitter = getattr(report, "submitter", None)
    if submitter is None:
        return "Tidak ada data pelapor."
    rows = [
        ("Nama", submitter.name or "-"),
        ("Email", submitter.email or "-"),
        ("Telepon", submitter.phone or "-"),
    ]
    return format_html_join(format_html("<br>"), "{}: {}", rows)


def reporter_name(report):
    submitter = getattr(report, "submitter", None)
    return (submitter.name if submitter else "") or "-"


def candidate_text(report, ai_species_name=None):
    """Spesies laporan, atau tebakan model AI bila spesies belum diisi."""
    if report.species_id:
        return format_html("<em>{}</em>", report.species.scientific_name)
    if ai_species_name:
        return format_html("<em>{}</em> <small>(tebakan AI)</small>", ai_species_name)
    if report.ai_key is not None:
        return format_html("<small>Kelas AI #{}</small>", report.ai_key)
    return "-"


def confidence_text(report):
    return confidence_label(report.confidence)


def portal_review(report):
    return getattr(report, "review", None)


def portal_status(report):
    """Keputusan akhir admin portal, untuk dipantau Kebun Raya."""
    review = portal_review(report)
    if review is None or review.decision == Decision.PENDING:
        return badge("Menunggu admin portal", AMBER)
    label = (
        "Diterima admin portal"
        if review.decision == Decision.ACCEPTED
        else "Ditolak admin portal"
    )
    text = badge(label, DECISION_COLORS[review.decision])
    if review.is_on_map:
        return format_html("{}<br><small>Tampil di peta</small>", text)
    return text


def verdict_badge(assessment):
    if assessment is None:
        return badge("Belum ada kebun raya", GREY)
    return badge(assessment.get_verdict_display(), VERDICT_COLORS[assessment.verdict])


def map_badge(assessment):
    if assessment is None:
        return "-"
    return badge(
        assessment.get_map_recommendation_display(),
        MAP_COLORS[assessment.map_recommendation],
    )
