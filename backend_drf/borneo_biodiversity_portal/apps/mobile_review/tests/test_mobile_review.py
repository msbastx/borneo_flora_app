import io
import zipfile

import pytest
from django.contrib.auth import get_user_model
from django.contrib.gis.geos import MultiPolygon
from django.contrib.gis.geos import Polygon
from django.core.files.uploadedfile import SimpleUploadedFile
from django.urls import reverse
from PIL import Image
from rest_framework.test import APIClient

from borneo_biodiversity_portal.apps.api.models import MobileReport
from borneo_biodiversity_portal.apps.gis.models import Kabupaten
from borneo_biodiversity_portal.apps.gis.models import Observation
from borneo_biodiversity_portal.apps.gis.models import Provinsi
from borneo_biodiversity_portal.apps.mobile_review.models import ReportReview
from borneo_biodiversity_portal.apps.mobile_review.models import ReportSubmitter
from borneo_biodiversity_portal.apps.repository.models import Class
from borneo_biodiversity_portal.apps.repository.models import Family
from borneo_biodiversity_portal.apps.repository.models import Genus
from borneo_biodiversity_portal.apps.repository.models import Kingdom
from borneo_biodiversity_portal.apps.repository.models import Order
from borneo_biodiversity_portal.apps.repository.models import PhylumDivision
from borneo_biodiversity_portal.apps.repository.models import Species

Decision = ReportReview.Decision
CHANGELIST = "admin:api_mobilereport_changelist"


@pytest.fixture(autouse=True)
def _local_cache(settings):
    settings.CACHES = {"default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"}}
    from django.core.cache import cache

    cache.clear()


@pytest.fixture
def api():
    return APIClient()


@pytest.fixture
def staff(db):
    user = get_user_model().objects.create_user(
        email="kurator@example.com", password="x", is_staff=True, is_superuser=True,
    )
    return user


@pytest.fixture
def staff_client(client, staff):  # noqa: D401
    client.force_login(staff)
    return client


def _png(name="flora.png"):
    buffer = io.BytesIO()
    Image.new("RGB", (4, 4), "green").save(buffer, format="PNG")
    return SimpleUploadedFile(name, buffer.getvalue(), content_type="image/png")


@pytest.fixture
def flora(db):
    kingdom = Kingdom.objects.create(name="Plantae")
    phylum = PhylumDivision.objects.create(
        name="Tracheophyta", kingdom=kingdom, type=PhylumDivision.RANK_TYPE.DIVISION,
    )
    cls = Class.objects.create(name="Magnoliopsida", phylum_division=phylum)
    order = Order.objects.create(name="Malvales", class_field=cls)
    family = Family.objects.create(name="Dipterocarpaceae", order=order)
    genus = Genus.objects.create(name="Shorea", family=family)
    endemic = Species.objects.create(
        scientific_name="Shorea macrophylla", common_name="Tengkawang",
        description="Pohon.", genus=genus, type="Endemic", iucn="VU",
        ai_key=10, is_verified=True,
    )
    native = Species.objects.create(
        scientific_name="Shorea leprosula", common_name="Meranti",
        description="Pohon.", genus=genus, type="Native", iucn="LC",
        ai_key=11, is_verified=True,
    )
    prov = Provinsi.objects.create(name="Kalimantan Timur")
    poly = Polygon(((116, -2), (118, -2), (118, 0), (116, 0), (116, -2)), srid=4326)
    Kabupaten.objects.create(name="Kutai", provinsi=prov, geometry=MultiPolygon(poly, srid=4326))
    return {"endemic": endemic, "native": native}


def _send(api, name, data):
    return api.post(reverse(f"mobile_review:{name}"), data, format="multipart")


def _finding(flora, client_id="find-1", **extra):
    data = {
        "client_id": client_id,
        "image": _png(),
        "ai_key": flora["endemic"].ai_key,
        "latitude": "-1.2654",
        "longitude": "116.8312",
        "confidence": "0.95",
        "reporter_name": "Siti  Aminah",
        "reporter_email": "Siti@Example.com",
    }
    data.update(extra)
    return {k: v for k, v in data.items() if v is not None}


# ------------------------------------------------------------------ endpoint
class TestReporterEndpoints:
    def test_finding_saves_report_coordinates_and_reporter(self, api, flora):
        response = _send(api, "findings", _finding(flora))
        assert response.status_code == 201, response.json()
        report = MobileReport.objects.get(client_id="find-1")
        assert report.report_type == MobileReport.ReportType.ENDEMIC_FINDING
        assert (report.latitude, report.longitude) == (-1.2654, 116.8312)
        assert report.submitter.name == "Siti Aminah"
        assert report.submitter.email == "siti@example.com"
        assert report.review.decision == Decision.PENDING
        assert Observation.objects.count() == 0  # belum tampil sebelum ditinjau

    def test_finding_without_coordinates_is_rejected(self, api, flora):
        response = _send(api, "findings", _finding(flora, latitude=None, longitude=None))
        assert response.status_code == 400
        assert not MobileReport.objects.exists()

    def test_unknown_image_with_consent(self, api, db):
        response = _send(api, "unknown-images", {
            "client_id": "unk-1", "image": _png(), "ai_key": "3", "confidence": "0.2",
            "allow_training": "true", "reporter_name": "Budi",
        })
        assert response.status_code == 201, response.json()
        report = MobileReport.objects.get(client_id="unk-1")
        assert report.allow_training is True
        assert report.submitter.name == "Budi"
        assert report.submitter.email == ""

    def test_sighting_for_non_endemic_species(self, api, flora):
        response = _send(api, "sightings", {
            "client_id": "sig-1", "image": _png(), "ai_key": flora["native"].ai_key,
            "allow_training": "true", "reporter_email": "a@b.co",
        })
        assert response.status_code == 201, response.json()
        report = MobileReport.objects.get(client_id="sig-1")
        assert report.species == flora["native"]
        assert report.submitter.email == "a@b.co"

    def test_invalid_email_rejected_before_saving(self, api, flora):
        response = _send(api, "findings", _finding(flora, reporter_email="bukan-email"))
        assert response.status_code == 400
        assert "reporter_email" in response.json()["error"]
        assert not MobileReport.objects.exists()

    def test_name_too_long_rejected(self, api, flora):
        response = _send(api, "findings", _finding(flora, reporter_name="x" * 121))
        assert response.status_code == 400
        assert not MobileReport.objects.exists()

    def test_retry_is_idempotent_and_keeps_first_reporter(self, api, flora):
        assert _send(api, "findings", _finding(flora)).status_code == 201
        retry = _send(api, "findings", _finding(flora, reporter_name="Orang Lain"))
        assert retry.status_code == 200
        assert retry.json()["duplicate"] is True
        assert MobileReport.objects.count() == 1
        assert ReportSubmitter.objects.get().name == "Siti Aminah"

    def test_anonymous_report_has_no_submitter_row(self, api, flora):
        data = _finding(flora, reporter_name=None, reporter_email=None)
        assert _send(api, "findings", data).status_code == 201
        assert not ReportSubmitter.objects.exists()
        assert ReportReview.objects.count() == 1

    def test_parent_validation_still_applies(self, api, flora):
        response = _send(api, "findings", _finding(flora, client_id="bad id!"))
        assert response.status_code == 400

    def test_old_endpoints_untouched(self, api, flora):
        data = _finding(flora, client_id="old-1")
        response = api.post(reverse("api:findings"), data, format="multipart")
        assert response.status_code == 201
        report = MobileReport.objects.get(client_id="old-1")
        assert not ReportSubmitter.objects.filter(report=report).exists()
        assert report.review.decision == Decision.PENDING

    def test_schema_documents_new_endpoints(self, api, db):
        schema = api.get(reverse("api:schema")).content.decode()
        for path in ("/api/v1/reports/findings/", "/api/v1/reports/unknown-images/",
                     "/api/v1/reports/sightings/", "reporter_email"):
            assert path in schema


# ------------------------------------------------------------------ peta
def _report(flora, client_id="find-1", api=None):
    _send(api or APIClient(), "findings", _finding(flora, client_id=client_id))
    return MobileReport.objects.get(client_id=client_id)


def _public_points(client, species):
    response = client.get(reverse("gis:api-observations"), {"species": species.pk})
    return response.json()


class TestMapSync:
    def test_accept_creates_point_on_public_map(self, flora, staff, client):
        report = _report(flora)
        review = report.review
        review.set_decision(Decision.ACCEPTED, user=staff)
        review.refresh_from_db()
        obs = review.observation
        assert obs is not None
        assert obs.species == flora["endemic"]
        assert (obs.point.y, obs.point.x) == (-1.2654, 116.8312)
        assert obs.is_verified is True
        assert obs.kabupaten.name == "Kutai"
        assert review.reviewed_by == staff and review.reviewed_at is not None

        points = _public_points(client, flora["endemic"])
        assert len(points) == 1 and points[0]["lat"] == pytest.approx(-1.2654)
        species_ids = [s["id"] for s in client.get(reverse("gis:api-species")).json()]
        assert flora["endemic"].pk in species_ids

    def test_hide_and_show_toggle(self, flora, staff, client):
        review = _report(flora).review
        review.set_decision(Decision.ACCEPTED, user=staff)
        review.show_on_map = False
        review.save()
        review.sync_map_point()
        assert Observation.objects.count() == 0
        assert ReportReview.objects.get().decision == Decision.ACCEPTED
        review.show_on_map = True
        review.save()
        review.sync_map_point()
        assert Observation.objects.count() == 1
        assert len(_public_points(client, flora["endemic"])) == 1

    def test_reject_removes_point(self, flora, staff):
        review = _report(flora).review
        review.set_decision(Decision.ACCEPTED, user=staff)
        assert Observation.objects.count() == 1
        review.set_decision(Decision.REJECTED, user=staff)
        assert Observation.objects.count() == 0
        review.refresh_from_db()
        assert review.observation is None

    def test_accepting_twice_does_not_duplicate_point(self, flora, staff):
        review = _report(flora).review
        review.set_decision(Decision.ACCEPTED, user=staff)
        review.set_decision(Decision.ACCEPTED, user=staff)
        assert Observation.objects.count() == 1

    def test_unknown_without_species_is_not_mapped_until_species_set(self, api, flora, staff):
        _send(api, "unknown-images", {
            "client_id": "unk-2", "image": _png(), "latitude": "-1.1", "longitude": "117.0",
        })
        report = MobileReport.objects.get(client_id="unk-2")
        report.review.set_decision(Decision.ACCEPTED, user=staff)
        assert Observation.objects.count() == 0
        report.species = flora["native"]
        report.save()  # kurator memilih spesies di admin
        assert Observation.objects.get().species == flora["native"]

    def test_changing_species_moves_point_to_new_species(self, flora, staff):
        report = _report(flora)
        report.review.set_decision(Decision.ACCEPTED, user=staff)
        report.species = flora["native"]
        report.save()
        assert Observation.objects.get().species == flora["native"]

    def test_deleting_report_removes_review_and_its_map_point(self, flora, staff):
        from django.contrib.gis.geos import Point

        other = Observation.objects.create(
            species=flora["native"], point=Point(117, -1, srid=4326), date="2024-01-01",
        )
        report = _report(flora)
        report.review.set_decision(Decision.ACCEPTED, user=staff)
        assert Observation.objects.count() == 2
        report.delete()
        assert not ReportReview.objects.exists()
        assert list(Observation.objects.all()) == [other]  # observasi lain tetap ada

    def test_admin_bulk_delete_removes_map_points(self, flora, staff, staff_client):
        report = _report(flora)
        report.review.set_decision(Decision.ACCEPTED, user=staff)
        staff_client.post(
            reverse(CHANGELIST),
            {"action": "delete_selected", "_selected_action": [report.pk], "post": "yes"},
        )
        assert not MobileReport.objects.exists()
        assert Observation.objects.count() == 0


# ------------------------------------------------------------------ admin
class TestAdmin:
    def test_admin_pages_render(self, staff_client, flora):
        report = _report(flora)
        for url in (
            reverse("admin:index"),
            reverse(CHANGELIST),
            reverse(CHANGELIST) + "?review__decision__exact=PENDING",
            reverse("admin:api_mobilereport_change", args=[report.pk]),
            reverse("admin:repository_species_changelist"),
        ):
            response = staff_client.get(url)
            assert response.status_code == 200, url
        body = staff_client.get(reverse("admin:api_mobilereport_change", args=[report.pk])).content.decode()
        assert report.image.url in body
        assert "Siti Aminah" in body
        assert "openstreetmap.org" in body

    def test_bulk_accept_reject_and_visibility_actions(self, staff_client, flora):
        report = _report(flora)
        url = reverse(CHANGELIST)

        def act(name):
            staff_client.post(url, {"action": name, "_selected_action": [report.pk]}, follow=True)

        act("accept_reports")
        assert ReportReview.objects.get().decision == Decision.ACCEPTED
        assert Observation.objects.count() == 1
        act("hide_from_map")
        assert Observation.objects.count() == 0
        act("show_on_map")
        assert Observation.objects.count() == 1
        act("reject_reports")
        assert ReportReview.objects.get().decision == Decision.REJECTED
        assert Observation.objects.count() == 0
        act("reset_reports")
        review = ReportReview.objects.get()
        assert review.decision == Decision.PENDING and review.reviewed_by is None

    def test_change_form_inline_accept_publishes_point(self, staff_client, flora, staff):
        report = _report(flora)
        url = reverse("admin:api_mobilereport_change", args=[report.pk])
        data = {
            "species": report.species_id or "",
            "status": report.status,
            "location_review_status": report.location_review_status,
            "review-TOTAL_FORMS": "1",
            "review-INITIAL_FORMS": "1",
            "review-MIN_NUM_FORMS": "1",
            "review-MAX_NUM_FORMS": "1",
            "review-0-report": report.pk,
            "review-0-decision": "ACCEPTED",
            "review-0-show_on_map": "on",
            "review-0-note": "Foto jelas.",
            "submitter-TOTAL_FORMS": "1",
            "submitter-INITIAL_FORMS": "1",
            "submitter-MIN_NUM_FORMS": "0",
            "submitter-MAX_NUM_FORMS": "1",
            "submitter-0-report": report.pk,
            # Inline penilaian Kebun Raya (app kebun_raya).
            "garden_assessment-TOTAL_FORMS": "1",
            "garden_assessment-INITIAL_FORMS": "1",
            "garden_assessment-MIN_NUM_FORMS": "0",
            "garden_assessment-MAX_NUM_FORMS": "1",
            "garden_assessment-0-report": report.pk,
            "garden_assessment-0-garden": report.garden_assessment.garden_id or "",
        }
        response = staff_client.post(url, data)
        assert response.status_code == 302, response.content.decode()[:2000]
        review = ReportReview.objects.get()
        assert review.decision == Decision.ACCEPTED
        assert review.note == "Foto jelas."
        assert review.reviewed_by == staff
        assert Observation.objects.count() == 1

    def test_reports_cannot_be_added_manually(self, staff_client, db):
        assert staff_client.get(reverse("admin:api_mobilereport_add")).status_code == 403

    def test_training_zip_only_contains_consented_images(self, api, staff_client, db):
        _send(api, "unknown-images", {"client_id": "u1", "image": _png(), "allow_training": "true"})
        _send(api, "unknown-images", {"client_id": "u2", "image": _png(), "allow_training": "false"})
        ids = list(MobileReport.objects.values_list("pk", flat=True))
        response = staff_client.post(
            reverse(CHANGELIST), {"action": "download_training_images", "_selected_action": ids},
        )
        assert response["Content-Type"] == "application/zip"
        names = zipfile.ZipFile(io.BytesIO(response.content)).namelist()
        assert len(names) == 1 and names[0].endswith("u1.png")


def test_backfill_migration_function_creates_missing_reviews(flora):
    from django.apps import apps as global_apps

    from borneo_biodiversity_portal.apps.mobile_review.migrations import (
        __name__ as _pkg,  # noqa: F401
    )
    import importlib

    module = importlib.import_module(
        "borneo_biodiversity_portal.apps.mobile_review.migrations.0001_initial"
    )
    report = _report(flora)
    ReportReview.objects.filter(report=report).delete()
    module.create_reviews_for_existing_reports(global_apps, None)
    assert ReportReview.objects.get(report=report).decision == Decision.PENDING


# ------------------------------------------------------------------ assign_model_ai_keys
def test_assign_model_ai_keys_fills_only_empty_keys(flora, tmp_path):
    from django.core.management import call_command

    from borneo_biodiversity_portal.apps.repository.models import Genus

    genus = Genus.objects.get(name="Shorea")
    plain = Species.objects.create(
        scientific_name="Agathis borneensis Warburg", common_name="Kauri",
        description="-", genus=genus,
    )
    flora["native"].ai_key = None
    flora["native"].save()
    labels = tmp_path / "class_names.txt"
    labels.write_text(
        "Agathis borneensis Warburg\n"          # 0: cocok persis
        "Shorea leprosula Miq.\n"               # 1: cocok lewat binomial
        "Tidak Ada Di Katalog\n"                # 2: tidak ditemukan
        "Shorea macrophylla Dipterocarpaceae\n",  # 3: sudah memakai ai_key=10 -> dilewati
        encoding="utf-8",
    )

    out = io.StringIO()
    call_command("assign_model_ai_keys", "--file", str(labels), stdout=out)
    plain.refresh_from_db()
    assert plain.ai_key is None  # uji coba tidak menyimpan
    assert "Akan diisi" in out.getvalue()

    call_command("assign_model_ai_keys", "--file", str(labels), "--apply", stdout=io.StringIO())
    plain.refresh_from_db()
    flora["native"].refresh_from_db()
    flora["endemic"].refresh_from_db()
    assert plain.ai_key == 0
    assert flora["native"].ai_key == 1
    assert flora["endemic"].ai_key == 10  # tidak ditimpa

    # dijalankan ulang: tidak ada perubahan
    out = io.StringIO()
    call_command("assign_model_ai_keys", "--file", str(labels), "--apply", stdout=out)
    assert "Disimpan: 0" in out.getvalue()


def test_assign_model_ai_keys_default_file_matches_75_classes(db):
    from django.core.management import call_command

    out = io.StringIO()
    call_command("assign_model_ai_keys", stdout=out)
    assert "total kelas: 75" in out.getvalue()


# ------------------------------------------------------------------ nomor telepon
class TestReporterPhone:
    def test_phone_is_normalized_and_saved(self, api, flora):
        data = _finding(flora, client_id="tel-1", reporter_phone="+62 812-3456-7890")
        assert _send(api, "findings", data).status_code == 201
        assert ReportSubmitter.objects.get().phone == "+6281234567890"

    @pytest.mark.parametrize("phone", ["12345", "0812abc456", "+" + "1" * 16])
    def test_invalid_phone_rejected(self, api, flora, phone):
        response = _send(api, "findings", _finding(flora, client_id="tel-2", reporter_phone=phone))
        assert response.status_code == 400
        assert "reporter_phone" in response.json()["error"]
        assert not MobileReport.objects.exists()

    def test_phone_only_reporter_is_saved(self, api, flora):
        data = _finding(flora, client_id="tel-3", reporter_name=None, reporter_email=None,
                        reporter_phone="081234567890")
        assert _send(api, "findings", data).status_code == 201
        assert ReportSubmitter.objects.get().phone == "081234567890"

    def test_phone_shown_in_admin(self, api, flora, staff_client):
        _send(api, "findings", _finding(flora, client_id="tel-4", reporter_phone="081234567890"))
        body = staff_client.get(reverse(CHANGELIST)).content.decode()
        assert "081234567890" in body


# ------------------------------------------------------------------ data uji blackbox
def test_hapus_laporan_uji_only_removes_test_reports(flora, staff, api):
    from django.core.management import call_command

    by_client = _report(flora, client_id="bbt-run1-001", api=api)
    by_reporter = _report(flora, client_id="real-looking-id", api=api)
    by_reporter.submitter.name = "[BBT] Blackbox Test"
    by_reporter.submitter.save()
    real = _report(flora, client_id="find-real", api=api)

    # Laporan uji yang sudah diterima punya titik peta, titik itu ikut hilang.
    by_client.review.set_decision(Decision.ACCEPTED, user=staff)
    assert Observation.objects.count() == 1
    storage = by_client.image.storage
    test_files = [by_client.image.name, by_reporter.image.name]
    assert all(storage.exists(name) for name in test_files)

    out = io.StringIO()
    call_command("hapus_laporan_uji", stdout=out)
    assert "2 laporan uji ditemukan" in out.getvalue()
    assert MobileReport.objects.count() == 3  # uji coba tidak menghapus

    out = io.StringIO()
    call_command("hapus_laporan_uji", "--apply", stdout=out)
    assert "2 laporan uji dihapus, 2 berkas foto dihapus" in out.getvalue()
    assert list(MobileReport.objects.values_list("client_id", flat=True)) == [real.client_id]
    assert Observation.objects.count() == 0
    assert not any(storage.exists(name) for name in test_files)
    assert storage.exists(real.image.name)


def test_hapus_laporan_uji_rejects_short_prefix(db):
    from django.core.management import call_command

    err = io.StringIO()
    call_command("hapus_laporan_uji", "--client-prefix", "b", "--apply", stderr=err)
    assert "terlalu pendek" in err.getvalue()
