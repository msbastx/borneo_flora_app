"""Ringkasan pemantauan di halaman depan panel Kebun Raya."""

from datetime import timedelta

from django.db.models import Count
from django.db.models import Q
from django.urls import reverse
from django.utils import timezone

from borneo_biodiversity_portal.apps.mobile_review.labels import REPORT_TYPE_LABELS
from borneo_biodiversity_portal.apps.mobile_review.labels import confidence_label
from borneo_biodiversity_portal.apps.mobile_review.models import ReportReview

from .models import GardenAssessment
from .models import gardens_for

Verdict = GardenAssessment.Verdict
MapRec = GardenAssessment.MapRecommendation
Decision = ReportReview.Decision

ADMIN_PENDING = Q(report__review__isnull=True) | Q(
    report__review__decision=Decision.PENDING
)


def _changelist(query=""):
    url = reverse("kebun_raya:kebun_raya_gardenassessment_changelist")
    return f"{url}?{query}" if query else url


def _stats(queryset, since):
    return queryset.aggregate(
        total=Count("pk"),
        last_week=Count("pk", filter=Q(report__received_at__gte=since)),
        pending=Count("pk", filter=Q(verdict=Verdict.PENDING)),
        accepted=Count("pk", filter=Q(verdict=Verdict.ACCEPTED)),
        rejected=Count("pk", filter=Q(verdict=Verdict.REJECTED)),
        recommended=Count("pk", filter=Q(map_recommendation=MapRec.RECOMMEND)),
        waiting_admin=Count("pk", filter=~Q(verdict=Verdict.PENDING) & ADMIN_PENDING),
        admin_accepted=Count(
            "pk", filter=Q(report__review__decision=Decision.ACCEPTED)
        ),
        admin_rejected=Count(
            "pk", filter=Q(report__review__decision=Decision.REJECTED)
        ),
        on_map=Count("pk", filter=Q(report__review__observation__isnull=False)),
    )


def dashboard_callback(request, context):
    gardens = list(gardens_for(request.user))
    selected = next((g for g in gardens if g.slug == request.GET.get("kebun")), None)
    scope = [selected] if selected else gardens
    queryset = GardenAssessment.objects.filter(garden__in=scope)
    since = timezone.now() - timedelta(days=7)
    stats = _stats(queryset, since)

    garden_query = f"kebun={selected.slug}&" if selected else ""
    cards = [
        (
            "Perlu dinilai",
            stats["pending"],
            "Belum dinilai Kebun Raya",
            "tahap=perlu_dinilai",
        ),
        (
            "Menunggu admin portal",
            stats["waiting_admin"],
            "Sudah dinilai, belum diputuskan admin",
            "tahap=menunggu_admin",
        ),
        (
            "Diterima Kebun Raya",
            stats["accepted"],
            "Penilaian: diterima",
            "verdict__exact=ACCEPTED",
        ),
        (
            "Ditolak Kebun Raya",
            stats["rejected"],
            "Penilaian: ditolak",
            "verdict__exact=REJECTED",
        ),
        (
            "Disarankan masuk peta",
            stats["recommended"],
            "Rekomendasi untuk admin portal",
            "map_recommendation__exact=RECOMMEND",
        ),
        (
            "Tampil di peta",
            stats["on_map"],
            "Sudah disetujui admin portal",
            "admin_portal=ON_MAP",
        ),
    ]
    cards = [
        {"title": t, "value": v, "hint": h, "href": _changelist(garden_query + q)}
        for t, v, h, q in cards
    ]

    by_type = dict(
        queryset.values_list("report__report_type").annotate(n=Count("pk")).order_by(),
    )
    type_rows = [
        {
            "label": label,
            "count": by_type.get(value, 0),
            "href": _changelist(f"{garden_query}jenis={value}"),
        }
        for value, label in REPORT_TYPE_LABELS.items()
    ]

    garden_rows = []
    if len(gardens) > 1 or request.user.is_superuser:
        for garden in gardens:
            row = _stats(GardenAssessment.objects.filter(garden=garden), since)
            garden_rows.append(
                {"garden": garden, "href": _changelist(f"kebun={garden.slug}"), **row}
            )

    latest = (
        queryset.filter(verdict=Verdict.PENDING)
        .select_related("report", "report__species", "garden")
        .order_by("-report__received_at")[:8]
    )
    latest_rows = [
        {
            "href": reverse(
                "kebun_raya:kebun_raya_gardenassessment_change",
                args=[item.report_id],
            ),
            "number": item.report_id,
            "image": item.report.image.url if item.report.image else "",
            "type": REPORT_TYPE_LABELS.get(
                item.report.report_type, item.report.report_type
            ),
            "species": item.report.species.scientific_name
            if item.report.species_id
            else "",
            "confidence": confidence_label(item.report.confidence),
            "received": item.report.received_at,
            "garden": item.garden.name if item.garden else "-",
        }
        for item in latest
    ]

    unassigned = 0
    if request.user.is_superuser:
        unassigned = GardenAssessment.objects.filter(garden__isnull=True).count()

    context.update(
        {
            "kr_gardens": gardens,
            "kr_selected": selected,
            "kr_stats": stats,
            "kr_cards": cards,
            "kr_type_rows": type_rows,
            "kr_garden_rows": garden_rows,
            "kr_latest": latest_rows,
            "kr_unassigned": unassigned,
            "kr_all_url": _changelist(garden_query.rstrip("&")),
            "kr_pending_url": _changelist(garden_query + "tahap=perlu_dinilai"),
        },
    )
    return context
