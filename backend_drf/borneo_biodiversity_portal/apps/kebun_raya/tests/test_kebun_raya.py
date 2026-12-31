import pytest
from django.contrib.auth import get_user_model
from django.urls import reverse

from borneo_biodiversity_portal.apps.api.models import MobileReport
from borneo_biodiversity_portal.apps.gis.models import Observation
from borneo_biodiversity_portal.apps.kebun_raya.models import BotanicalGarden
from borneo_biodiversity_portal.apps.kebun_raya.models import GardenAssessment
from borneo_biodiversity_portal.apps.kebun_raya.models import GardenStaff
from borneo_biodiversity_portal.apps.kebun_raya.models import resolve_garden
from borneo_biodiversity_portal.apps.mobile_review.models import ReportReview
from borneo_biodiversity_portal.apps.mobile_review.tests.test_mobile_review import (
    _local_cache,
)  # noqa: F401
from borneo_biodiversity_portal.apps.mobile_review.tests.test_mobile_review import _png
from borneo_biodiversity_portal.apps.mobile_review.tests.test_mobile_review import api  # noqa: F401
from borneo_biodiversity_portal.apps.mobile_review.tests.test_mobile_review import flora  # noqa: F401

Verdict = GardenAssessment.Verdict
MapRec = GardenAssessment.MapRecommendation
Method = GardenAssessment.AssignmentMethod
Decision = ReportReview.Decision

PANEL_LIST = "kebun_raya:kebun_raya_gardenassessment_changelist"
PANEL_CHANGE = "kebun_raya:kebun_raya_gardenassessment_change"
PORTAL_LIST = "admin:api_mobilereport_changelist"

# Titik di Balikpapan kota, sekitar 15 km dari pusat Kebun Raya Balikpapan.
BPN = ("-1.2719931", "116.875778")
# Samarinda, sekitar 78 km dari Balikpapan.
SMD = ("-0.5", "117.15")


@pytest.fixture
def balikpapan(db):
    # Dibuat oleh migrasi data 0002.
    return BotanicalGarden.objects.get(slug="balikpapan")


@pytest.fixture
def samarinda(db):
    return BotanicalGarden.objects.create(
        name="Kebun Raya Samarinda",
        slug="samarinda",
        center_latitude=-0.45,
        center_longitude=117.15,
        radius_km=30,
    )


def _user(email, **extra):
    return get_user_model().objects.create_user(
        email=email, password="rahasia-123", **extra
    )


@pytest.fixture
def kr_staff(balikpapan):
    user = _user("staf.krb@example.com")
    GardenStaff.objects.create(garden=balikpapan, user=user)
    return user


@pytest.fixture
def superuser(db):
    return _user("admin@example.com", is_staff=True, is_superuser=True)


def _send(api, name, **data):
    payload = {"image": _png(), **data}
    response = api.post(reverse(f"mobile_review:{name}"), payload, format="multipart")
    assert response.status_code == 201, response.json()
    return MobileReport.objects.get(client_id=data["client_id"])


def _unknown(api, client_id="unk-1", coords=BPN):
    data = {
        "client_id": client_id,
        "ai_key": "11",
        "confidence": "0.46",
        "allow_training": "true",
    }
    if coords:
        data.update(latitude=coords[0], longitude=coords[1])
    return _send(api, "unknown-images", **data)


# ------------------------------------------------------------------ penugasan
class TestAssignment:
    def test_seeded_balikpapan_is_default(self, balikpapan):
        assert balikpapan.is_default
        assert round(balikpapan.center_latitude, 3) == -1.136

    def test_report_inside_radius_goes_to_garden_by_location(self, api, balikpapan):
        report = _unknown(api)
        assessment = report.garden_assessment
        assert assessment.garden == balikpapan
        assert assessment.assignment_method == Method.LOCATION
        assert 14 < assessment.distance_km < 17
        assert assessment.verdict == Verdict.PENDING

    def test_report_without_coordinates_goes_to_default(self, api, balikpapan):
        report = _unknown(api, coords=None)
        assert report.garden_assessment.garden == balikpapan
        assert report.garden_assessment.assignment_method == Method.DEFAULT

    def test_nearest_covering_garden_wins(self, api, balikpapan, samarinda):
        report = _unknown(api, coords=SMD)
        assert report.garden_assessment.garden == samarinda
        assert report.garden_assessment.assignment_method == Method.LOCATION

    def test_outside_every_area_falls_back_to_default(self, balikpapan, samarinda):
        garden, method, _ = resolve_garden(3.5, 125.0)
        assert garden == balikpapan
        assert method == Method.DEFAULT

    def test_no_garden_at_all_leaves_report_unassigned(self, api, balikpapan):
        balikpapan.delete()
        report = _unknown(api)
        assert report.garden_assessment.garden is None
        assert report.garden_assessment.assignment_method == Method.UNASSIGNED

    def test_only_one_default_garden_allowed(self, balikpapan):
        from django.db import IntegrityError
        from django.db import transaction

        with pytest.raises(IntegrityError), transaction.atomic():
            BotanicalGarden.objects.create(
                name="KR Lain",
                slug="lain",
                center_latitude=0,
                center_longitude=110,
                is_default=True,
            )


# ------------------------------------------------------------------ akses panel
class TestPanelAccess:
    def test_garden_staff_can_log_in_without_is_staff(self, client, kr_staff):
        response = client.post(
            reverse("kebun_raya:login"),
            {"username": kr_staff.email, "password": "rahasia-123"},
        )
        assert response.status_code == 302
        assert response["Location"] == reverse("kebun_raya:index")
        assert client.get(reverse("kebun_raya:index")).status_code == 200

    def test_non_member_cannot_log_in(self, client, db):
        user = _user("biasa@example.com")
        response = client.post(
            reverse("kebun_raya:login"),
            {"username": user.email, "password": "rahasia-123"},
        )
        assert response.status_code == 200
        assert "belum terdaftar sebagai staf kebun raya" in response.content.decode()

    def test_portal_staff_without_membership_cannot_open_panel(self, client, db):
        client.force_login(_user("staf.portal@example.com", is_staff=True))
        response = client.get(reverse("kebun_raya:index"))
        assert response.status_code == 302
        assert reverse("kebun_raya:login") in response["Location"]

    def test_inactive_membership_blocks_panel(self, client, kr_staff):
        GardenStaff.objects.filter(user=kr_staff).update(is_active=False)
        client.force_login(kr_staff)
        assert client.get(reverse("kebun_raya:index")).status_code == 302

    def test_garden_staff_cannot_open_portal_admin(self, client, kr_staff):
        client.force_login(kr_staff)
        response = client.get(reverse("admin:index"))
        assert response.status_code == 302

    def test_staff_only_sees_own_garden(self, client, api, kr_staff, samarinda):
        own = _unknown(api, "own")
        other = _unknown(api, "other", coords=SMD)
        client.force_login(kr_staff)
        listing = client.get(reverse(PANEL_LIST))
        assert [a.pk for a in listing.context["cl"].result_list] == [own.pk]
        response = client.get(reverse(PANEL_CHANGE, args=[other.pk]))
        assert response.status_code == 302  # tidak ditemukan, kembali ke index
        assert client.get(reverse(PANEL_CHANGE, args=[own.pk])).status_code == 200


# ------------------------------------------------------------------ penilaian KR
def _post_assessment(client, report, **fields):
    data = {
        "verdict": Verdict.PENDING,
        "map_recommendation": MapRec.UNDECIDED,
        "suggested_species": "",
        "suggested_report_type": "",
        "note": "",
        **fields,
    }
    return client.post(reverse(PANEL_CHANGE, args=[report.pk]), data)


class TestGardenAssessment:
    def test_accept_with_map_recommendation(self, client, api, kr_staff, flora):
        report = _unknown(api)
        client.force_login(kr_staff)
        response = _post_assessment(
            client,
            report,
            verdict=Verdict.ACCEPTED,
            map_recommendation=MapRec.RECOMMEND,
            suggested_species=flora["native"].pk,
            suggested_report_type="GENERIC_SIGHTING",
            note="Foto jelas, daun khas Shorea leprosula.",
        )
        assert response.status_code == 302, response.content.decode()[:2000]
        assessment = GardenAssessment.objects.get(pk=report.pk)
        assert assessment.verdict == Verdict.ACCEPTED
        assert assessment.map_recommendation == MapRec.RECOMMEND
        assert assessment.suggested_species == flora["native"]
        assert assessment.assessed_by == kr_staff
        assert assessment.assessed_at is not None
        # Penilaian KR belum mengubah keputusan akhir maupun peta.
        assert ReportReview.objects.get(report=report).decision == Decision.PENDING
        assert Observation.objects.count() == 0

    def test_map_recommendation_needs_species(self, client, api, kr_staff, flora):
        report = _unknown(api)
        client.force_login(kr_staff)
        response = _post_assessment(
            client,
            report,
            verdict=Verdict.ACCEPTED,
            map_recommendation=MapRec.RECOMMEND,
        )
        assert response.status_code == 200
        assert "Pilih usulan spesies" in response.content.decode()

    def test_map_recommendation_needs_coordinates(self, client, api, kr_staff, flora):
        report = _unknown(api, coords=None)
        client.force_login(kr_staff)
        response = _post_assessment(
            client,
            report,
            verdict=Verdict.ACCEPTED,
            map_recommendation=MapRec.RECOMMEND,
            suggested_species=flora["native"].pk,
        )
        assert response.status_code == 200
        assert "tidak memiliki koordinat" in response.content.decode()

    def test_map_recommendation_needs_acceptance(self, client, api, kr_staff, flora):
        report = _unknown(api)
        client.force_login(kr_staff)
        response = _post_assessment(
            client,
            report,
            map_recommendation=MapRec.RECOMMEND,
            suggested_species=flora["native"].pk,
        )
        assert response.status_code == 200
        assert "hanya untuk laporan yang diterima" in response.content.decode()

    def test_reject_never_recommends_map(self, client, api, kr_staff, flora):
        report = _unknown(api)
        client.force_login(kr_staff)
        response = _post_assessment(
            client,
            report,
            verdict=Verdict.REJECTED,
            map_recommendation=MapRec.RECOMMEND,
            note="Bukan tumbuhan.",
        )
        assert response.status_code == 302
        assessment = GardenAssessment.objects.get(pk=report.pk)
        assert assessment.verdict == Verdict.REJECTED
        assert assessment.map_recommendation == MapRec.NOT_RECOMMEND

    def test_bulk_actions(self, client, api, kr_staff, flora):
        with_species = _send(
            api,
            "findings",
            client_id="end-1",
            ai_key=str(flora["endemic"].ai_key),
            latitude=BPN[0],
            longitude=BPN[1],
            confidence="0.99",
        )
        without_species = _unknown(api, "unk-2")
        client.force_login(kr_staff)
        ids = [with_species.pk, without_species.pk]
        client.post(
            reverse(PANEL_LIST), {"action": "accept_reports", "_selected_action": ids}
        )
        assert set(GardenAssessment.objects.values_list("verdict", flat=True)) == {
            Verdict.ACCEPTED
        }
        response = client.post(
            reverse(PANEL_LIST),
            {"action": "recommend_for_map", "_selected_action": ids},
            follow=True,
        )
        assert (
            GardenAssessment.objects.get(pk=with_species.pk).map_recommendation
            == MapRec.RECOMMEND
        )
        assert (
            GardenAssessment.objects.get(pk=without_species.pk).map_recommendation
            == MapRec.UNDECIDED
        )
        assert "Dilewati" in response.content.decode()

    def test_dashboard_counts(self, client, api, kr_staff):
        _unknown(api, "a")
        report = _unknown(api, "b")
        GardenAssessment.objects.get(pk=report.pk).set_verdict(
            Verdict.ACCEPTED, user=kr_staff
        )
        client.force_login(kr_staff)
        response = client.get(reverse("kebun_raya:index"))
        stats = response.context["kr_stats"]
        assert stats["total"] == 2
        assert stats["pending"] == 1
        assert stats["accepted"] == 1
        assert stats["waiting_admin"] == 1
        assert "Laporan terbaru yang perlu dinilai" in response.content.decode()


# ------------------------------------------------------------------ admin portal
class TestPortalAdmin:
    def test_apply_recommendation_sets_final_decision_and_map(
        self, client, api, superuser, kr_staff, flora
    ):
        report = _unknown(api)
        assessment = GardenAssessment.objects.get(pk=report.pk)
        assessment.suggested_species = flora["native"]
        assessment.suggested_report_type = "GENERIC_SIGHTING"
        assessment.map_recommendation = MapRec.RECOMMEND
        assessment.save()
        assessment.set_verdict(Verdict.ACCEPTED, user=kr_staff)

        pending = _unknown(api, "still-pending")
        client.force_login(superuser)
        response = client.post(
            reverse(PORTAL_LIST),
            {
                "action": "apply_garden_recommendation",
                "_selected_action": [report.pk, pending.pk],
            },
            follow=True,
        )
        report.refresh_from_db()
        review = ReportReview.objects.get(report=report)
        assert report.species == flora["native"]
        assert report.report_type == "GENERIC_SIGHTING"
        assert review.decision == Decision.ACCEPTED
        assert review.reviewed_by == superuser
        assert review.is_on_map
        assert Observation.objects.filter(species=flora["native"]).count() == 1
        assert ReportReview.objects.get(report=pending).decision == Decision.PENDING
        assert "belum dinilai Kebun Raya" in response.content.decode()

    def test_apply_rejection_hides_from_map(self, client, api, superuser, kr_staff):
        report = _unknown(api)
        GardenAssessment.objects.get(pk=report.pk).set_verdict(
            Verdict.REJECTED, user=kr_staff
        )
        client.force_login(superuser)
        client.post(
            reverse(PORTAL_LIST),
            {"action": "apply_garden_recommendation", "_selected_action": [report.pk]},
        )
        review = ReportReview.objects.get(report=report)
        assert review.decision == Decision.REJECTED
        assert review.show_on_map is False
        assert Observation.objects.count() == 0

    def test_portal_changelist_shows_garden_columns_and_simple_labels(
        self, client, api, superuser, balikpapan, flora
    ):
        _send(api, "sightings", client_id="sig-1", ai_key="11", confidence="0.9")
        client.force_login(superuser)
        page = client.get(reverse(PORTAL_LIST)).content.decode()
        assert "Kebun Raya Balikpapan" in page
        assert "Penilaian KR" in page
        assert "Flora generik" in page
        assert "Generic sighting" not in page

    def test_workflow_filter_waiting_for_admin(self, client, api, superuser, kr_staff):
        assessed = _unknown(api, "assessed")
        _unknown(api, "fresh")
        GardenAssessment.objects.get(pk=assessed.pk).set_verdict(
            Verdict.ACCEPTED, user=kr_staff
        )
        client.force_login(superuser)
        response = client.get(reverse(PORTAL_LIST), {"tahap": "menunggu_admin"})
        assert [r.pk for r in response.context["cl"].result_list] == [assessed.pk]

    def test_portal_change_page_and_manual_reassign(
        self, client, api, superuser, balikpapan, samarinda
    ):
        report = _unknown(api)
        client.force_login(superuser)
        url = reverse("admin:api_mobilereport_change", args=[report.pk])
        page = client.get(url)
        assert page.status_code == 200
        body = page.content.decode()
        assert "Penilaian Kebun Raya" in body
        assert "Nomor kelas model AI" in body
        assert "Tingkat keyakinan model AI" in body

        assessment = GardenAssessment.objects.get(pk=report.pk)
        assessment.assign_manually(samarinda)
        assessment.refresh_from_db()
        assert assessment.garden == samarinda
        assert assessment.assignment_method == Method.MANUAL

        client.post(
            reverse(PORTAL_LIST),
            {"action": "reassign_garden_by_location", "_selected_action": [report.pk]},
        )
        assessment.refresh_from_db()
        assert assessment.garden == balikpapan
        assert assessment.assignment_method == Method.LOCATION

    def test_garden_admin_pages(self, client, superuser, kr_staff, balikpapan):
        client.force_login(superuser)
        assert (
            client.get(
                reverse("admin:kebun_raya_botanicalgarden_changelist")
            ).status_code
            == 200
        )
        response = client.get(
            reverse("admin:kebun_raya_botanicalgarden_change", args=[balikpapan.pk])
        )
        assert response.status_code == 200
        assert kr_staff.email in response.content.decode()

    def test_superuser_can_open_panel_and_see_all(
        self, client, api, superuser, samarinda
    ):
        _unknown(api, "a")
        _unknown(api, "b", coords=SMD)
        client.force_login(superuser)
        response = client.get(reverse(PANEL_LIST))
        assert response.status_code == 200
        assert response.context["cl"].result_count == 2
        dashboard = client.get(reverse("kebun_raya:index"))
        assert len(dashboard.context["kr_garden_rows"]) == 2
