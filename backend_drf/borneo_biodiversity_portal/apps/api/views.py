"""REST API mobile untuk katalog, peta distribusi, dan laporan aplikasi.

Endpoint katalog/peta bersifat read-only. Endpoint laporan menerima unggahan
untuk antrean tinjauan kurator; laporan tidak menjadi observasi terverifikasi.
"""

import json
import math
import re

from django.contrib.gis.geos import Polygon
from django.core.cache import cache
from django.db import IntegrityError
from django.db import transaction
from django.db.models import Count
from django.db.models import Exists
from django.db.models import OuterRef
from django.db.models import Q
from django.shortcuts import get_object_or_404
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from drf_spectacular.types import OpenApiTypes
from drf_spectacular.utils import OpenApiParameter
from drf_spectacular.utils import OpenApiResponse
from drf_spectacular.utils import extend_schema
from drf_spectacular.utils import extend_schema_view
from rest_framework import status
from rest_framework import viewsets
from rest_framework.decorators import action
from rest_framework.exceptions import NotFound
from rest_framework.exceptions import ValidationError
from rest_framework.parsers import FormParser
from rest_framework.parsers import MultiPartParser
from rest_framework.permissions import AllowAny
from rest_framework.response import Response
from rest_framework.views import APIView

from borneo_biodiversity_portal.apps.gis.models import ForestPolygon
from borneo_biodiversity_portal.apps.gis.models import Kabupaten
from borneo_biodiversity_portal.apps.gis.models import Observation
from borneo_biodiversity_portal.apps.gis.utils.shannon import compute_stats
from borneo_biodiversity_portal.apps.repository.models import Class
from borneo_biodiversity_portal.apps.repository.models import Kingdom
from borneo_biodiversity_portal.apps.repository.models import Species

from .models import MobileReport
from .serializers import TAXONOMY_SELECT
from .serializers import GenericSightingRequestSchemaSerializer
from .serializers import GenericSightingResponseSchemaSerializer
from .serializers import MapSpeciesSerializer
from .serializers import MobileReportRequestSchemaSerializer
from .serializers import MobileReportResponseSchemaSerializer
from .serializers import ObservationSerializer
from .serializers import SpeciesDetailSerializer
from .serializers import SpeciesListSerializer

KINGDOM_PATH = "genus__family__order__class_field__phylum_division__kingdom"
CLASS_PATH = "genus__family__order__class_field"

MAX_OBSERVATION_SPECIES = 5
MAX_OBSERVATIONS = 5000
DEFAULT_SIMPLIFY = 0.005
MAX_SIMPLIFY = 0.1
REGION_CACHE_SECONDS = 3600
FOREST_CACHE_SECONDS = 300

SPECIES_ORDERING = {
    "scientific_name",
    "-scientific_name",
    "common_name",
    "-common_name",
    "created_at",
    "-created_at",
}

TRUE_VALUES = {"1", "true", "yes"}


# --------------------------------------------------------------------------
# Helper
# --------------------------------------------------------------------------
def _choices(choices) -> list[dict]:
    return [{"code": code, "label": str(label)} for code, label in choices]


def _parse_ids(raw: str | None, field: str, *, required: bool = False) -> list[int]:
    raw = (raw or "").strip()
    if not raw:
        if required:
            raise ValidationError({field: ["Parameter ini wajib diisi."]})
        return []
    parts = [p.strip() for p in raw.split(",") if p.strip()]
    if not parts or not all(p.isdigit() for p in parts):
        raise ValidationError(
            {field: ["Gunakan daftar id bilangan bulat dipisah koma."]}
        )
    return [int(p) for p in parts]


def _parse_choice_list(raw: str | None, field: str, valid: set[str]) -> list[str]:
    values = [v.strip() for v in (raw or "").split(",") if v.strip()]
    invalid = [v for v in values if v not in valid]
    if invalid:
        raise ValidationError(
            {
                field: [
                    f"Nilai tidak valid: {', '.join(invalid)}. Pilihan: {', '.join(sorted(valid))}."
                ]
            },
        )
    return values


def _rank_filter(value: str, path: str) -> Q:
    """Filter taksonomi yang menerima id (angka) atau nama (teks)."""
    value = value.strip()
    if value.isdigit():
        return Q(**{f"{path}__pk": int(value)})
    return Q(**{f"{path}__name__iexact": value})


def _parse_simplify(raw: str | None) -> float:
    if raw in (None, ""):
        return DEFAULT_SIMPLIFY
    try:
        value = float(raw)
    except ValueError:
        raise ValidationError({"simplify": ["Harus berupa angka desimal."]}) from None
    if not 0 <= value <= MAX_SIMPLIFY:
        raise ValidationError({"simplify": [f"Harus di antara 0 dan {MAX_SIMPLIFY}."]})
    return value


def _parse_bbox(raw: str | None) -> Polygon | None:
    if not raw:
        return None
    try:
        min_lng, min_lat, max_lng, max_lat = (float(p) for p in raw.split(","))
    except ValueError:
        raise ValidationError(
            {"bbox": ["Format: min_lng,min_lat,max_lng,max_lat (4 angka desimal)."]},
        ) from None
    valid_range = -180 <= min_lng < max_lng <= 180 and -90 <= min_lat < max_lat <= 90  # noqa: PLR2004
    if not valid_range:
        raise ValidationError({"bbox": ["Rentang koordinat tidak valid."]})
    polygon = Polygon.from_bbox((min_lng, min_lat, max_lng, max_lat))
    polygon.srid = 4326
    return polygon


def _geometry_json(geometry, tolerance: float = 0) -> dict:
    if tolerance:
        geometry = geometry.simplify(tolerance, preserve_topology=True)
    return json.loads(geometry.geojson)


def _feature_collection(features: list[dict]) -> dict:
    return {"type": "FeatureCollection", "features": features}


def _envelope(items: list) -> dict:
    return {"count": len(items), "results": items}


def _species_with_observation_count(base_qs=None):
    qs = base_qs if base_qs is not None else Species.objects.all()
    return qs.select_related(TAXONOMY_SELECT).annotate(
        observation_count=Count("observations", distinct=True)
    )


# --------------------------------------------------------------------------
# Katalog spesies
# --------------------------------------------------------------------------
@extend_schema_view(
    list=extend_schema(
        summary="Daftar katalog spesies",
        parameters=[
            OpenApiParameter("q", str, description="Cari nama umum atau nama ilmiah."),
            OpenApiParameter("kingdom", str, description="Id atau nama kingdom."),
            OpenApiParameter("class", str, description="Id atau nama kelas taksonomi."),
            OpenApiParameter(
                "iucn", str, description="Kode IUCN dipisah koma, contoh: CR,EN,VU."
            ),
            OpenApiParameter(
                "type", str, description="Endemic, Invasive, atau Native."
            ),
            OpenApiParameter("p106", str, description="Bebas atau Dilindungi."),
            OpenApiParameter(
                "has_observations",
                bool,
                description="Hanya spesies yang punya data observasi.",
            ),
            OpenApiParameter(
                "ordering",
                str,
                description="scientific_name (default), common_name, created_at. Awali dengan - untuk menurun.",
            ),
        ],
    ),
    retrieve=extend_schema(summary="Detail spesies"),
)
class SpeciesViewSet(viewsets.ReadOnlyModelViewSet):
    lookup_value_regex = r"\d+"

    def get_serializer_class(self):
        if self.action == "list":
            return SpeciesListSerializer
        return SpeciesDetailSerializer

    def get_queryset(self):
        qs = Species.objects.select_related(TAXONOMY_SELECT)
        if self.action != "list":
            return qs

        params = self.request.query_params

        q = params.get("q", "").strip()
        if q:
            qs = qs.filter(
                Q(common_name__icontains=q) | Q(scientific_name__icontains=q)
            )

        kingdom = params.get("kingdom", "")
        if kingdom.strip():
            qs = qs.filter(_rank_filter(kingdom, KINGDOM_PATH))

        class_param = params.get("class", "")
        if class_param.strip():
            qs = qs.filter(_rank_filter(class_param, CLASS_PATH))

        iucn = _parse_choice_list(
            params.get("iucn"), "iucn", set(Species.IUCNStatus.values)
        )
        if iucn:
            qs = qs.filter(iucn__in=iucn)

        type_values = _parse_choice_list(
            params.get("type"), "type", set(Species.SpeciesType.values)
        )
        if type_values:
            qs = qs.filter(type__in=type_values)

        p106 = _parse_choice_list(
            params.get("p106"), "p106", set(Species.P106Status.values)
        )
        if p106:
            qs = qs.filter(p106__in=p106)

        if params.get("has_observations", "").lower() in TRUE_VALUES:
            qs = qs.filter(Exists(Observation.objects.filter(species=OuterRef("pk"))))

        ordering = params.get("ordering", "scientific_name")
        if ordering not in SPECIES_ORDERING:
            raise ValidationError(
                {"ordering": [f"Pilihan: {', '.join(sorted(SPECIES_ORDERING))}."]},
            )
        return qs.order_by(ordering, "id")

    @extend_schema(
        summary="Opsi filter untuk katalog",
        description="Daftar kingdom, kelas taksonomi, dan pilihan status untuk membangun UI filter.",
        responses=OpenApiTypes.OBJECT,
    )
    @action(detail=False, methods=["get"], pagination_class=None)
    def filters(self, request):
        kingdoms = Kingdom.objects.order_by("name")
        classes = (
            Class.objects.filter(orders__families__genera__species__isnull=False)
            .select_related("phylum_division")
            .distinct()
            .order_by("name")
        )
        return Response(
            {
                "kingdoms": [{"id": k.pk, "name": k.name} for k in kingdoms],
                "classes": [
                    {
                        "id": c.pk,
                        "name": c.name,
                        "kingdom_id": c.phylum_division.kingdom_id,
                    }
                    for c in classes
                ],
                "iucn": _choices(Species.IUCNStatus.choices),
                "types": _choices(Species.SpeciesType.choices),
                "p106": _choices(Species.P106Status.choices),
            },
        )

    @extend_schema(
        summary="Cari spesies dari hasil klasifikasi on-device",
        description=(
            "Menghubungkan label hasil model di aplikasi dengan katalog. "
            "Cari berdasarkan `ai_key` (indeks kelas model) atau `scientific_name`. "
            "Nama ilmiah dicocokkan persis, lalu dicocokkan berdasarkan dua kata pertama "
            "(genus dan epitet) sehingga penulis nama (contoh: `Oliv. ex Gage`) diabaikan."
        ),
        parameters=[
            OpenApiParameter("ai_key", int, description="Indeks kelas keluaran model."),
            OpenApiParameter(
                "scientific_name", str, description="Nama ilmiah hasil klasifikasi."
            ),
        ],
        responses=SpeciesDetailSerializer,
    )
    @action(detail=False, methods=["get"], pagination_class=None)
    def lookup(self, request):
        ai_key = (request.query_params.get("ai_key") or "").strip()
        name = (request.query_params.get("scientific_name") or "").strip()
        if not ai_key and not name:
            raise ValidationError({"query": ["Isi ai_key atau scientific_name."]})

        qs = self.get_queryset()
        species = None

        if ai_key:
            if not ai_key.isdigit():
                raise ValidationError(
                    {"ai_key": ["Harus bilangan bulat tidak negatif."]}
                )
            species = qs.filter(ai_key=int(ai_key)).first()

        if species is None and name:
            species = qs.filter(scientific_name__iexact=name).order_by("id").first()
            if species is None:
                parts = name.split()
                if len(parts) >= 2:  # noqa: PLR2004
                    binomial = " ".join(parts[:2])
                    species = (
                        qs.filter(scientific_name__istartswith=binomial)
                        .order_by("id")
                        .first()
                    )

        if species is None:
            raise NotFound("Tidak ada spesies yang cocok dengan pengenal tersebut.")

        serializer = SpeciesDetailSerializer(
            species, context=self.get_serializer_context()
        )
        return Response(serializer.data)


# --------------------------------------------------------------------------
# Peta distribusi
# --------------------------------------------------------------------------
class RegionListView(APIView):
    @extend_schema(
        summary="Batas kabupaten beserta statistik keanekaragaman (GeoJSON)",
        description=(
            "FeatureCollection poligon kabupaten Kalimantan. Properti: id, name, provinsi, "
            "forest_coverage, shannon_index, total_species, endangered_count. "
            "Geometri berupa Polygon atau MultiPolygon dan disederhanakan agar ringan di mobile."
        ),
        parameters=[
            OpenApiParameter(
                "simplify",
                float,
                description=f"Toleransi penyederhanaan geometri (derajat). Default {DEFAULT_SIMPLIFY}, 0 = tanpa penyederhanaan.",
            ),
        ],
        responses=OpenApiTypes.OBJECT,
    )
    def get(self, request):
        tolerance = _parse_simplify(request.query_params.get("simplify"))
        cache_key = f"api:v1:regions:{tolerance:.5f}"
        payload = cache.get(cache_key)
        if payload is None:
            payload = self._build(tolerance)
            cache.set(cache_key, payload, REGION_CACHE_SECONDS)
        response = Response(payload)
        response["Cache-Control"] = f"public, max-age={REGION_CACHE_SECONDS}"
        return response

    @staticmethod
    def _build(tolerance: float) -> dict:
        features = []
        for kab in Kabupaten.objects.select_related("provinsi"):
            features.append(
                {
                    "type": "Feature",
                    "id": kab.pk,
                    "geometry": _geometry_json(kab.geometry, tolerance),
                    "properties": {
                        "id": kab.pk,
                        "name": kab.name,
                        "provinsi": kab.provinsi.name,
                        "forest_coverage": kab.forest_coverage,
                        **compute_stats(kab.geometry),
                    },
                },
            )
        return _feature_collection(features)


class RegionSpeciesView(APIView):
    @extend_schema(
        summary="Spesies yang tercatat di sebuah kabupaten",
        description="`observation_count` adalah jumlah catatan observasi di dalam batas kabupaten.",
        responses=MapSpeciesSerializer(many=True),
    )
    def get(self, request, pk):
        kab = get_object_or_404(Kabupaten, pk=pk)
        within = Q(observations__point__within=kab.geometry)
        qs = (
            Species.objects.select_related(TAXONOMY_SELECT)
            .filter(within)
            .annotate(
                observation_count=Count("observations", filter=within, distinct=True)
            )
            .distinct()
            .order_by("-observation_count", "scientific_name", "id")
        )
        data = MapSpeciesSerializer(qs, many=True, context={"request": request}).data
        return Response(_envelope(list(data)))


class RegionSubregionsView(APIView):
    @extend_schema(
        summary="Sub-wilayah dalam kabupaten beserta statistik (GeoJSON)",
        responses=OpenApiTypes.OBJECT,
    )
    def get(self, request, pk):
        kab = get_object_or_404(Kabupaten, pk=pk)
        features = [
            {
                "type": "Feature",
                "id": sub.pk,
                "geometry": _geometry_json(sub.geometry),
                "properties": {
                    "id": sub.pk,
                    "name": sub.name,
                    "description": sub.description,
                    "kabupaten_id": kab.pk,
                    **compute_stats(sub.geometry),
                },
            }
            for sub in kab.subregions.all()
        ]
        return Response(_feature_collection(features))


class MapSpeciesListView(APIView):
    @extend_schema(
        summary="Spesies untuk pemilih peta",
        description="Secara default hanya spesies yang punya data observasi.",
        parameters=[
            OpenApiParameter("q", str, description="Cari nama umum atau nama ilmiah."),
            OpenApiParameter("iucn", str, description="Kode IUCN dipisah koma."),
            OpenApiParameter(
                "all", bool, description="Sertakan spesies tanpa observasi."
            ),
        ],
        responses=MapSpeciesSerializer(many=True),
    )
    def get(self, request):
        params = request.query_params
        qs = _species_with_observation_count()

        if params.get("all", "").lower() not in TRUE_VALUES:
            qs = qs.filter(observation_count__gt=0)

        iucn = _parse_choice_list(
            params.get("iucn"), "iucn", set(Species.IUCNStatus.values)
        )
        if iucn:
            qs = qs.filter(iucn__in=iucn)

        q = params.get("q", "").strip()
        if q:
            qs = qs.filter(
                Q(common_name__icontains=q) | Q(scientific_name__icontains=q)
            )

        data = MapSpeciesSerializer(
            qs.order_by("scientific_name", "id"),
            many=True,
            context={"request": request},
        ).data
        return Response(_envelope(list(data)))


class ObservationListView(APIView):
    @extend_schema(
        summary="Titik observasi untuk spesies terpilih",
        description=(
            f"Maksimal {MAX_OBSERVATION_SPECIES} spesies per permintaan dan {MAX_OBSERVATIONS} titik. "
            "Jika melebihi batas titik, `truncated` bernilai true. Gunakan `bbox` untuk membatasi area peta yang tampil."
        ),
        parameters=[
            OpenApiParameter(
                "species",
                str,
                required=True,
                description="Id spesies dipisah koma, contoh: 1,2,3.",
            ),
            OpenApiParameter(
                "bbox", str, description="min_lng,min_lat,max_lng,max_lat (WGS84)."
            ),
        ],
        responses=OpenApiTypes.OBJECT,
    )
    def get(self, request):
        species_ids = _parse_ids(
            request.query_params.get("species"), "species", required=True
        )
        if len(species_ids) > MAX_OBSERVATION_SPECIES:
            raise ValidationError(
                {
                    "species": [
                        f"Maksimal {MAX_OBSERVATION_SPECIES} spesies per permintaan."
                    ]
                },
            )

        qs = Observation.objects.filter(species_id__in=species_ids).only(
            "id",
            "species_id",
            "date",
            "count",
            "point",
            "source_method",
        )
        bbox = _parse_bbox(request.query_params.get("bbox"))
        if bbox is not None:
            qs = qs.filter(point__within=bbox)

        rows = list(qs.order_by("id")[: MAX_OBSERVATIONS + 1])
        truncated = len(rows) > MAX_OBSERVATIONS
        rows = rows[:MAX_OBSERVATIONS]
        data = ObservationSerializer(rows, many=True).data
        return Response(
            {"count": len(rows), "truncated": truncated, "results": list(data)}
        )


class ForestListView(APIView):
    @extend_schema(
        summary="Poligon kondisi hutan (GeoJSON)",
        description=(
            "Properti: id, name, condition, condition_label, ecosystem_type, "
            "ecosystem_type_label, description."
        ),
        responses=OpenApiTypes.OBJECT,
    )
    def get(self, request):
        features = [
            {
                "type": "Feature",
                "id": polygon.pk,
                "geometry": _geometry_json(polygon.geometry),
                "properties": {
                    "id": polygon.pk,
                    "name": polygon.name,
                    "condition": polygon.condition,
                    "condition_label": polygon.get_condition_display(),
                    "ecosystem_type": polygon.ecosystem_type,
                    "ecosystem_type_label": polygon.get_ecosystem_type_display(),
                    "description": polygon.description,
                },
            }
            for polygon in ForestPolygon.objects.order_by("id")
        ]
        response = Response(_feature_collection(features))
        response["Cache-Control"] = f"public, max-age={FOREST_CACHE_SECONDS}"
        return response


# --------------------------------------------------------------------------
# Mobile reports. A 201 response means the report is received for review; it
# does NOT mean the species or location has been scientifically verified.
# --------------------------------------------------------------------------
_REPORT_CLIENT_ID = re.compile(r"^[A-Za-z0-9_-]{1,64}$")
_MAX_MOBILE_IMAGE_BYTES = 5 * 1024 * 1024


def _report_bool(value) -> bool:
    return str(value or "").strip().lower() in {"1", "true", "yes", "on"}


def _report_client_timestamp(value):
    if value in (None, ""):
        return None
    parsed = parse_datetime(str(value))
    if parsed is None:
        raise ValueError("created_at harus berupa tanggal/waktu ISO-8601.")
    if timezone.is_naive(parsed):
        parsed = timezone.make_aware(parsed, timezone.get_current_timezone())
    return parsed


def _report_optional_number(value, field, minimum, maximum):
    if value in (None, ""):
        return None
    try:
        number = float(value)
    except (TypeError, ValueError):
        raise ValueError(f"{field} harus berupa angka.") from None
    if not math.isfinite(number) or number < minimum or number > maximum:
        raise ValueError(f"{field} berada di luar rentang yang valid.")
    return number


def _report_optional_int(value, field):
    if value in (None, ""):
        return None
    try:
        number = int(value)
    except (TypeError, ValueError):
        raise ValueError(f"{field} harus berupa bilangan bulat.") from None
    if number < 0:
        raise ValueError(f"{field} tidak boleh negatif.")
    return number


def _verified_endemic_ai_key(ai_key):
    if ai_key is None:
        return False
    return Species.objects.filter(
        ai_key=ai_key,
        is_verified=True,
        type=Species.SpeciesType.ENDEMIC,
        **{f"{KINGDOM_PATH}__name__iexact": "Plantae"},
    ).exists()


def _mobile_report_payload(report, *, duplicate=False):
    return {
        "status": "received",
        "review_status": report.status,
        "report_type": report.report_type,
        "client_id": report.client_id,
        "image_url": report.image.url if report.image else None,
        "ai_key": report.ai_key,
        "confidence": report.confidence,
        "model_version": report.model_version,
        "allow_training": report.allow_training,
        "latitude": report.latitude,
        "longitude": report.longitude,
        "coordinate_approximate": report.coordinate_approximate,
        "species_metadata_verified": report.species_metadata_verified,
        "outside_conservation": report.outside_conservation,
        "location_review_status": report.location_review_status,
        "created_at": report.client_created_at.isoformat()
        if report.client_created_at
        else None,
        "received_at": report.received_at.isoformat(),
        "duplicate": duplicate,
        "message": (
            "Laporan diterima untuk ditinjau kurator; bukan observasi terverifikasi."
        ),
    }


class _MobileReportView(APIView):
    permission_classes = [AllowAny]
    parser_classes = [MultiPartParser, FormParser]
    report_type = None

    def _decorate_payload(self, data: dict, report) -> dict:
        """Hook untuk menambah field khusus per subclass.

        `report` adalah instance MobileReport yang sudah tersimpan.
        Subclass menimpa method ini bila responsnya perlu field tambahan,
        misalnya species_id pada laporan sighting generik.
        """
        return data

    def _validate_common(self, request):
        client_id = str(request.data.get("client_id") or "").strip()
        if not _REPORT_CLIENT_ID.fullmatch(client_id):
            return None, Response(
                {
                    "error": "client_id wajib berupa ID unik (maksimal 64 karakter; huruf, angka, _ atau -)."
                },
                status=status.HTTP_400_BAD_REQUEST,
            )

        # Idempotency: if the client retries after a timeout, return the first
        # accepted report instead of saving the same image a second time.
        existing = MobileReport.objects.filter(client_id=client_id).first()
        if existing is not None:
            if existing.report_type != self.report_type:
                return None, Response(
                    {"error": "client_id sudah digunakan untuk tipe laporan berbeda."},
                    status=status.HTTP_409_CONFLICT,
                )
            data = self._decorate_payload(
                _mobile_report_payload(existing, duplicate=True),
                existing,
            )
            return None, Response(data, status=status.HTTP_200_OK)

        image = request.FILES.get("image")
        if image is None:
            return None, Response(
                {"error": "Berkas citra (image) wajib diisi."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        extension = image.name.lower().rsplit(".", 1)[-1] if "." in image.name else ""
        if extension not in {"jpg", "jpeg", "png"}:
            return None, Response(
                {"error": "Format citra harus JPG atau PNG."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if image.size > _MAX_MOBILE_IMAGE_BYTES:
            return None, Response(
                {"error": "Ukuran citra maksimal 5 MB."},
                status=status.HTTP_413_REQUEST_ENTITY_TOO_LARGE,
            )

        try:
            ai_key = _report_optional_int(request.data.get("ai_key"), "ai_key")
            confidence = _report_optional_number(
                request.data.get("confidence"), "confidence", 0.0, 1.0
            )
            latitude = _report_optional_number(
                request.data.get("latitude"), "latitude", -90.0, 90.0
            )
            longitude = _report_optional_number(
                request.data.get("longitude"), "longitude", -180.0, 180.0
            )
            client_created_at = _report_client_timestamp(request.data.get("created_at"))
        except ValueError as error:
            return None, Response(
                {"error": str(error)}, status=status.HTTP_400_BAD_REQUEST
            )

        if (latitude is None) != (longitude is None):
            return None, Response(
                {"error": "latitude dan longitude harus dikirim berpasangan."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        # Set a safe filename rather than trusting a client-supplied path.
        image.name = f"{client_id}.{extension}"
        payload = {
            "client_id": client_id,
            "report_type": self.report_type,
            "image": image,
            "ai_key": ai_key,
            "confidence": confidence,
            "model_version": str(request.data.get("model_version") or "")[:64],
            "allow_training": _report_bool(request.data.get("allow_training"))
            if self.report_type
            in (
                MobileReport.ReportType.UNKNOWN_IMAGE,
                MobileReport.ReportType.GENERIC_SIGHTING,
            )
            else False,
            "latitude": latitude,
            "longitude": longitude,
            "coordinate_approximate": _report_bool(
                request.data.get("coordinate_approximate")
            ),
            "client_created_at": client_created_at,
            "status": MobileReport.Status.NEEDS_REVIEW,
            "location_review_status": (
                MobileReport.LocationReviewStatus.PENDING_BOUNDARY_VALIDATION
                if self.report_type == MobileReport.ReportType.ENDEMIC_FINDING
                else MobileReport.LocationReviewStatus.NOT_APPLICABLE
            ),
        }
        return payload, None

    def _create_report(self, payload):
        try:
            with transaction.atomic():
                report = MobileReport.objects.create(**payload)
            return report, False
        except IntegrityError:
            # Possible race: the same client_id reached the server twice.
            existing = MobileReport.objects.filter(
                client_id=payload["client_id"]
            ).first()
            if existing is None or existing.report_type != payload["report_type"]:
                raise
            return existing, True


class UnknownImageReportView(_MobileReportView):
    """Receive a low-confidence/unmatched image into the curator review queue."""

    report_type = MobileReport.ReportType.UNKNOWN_IMAGE

    @extend_schema(
        summary="Kirim citra flora yang belum dikenali untuk tinjauan kurator",
        request=MobileReportRequestSchemaSerializer,
        responses={
            201: MobileReportResponseSchemaSerializer,
            200: MobileReportResponseSchemaSerializer,
            400: OpenApiResponse(description="Data laporan tidak valid."),
            409: OpenApiResponse(description="ID laporan bertabrakan."),
            413: OpenApiResponse(description="Ukuran citra melebihi batas."),
        },
    )
    def post(self, request):
        payload, error = self._validate_common(request)
        if error is not None:
            return error
        try:
            report, duplicate = self._create_report(payload)
        except IntegrityError:
            return Response(
                {"error": "Laporan duplikat tidak dapat diproses."},
                status=status.HTTP_409_CONFLICT,
            )
        return Response(
            _mobile_report_payload(report, duplicate=duplicate),
            status=status.HTTP_200_OK if duplicate else status.HTTP_201_CREATED,
        )


class EndemicFindingReportView(_MobileReportView):
    """Receive a claimed endemic finding; it remains pending expert review."""

    report_type = MobileReport.ReportType.ENDEMIC_FINDING

    @extend_schema(
        summary="Kirim laporan temuan flora endemik untuk tinjauan kurator",
        request=MobileReportRequestSchemaSerializer,
        responses={
            201: MobileReportResponseSchemaSerializer,
            200: MobileReportResponseSchemaSerializer,
            400: OpenApiResponse(description="Data laporan tidak valid."),
            409: OpenApiResponse(description="ID laporan bertabrakan."),
            413: OpenApiResponse(description="Ukuran citra melebihi batas."),
        },
    )
    def post(self, request):
        payload, error = self._validate_common(request)
        if error is not None:
            return error
        if payload["ai_key"] is None:
            return Response(
                {"error": "ai_key wajib untuk laporan temuan endemik."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if payload["latitude"] is None or payload["longitude"] is None:
            return Response(
                {"error": "Koordinat wajib untuk laporan temuan endemik."},
                status=status.HTTP_400_BAD_REQUEST,
            )

        payload["species_metadata_verified"] = _verified_endemic_ai_key(
            payload["ai_key"]
        )
        # Do not infer outside_conservation from ForestPolygon: that model
        # represents forest condition/ecosystem polygons, not necessarily legal
        # conservation boundaries. Keep it NULL until an authoritative layer is configured.
        payload["outside_conservation"] = None

        try:
            report, duplicate = self._create_report(payload)
        except IntegrityError:
            return Response(
                {"error": "Laporan duplikat tidak dapat diproses."},
                status=status.HTTP_409_CONFLICT,
            )
        data = self._decorate_payload(
            _mobile_report_payload(report, duplicate=duplicate),
            report,
        )
        return Response(
            data, status=status.HTTP_200_OK if duplicate else status.HTTP_201_CREATED
        )


class GenericSightingView(_MobileReportView):
    """Terima citra flora generik untuk bahan pengembangan model AI.

    Berbeda dengan UnknownImageReportView, endpoint ini memastikan hasil
    identifikasi benar-benar menunjuk spesies yang ada di database. Laporan
    tetap berstatus NEEDS_REVIEW dan tidak pernah menjadi Observation
    publik, sehingga data pelatihan tidak mengotori peta keanekaragaman.
    """

    report_type = MobileReport.ReportType.GENERIC_SIGHTING

    def _resolve_species(self, ai_key, scientific_name: str):
        """Cari spesies berdasarkan ai_key, lalu scientific_name sebagai cadangan.

        Fallback ke nama ilmiah itu penting: kolom `ai_key` pada database
        belum terisi untuk sebagian besar spesies, sedangkan nama ilmiah
        selalu tersedia dari model on-device.
        """
        species = None

        if ai_key is not None:
            species = Species.objects.filter(ai_key=ai_key).first()

        if species is None and scientific_name:
            species = (
                Species.objects.filter(scientific_name__iexact=scientific_name)
                .order_by("id")
                .first()
            )
            if species is None:
                parts = scientific_name.split()
                if len(parts) >= 2:  # noqa: PLR2004
                    binomial = " ".join(parts[:2])
                    species = (
                        Species.objects.filter(scientific_name__istartswith=binomial)
                        .order_by("id")
                        .first()
                    )

        return species

    def _decorate_payload(self, data: dict, report) -> dict:
        data = dict(data)
        if report.species_id:
            species = report.species
            data.update(
                {
                    "species_id": species.pk,
                    "scientific_name": species.scientific_name,
                    "common_name": species.common_name or "",
                },
            )
        data["training_consent"] = report.training_consent
        return data

    @extend_schema(
        summary="Kirim citra flora generik untuk pengembangan model",
        description=(
            "Menerima citra flora yang hasil identifikasinya sudah ada di "
            "katalog server. Citra disimpan sebagai bahan pengembangan model "
            "on-device dan menunggu review kurator; tidak menjadi observasi "
            "terverifikasi dan tidak langsung tampil di peta publik. "
            "Jika spesies ternyata endemik, server menolak dengan 409 dan "
            "mengarah ke endpoint /api/v1/findings/."
        ),
        request=GenericSightingRequestSchemaSerializer,
        responses={
            201: GenericSightingResponseSchemaSerializer,
            200: GenericSightingResponseSchemaSerializer,
            400: OpenApiResponse(description="Data laporan tidak valid."),
            404: OpenApiResponse(
                description="Spesies hasil identifikasi tidak ada di database."
            ),
            409: OpenApiResponse(
                description="Spesies endemik harus dikirim ke /api/v1/findings/."
            ),
            413: OpenApiResponse(description="Ukuran citra melebihi batas."),
        },
    )
    def post(self, request):
        payload, error = self._validate_common(request)
        if error is not None:
            return error

        scientific_name = str(request.data.get("scientific_name") or "").strip()
        species = self._resolve_species(payload.get("ai_key"), scientific_name)

        if species is None:
            return Response(
                {"error": "Spesies hasil identifikasi tidak ditemukan di database."},
                status=status.HTTP_404_NOT_FOUND,
            )

        if species.type == Species.SpeciesType.ENDEMIC:
            return Response(
                {
                    "error": (
                        "Spesies endemik harus dikirim melalui /api/v1/findings/ "
                        "agar undergo review yang lebih ketat."
                    ),
                },
                status=status.HTTP_409_CONFLICT,
            )

        payload["species"] = species
        payload["species_metadata_verified"] = species.is_verified
        # JANGAN set payload["training_consent"] di sini. training_consent
        # adalah property pada model, bukan kolom, jadi tidak boleh
        # diteruskan ke MobileReport.objects.create(**payload). Nilai izin
        # pelatihan sudah tersimpan di payload["allow_training"].

        try:
            report, duplicate = self._create_report(payload)
        except IntegrityError:
            return Response(
                {"error": "Laporan duplikat tidak dapat diproses."},
                status=status.HTTP_409_CONFLICT,
            )

        data = self._decorate_payload(
            _mobile_report_payload(report, duplicate=duplicate),
            report,
        )
        return Response(
            data,
            status=status.HTTP_200_OK if duplicate else status.HTTP_201_CREATED,
        )
