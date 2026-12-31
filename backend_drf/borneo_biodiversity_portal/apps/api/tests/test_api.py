import io

import pytest
from django.contrib.gis.geos import MultiPolygon
from django.contrib.gis.geos import Point
from django.contrib.gis.geos import Polygon
from django.core.files.base import ContentFile
from django.core.files.uploadedfile import SimpleUploadedFile
from django.core.management import call_command
from django.urls import reverse
from PIL import Image
from rest_framework.test import APIClient

from borneo_biodiversity_portal.apps.api import views
from borneo_biodiversity_portal.apps.api.models import MobileReport
from borneo_biodiversity_portal.apps.gis.models import ForestPolygon
from borneo_biodiversity_portal.apps.gis.models import Kabupaten
from borneo_biodiversity_portal.apps.gis.models import Observation
from borneo_biodiversity_portal.apps.gis.models import Provinsi
from borneo_biodiversity_portal.apps.gis.models import SubRegion
from borneo_biodiversity_portal.apps.repository.models import Class
from borneo_biodiversity_portal.apps.repository.models import Family
from borneo_biodiversity_portal.apps.repository.models import Genus
from borneo_biodiversity_portal.apps.repository.models import Kingdom
from borneo_biodiversity_portal.apps.repository.models import Order
from borneo_biodiversity_portal.apps.repository.models import PhylumDivision
from borneo_biodiversity_portal.apps.repository.models import PopulationEstimate
from borneo_biodiversity_portal.apps.repository.models import Species


@pytest.fixture(autouse=True)
def _local_cache(settings):
    """Cache lokal agar tes tidak menyentuh Redis (dan tidak saling bocor)."""
    settings.CACHES = {
        "default": {"BACKEND": "django.core.cache.backends.locmem.LocMemCache"},
    }


@pytest.fixture
def api():
    return APIClient()


def _genus(kingdom_name, phylum_name, class_name, genus_name, phylum_type):
    kingdom, _ = Kingdom.objects.get_or_create(name=kingdom_name)
    phylum, _ = PhylumDivision.objects.get_or_create(
        name=phylum_name,
        kingdom=kingdom,
        defaults={"type": phylum_type},
    )
    cls, _ = Class.objects.get_or_create(name=class_name, phylum_division=phylum)
    order, _ = Order.objects.get_or_create(name=f"Ord{genus_name}", class_field=cls)
    family, _ = Family.objects.get_or_create(name=f"Fam{genus_name}", order=order)
    return Genus.objects.create(name=genus_name, family=family)


@pytest.fixture
def world(db):
    """Dua spesies hewan, satu tumbuhan, satu kabupaten, observasi, dan hutan."""
    pongo = _genus(
        "Animalia",
        "Chordata",
        "Mammalia",
        "Pongo",
        PhylumDivision.RANK_TYPE.PHYLUM,
    )
    aves = _genus(
        "Animalia",
        "Chordata",
        "Aves",
        "Buceros",
        PhylumDivision.RANK_TYPE.PHYLUM,
    )
    plant = _genus(
        "Plantae",
        "Tracheophyta",
        "Magnoliopsida",
        "Acalypha",
        PhylumDivision.RANK_TYPE.DIVISION,
    )

    orangutan = Species.objects.create(
        scientific_name="Pongo pygmaeus",
        common_name="Orangutan Kalimantan",
        description="Kera besar.",
        genus=pongo,
        iucn="CR",
        p106="Dilindungi",
        cites="Appendix I",
        ai_key=7,
    )
    enggang = Species.objects.create(
        scientific_name="Buceros rhinoceros",
        common_name="Rangkong badak",
        description="Burung.",
        genus=aves,
        iucn="VU",
        type="Native",
    )
    acalypha = Species.objects.create(
        scientific_name="Acalypha siamensis Oliv. ex Gage",
        common_name="Teh-tehan",
        description="Tumbuhan semak.",
        genus=plant,
        iucn="LC",
        ai_key=0,
    )

    prov = Provinsi.objects.create(name="Kalimantan Barat")
    poly = Polygon(
        ((110.0, -2.0), (112.0, -2.0), (112.0, 0.0), (110.0, 0.0), (110.0, -2.0)),
        srid=4326,
    )
    kab = Kabupaten.objects.create(
        name="Ketapang",
        provinsi=prov,
        geometry=MultiPolygon(poly, srid=4326),
        forest_coverage=61.5,
    )
    Observation.objects.create(
        species=orangutan,
        point=Point(111.0, -1.0, srid=4326),
        date="2023-06-01",
        count=10,
    )
    Observation.objects.create(
        species=orangutan,
        point=Point(111.5, -0.5, srid=4326),
        date="2024-02-10",
        count=3,
    )
    Observation.objects.create(
        species=enggang,
        point=Point(115.0, 1.0, srid=4326),
        date="2022-01-05",
        count=2,
    )
    PopulationEstimate.objects.create(city=kab, species=orangutan, estimate=420)
    sub = SubRegion.objects.create(
        name="Zona Inti",
        kabupaten=kab,
        geometry=Polygon(
            ((110.5, -1.5), (111.5, -1.5), (111.5, -0.5), (110.5, -0.5), (110.5, -1.5)),
            srid=4326,
        ),
    )
    forest = ForestPolygon.objects.create(
        name="Hutan Lindung A",
        condition="lestari",
        ecosystem_type="hutan_rawa_gambut",
        description="Rawa gambut",
        geometry=poly,
    )
    return {
        "orangutan": orangutan,
        "enggang": enggang,
        "acalypha": acalypha,
        "kab": kab,
        "sub": sub,
        "forest": forest,
    }


def _names(response):
    return [item["scientific_name"] for item in response.json()["results"]]


def _png_upload(name="flora.png") -> SimpleUploadedFile:
    """Citra PNG kecil yang sah untuk simulasi unggahan multipart."""
    buffer = io.BytesIO()
    Image.new("RGB", (2, 2), "green").save(buffer, format="PNG")
    return SimpleUploadedFile(name, buffer.getvalue(), content_type="image/png")


# ---------------------------------------------------------------- umum
def test_api_is_read_only(api, world):
    assert api.post(reverse("api:species-list"), {}, format="json").status_code == 405
    assert api.delete(reverse("api:map-forests")).status_code == 405


def test_openapi_schema_has_no_warnings(tmp_path):
    out = tmp_path / "schema.yml"
    call_command("spectacular", "--file", str(out), "--validate", "--fail-on-warn")
    assert out.read_text(encoding="utf-8").startswith("openapi:")


# ---------------------------------------------------------------- katalog
def test_species_list_envelope_and_fields(api, world):
    response = api.get(reverse("api:species-list"))
    assert response.status_code == 200
    body = response.json()
    assert body["count"] == 3
    assert {"next", "previous", "results"} <= set(body)
    first = body["results"][0]
    assert first["scientific_name"] == "Acalypha siamensis Oliv. ex Gage"
    assert first["kingdom"] == "Plantae"
    assert first["class_name"] == "Magnoliopsida"
    assert first["iucn_label"] == "Least Concern"
    assert first["image"] is None


def test_species_list_pagination(api, world):
    response = api.get(reverse("api:species-list"), {"page_size": 2})
    body = response.json()
    assert body["count"] == 3
    assert len(body["results"]) == 2
    assert body["next"] is not None


@pytest.mark.parametrize(
    ("params", "expected"),
    [
        ({"q": "orangutan"}, ["Pongo pygmaeus"]),
        ({"q": "buceros"}, ["Buceros rhinoceros"]),
        ({"kingdom": "Plantae"}, ["Acalypha siamensis Oliv. ex Gage"]),
        ({"class": "Aves"}, ["Buceros rhinoceros"]),
        ({"iucn": "CR,VU"}, ["Buceros rhinoceros", "Pongo pygmaeus"]),
        ({"type": "Native"}, ["Buceros rhinoceros"]),
        ({"p106": "Dilindungi"}, ["Pongo pygmaeus"]),
        ({"has_observations": "true"}, ["Buceros rhinoceros", "Pongo pygmaeus"]),
        (
            {"ordering": "-scientific_name"},
            [
                "Pongo pygmaeus",
                "Buceros rhinoceros",
                "Acalypha siamensis Oliv. ex Gage",
            ],
        ),
    ],
)
def test_species_list_filters(api, world, params, expected):
    response = api.get(reverse("api:species-list"), params)
    assert response.status_code == 200
    assert _names(response) == expected


def test_species_filter_by_id(api, world):
    kingdom = Kingdom.objects.get(name="Plantae")
    response = api.get(reverse("api:species-list"), {"kingdom": kingdom.pk})
    assert _names(response) == ["Acalypha siamensis Oliv. ex Gage"]


@pytest.mark.parametrize(
    "params",
    [{"iucn": "ZZ"}, {"type": "Alien"}, {"p106": "x"}, {"ordering": "password"}],
)
def test_species_list_rejects_invalid_params(api, world, params):
    response = api.get(reverse("api:species-list"), params)
    assert response.status_code == 400
    assert next(iter(params)) in response.json()


def test_species_detail(api, world):
    sp = world["orangutan"]
    response = api.get(reverse("api:species-detail", args=[sp.pk]))
    assert response.status_code == 200
    body = response.json()
    assert body["taxonomy"] == {
        "kingdom": "Animalia",
        "phylum_division": "Chordata",
        "class_name": "Mammalia",
        "order": "OrdPongo",
        "family": "FamPongo",
        "genus": "Pongo",
    }
    assert body["cites_label"] == "Appendix I"
    assert body["cites_description"]
    assert body["distribution"]["observation_count"] == 2
    assert body["distribution"]["recorded_individuals_total"] == 13
    assert body["distribution"]["latest_observation_year"] == 2024
    assert body["distribution"]["locations"] == [
        {"id": world["kab"].pk, "name": "Ketapang", "provinsi": "Kalimantan Barat"},
    ]
    assert body["population_estimates"] == [
        {
            "kabupaten_id": world["kab"].pk,
            "kabupaten": "Ketapang",
            "provinsi": "Kalimantan Barat",
            "estimate": 420,
        },
    ]


def test_species_detail_not_found(api, db):
    assert api.get(reverse("api:species-detail", args=[999999])).status_code == 404


def test_species_image_is_absolute_url(api, world):
    buffer = io.BytesIO()
    Image.new("RGB", (2, 2), "green").save(buffer, format="PNG")
    sp = world["enggang"]
    sp.image.save("enggang.png", ContentFile(buffer.getvalue()))
    response = api.get(reverse("api:species-detail", args=[sp.pk]))
    assert response.json()["image"].startswith("http")
    assert "enggang" in response.json()["image"]


def test_species_filters_endpoint(api, world):
    body = api.get(reverse("api:species-filters")).json()
    assert {k["name"] for k in body["kingdoms"]} == {"Animalia", "Plantae"}
    assert {c["name"] for c in body["classes"]} == {"Mammalia", "Aves", "Magnoliopsida"}
    assert {"code": "CR", "label": "Critically Endangered"} in body["iucn"]
    assert {"code": "Dilindungi", "label": "Protected"} in body["p106"]


# ---------------------------------------------------------------- lookup
def test_lookup_by_ai_key(api, world):
    response = api.get(reverse("api:species-lookup"), {"ai_key": 7})
    assert response.status_code == 200
    assert response.json()["scientific_name"] == "Pongo pygmaeus"


def test_lookup_ai_key_zero_is_valid(api, world):
    response = api.get(reverse("api:species-lookup"), {"ai_key": 0})
    assert response.status_code == 200
    assert response.json()["common_name"] == "Teh-tehan"


def test_lookup_by_name_ignores_author_suffix(api, world):
    response = api.get(
        reverse("api:species-lookup"),
        {"scientific_name": "Pongo pygmaeus Linnaeus, 1760"},
    )
    assert response.status_code == 200
    assert response.json()["scientific_name"] == "Pongo pygmaeus"


def test_lookup_by_name_matches_db_name_with_author(api, world):
    response = api.get(
        reverse("api:species-lookup"),
        {"scientific_name": "acalypha siamensis"},
    )
    assert response.status_code == 200
    assert response.json()["common_name"] == "Teh-tehan"


def test_lookup_falls_back_to_name_when_ai_key_unknown(api, world):
    response = api.get(
        reverse("api:species-lookup"),
        {"ai_key": 999, "scientific_name": "Buceros rhinoceros"},
    )
    assert response.status_code == 200


def test_lookup_validation_and_not_found(api, world):
    url = reverse("api:species-lookup")
    assert api.get(url).status_code == 400
    assert api.get(url, {"ai_key": "abc"}).status_code == 400
    assert api.get(url, {"ai_key": 999}).status_code == 404
    assert api.get(url, {"scientific_name": "Unknown plant"}).status_code == 404


# ---------------------------------------------------------------- peta
def test_regions_geojson(api, world):
    response = api.get(reverse("api:map-regions"))
    assert response.status_code == 200
    assert "max-age=3600" in response["Cache-Control"]
    body = response.json()
    assert body["type"] == "FeatureCollection"
    feature = body["features"][0]
    assert feature["geometry"]["type"] in {"Polygon", "MultiPolygon"}
    props = feature["properties"]
    assert props["name"] == "Ketapang"
    assert props["provinsi"] == "Kalimantan Barat"
    assert props["forest_coverage"] == 61.5
    assert props["total_species"] == 1
    assert props["endangered_count"] == 1
    assert props["shannon_index"] == 0.0


@pytest.mark.parametrize("value", ["abc", "-1", "5"])
def test_regions_rejects_bad_simplify(api, world, value):
    response = api.get(reverse("api:map-regions"), {"simplify": value})
    assert response.status_code == 400


def test_regions_simplify_zero_is_allowed(api, world):
    assert api.get(reverse("api:map-regions"), {"simplify": 0}).status_code == 200


def test_region_species(api, world):
    url = reverse("api:map-region-species", args=[world["kab"].pk])
    body = api.get(url).json()
    assert body["count"] == 1
    item = body["results"][0]
    assert item["scientific_name"] == "Pongo pygmaeus"
    assert item["observation_count"] == 2
    assert item["class_name"] == "Mammalia"


def test_region_species_and_subregions_404(api, db):
    assert api.get(reverse("api:map-region-species", args=[999])).status_code == 404
    assert api.get(reverse("api:map-region-subregions", args=[999])).status_code == 404


def test_region_subregions(api, world):
    url = reverse("api:map-region-subregions", args=[world["kab"].pk])
    body = api.get(url).json()
    assert body["type"] == "FeatureCollection"
    props = body["features"][0]["properties"]
    assert props["name"] == "Zona Inti"
    assert props["kabupaten_id"] == world["kab"].pk
    assert props["total_species"] == 1


def test_map_species_default_only_observed(api, world):
    body = api.get(reverse("api:map-species")).json()
    names = [s["scientific_name"] for s in body["results"]]
    assert names == ["Buceros rhinoceros", "Pongo pygmaeus"]
    assert body["results"][1]["observation_count"] == 2


def test_map_species_all_and_iucn_filter(api, world):
    url = reverse("api:map-species")
    assert api.get(url, {"all": "1"}).json()["count"] == 3
    assert api.get(url, {"iucn": "CR"}).json()["count"] == 1
    assert api.get(url, {"q": "rangkong"}).json()["count"] == 1
    assert api.get(url, {"iucn": "bad"}).status_code == 400


def test_observations(api, world):
    sp = world["orangutan"]
    response = api.get(reverse("api:map-observations"), {"species": sp.pk})
    body = response.json()
    assert body["count"] == 2
    assert body["truncated"] is False
    point = body["results"][0]
    assert point["species_id"] == sp.pk
    assert point["lat"] == pytest.approx(-1.0)
    assert point["lng"] == pytest.approx(111.0)
    assert point["date"] == "2023-06-01"
    assert point["count"] == 10
    assert point["source_method"] == "GROUND"


def test_observations_bbox(api, world):
    ids = f"{world['orangutan'].pk},{world['enggang'].pk}"
    url = reverse("api:map-observations")
    assert api.get(url, {"species": ids}).json()["count"] == 3
    inside = api.get(url, {"species": ids, "bbox": "110,-2,112,0"}).json()
    assert inside["count"] == 2


@pytest.mark.parametrize(
    "params",
    [
        {},
        {"species": "abc"},
        {"species": "1,2,3,4,5,6"},
        {"species": "1", "bbox": "1,2,3"},
        {"species": "1", "bbox": "5,5,1,1"},
        {"species": "1", "bbox": "a,b,c,d"},
    ],
)
def test_observations_validation(api, world, params):
    assert api.get(reverse("api:map-observations"), params).status_code == 400


def test_observations_truncated(api, world, monkeypatch):
    monkeypatch.setattr(views, "MAX_OBSERVATIONS", 1)
    response = api.get(
        reverse("api:map-observations"),
        {"species": world["orangutan"].pk},
    )
    body = response.json()
    assert body["count"] == 1
    assert body["truncated"] is True


def test_forests_geojson(api, world):
    response = api.get(reverse("api:map-forests"))
    assert response.status_code == 200
    assert "max-age=300" in response["Cache-Control"]
    feature = response.json()["features"][0]
    assert feature["geometry"]["type"] == "Polygon"
    assert feature["properties"] == {
        "id": world["forest"].pk,
        "name": "Hutan Lindung A",
        "condition": "lestari",
        "condition_label": "Hutan Lestari",
        "ecosystem_type": "hutan_rawa_gambut",
        "ecosystem_type_label": "Hutan Rawa Gambut",
        "description": "Rawa gambut",
    }


@pytest.mark.django_db
class TestGenericSighting:
    """Endpoint POST /api/v1/sightings/ untuk bahan pengembangan model AI."""

    @staticmethod
    def _make_native(species):
        """Ubah tipe spesies menjadi Native untuk tes ini saja.

        Fixture `world` tidak boleh diubah karena tes lama menghitung
        jumlah spesies (mis. `assert body["count"] == 3`). Karena itu
        perubahan dilakukan pada instance spesies di dalam tes.
        """
        species.type = "Native"
        species.save(update_fields=["type"])
        return species

    def test_sighting_menerima_spesies_valid(self, api, world):
        species = self._make_native(world["acalypha"])
        response = api.post(
            reverse("api:sightings"),
            {
                "client_id": "sighting-001",
                "image": _png_upload(),
                "ai_key": species.ai_key,
                "confidence": 0.91,
                "allow_training": "true",
            },
            format="multipart",
        )
        assert response.status_code == 201, response.json()
        body = response.json()
        assert body["status"] == "received"
        assert body["review_status"] == "NEEDS_REVIEW"
        assert body["report_type"] == "GENERIC_SIGHTING"
        assert body["species_id"] == species.pk
        assert body["scientific_name"] == species.scientific_name
        assert body["duplicate"] is False
        assert body["training_consent"] is True

    def test_sighting_terima_scientific_name_tanpa_ai_key(self, api, world):
        """Fallback nama ilmiah.

        Ini jalur yang tetap bekerja walau ai_key belum terisi untuk
        sebagian besar spesies di production.
        """
        species = self._make_native(world["acalypha"])
        response = api.post(
            reverse("api:sightings"),
            {
                "client_id": "sighting-006",
                "image": _png_upload(),
                "scientific_name": species.scientific_name,
            },
            format="multipart",
        )
        assert response.status_code == 201, response.json()
        assert response.json()["species_id"] == species.pk

    def test_sighting_tolak_spesies_tidak_ada(self, api, world):
        response = api.post(
            reverse("api:sightings"),
            {"client_id": "sighting-002", "image": _png_upload(), "ai_key": 9999},
            format="multipart",
        )
        assert response.status_code == 404
        assert not MobileReport.objects.filter(client_id="sighting-002").exists()

    def test_sighting_tolak_spesies_endemik(self, api, world):
        species = world["acalypha"]
        species.type = "Endemic"
        species.save(update_fields=["type"])
        response = api.post(
            reverse("api:sightings"),
            {
                "client_id": "sighting-003",
                "image": _png_upload(),
                "ai_key": species.ai_key,
            },
            format="multipart",
        )
        assert response.status_code == 409
        assert "findings" in response.json()["error"]
        assert not MobileReport.objects.filter(client_id="sighting-003").exists()

    def test_sighting_idempoten(self, api, world):
        species = self._make_native(world["acalypha"])
        payload = {
            "client_id": "sighting-004",
            "image": _png_upload(),
            "ai_key": species.ai_key,
        }
        first = api.post(reverse("api:sightings"), payload, format="multipart")
        second = api.post(reverse("api:sightings"), payload, format="multipart")
        assert first.status_code == 201, first.json()
        assert second.status_code == 200
        assert second.json()["duplicate"] is True
        # Respons duplikat tetap harus memuat info spesies.
        assert second.json()["species_id"] == species.pk
        assert second.json()["scientific_name"] == species.scientific_name
        assert MobileReport.objects.filter(client_id="sighting-004").count() == 1

    def test_sighting_tolak_tanpa_client_id(self, api, world):
        response = api.post(
            reverse("api:sightings"),
            {"image": _png_upload(), "ai_key": world["acalypha"].ai_key},
            format="multipart",
        )
        assert response.status_code == 400

    def test_sighting_tidak_membuat_observation(self, api, world):
        """Penting: kiriman pengguna tidak boleh langsung mengotori peta."""
        species = self._make_native(world["acalypha"])
        before = Observation.objects.count()
        response = api.post(
            reverse("api:sightings"),
            {
                "client_id": "sighting-005",
                "image": _png_upload(),
                "ai_key": species.ai_key,
            },
            format="multipart",
        )
        assert response.status_code == 201, response.json()
        assert Observation.objects.count() == before
        assert not species.observations.exists()

    def test_sighting_menyimpan_izin_pelatihan(self, api, world):
        """Izin pelatihan harus benar-benar tersimpan, bukan selalu False."""
        species = self._make_native(world["acalypha"])
        api.post(
            reverse("api:sightings"),
            {
                "client_id": "sighting-007",
                "image": _png_upload(),
                "ai_key": species.ai_key,
                "allow_training": "true",
            },
            format="multipart",
        )
        report = MobileReport.objects.get(client_id="sighting-007")
        assert report.allow_training is True
        assert report.training_consent is True
        assert report.species_id == species.pk
        assert report.status == MobileReport.Status.NEEDS_REVIEW

    def test_sighting_client_id_tipe_berbeda(self, api, world):
        """client_id yang sudah dipakai tipe lain harus ditolak 409."""
        api.post(
            reverse("api:unknown-images"),
            {"client_id": "sighting-008", "image": _png_upload()},
            format="multipart",
        )
        response = api.post(
            reverse("api:sightings"),
            {
                "client_id": "sighting-008",
                "image": _png_upload(),
                "ai_key": world["acalypha"].ai_key,
            },
            format="multipart",
        )
        assert response.status_code == 409
