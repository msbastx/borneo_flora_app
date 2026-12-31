"""Endpoint laporan yang menyimpan identitas pelapor.

Setiap kelas mewarisi view milik app `api` apa adanya. Validasi, idempotensi,
dan penyimpanan laporan tetap dikerjakan kelas induk. Kelas di sini hanya
memeriksa `reporter_name` dan `reporter_email`, lalu menyimpannya sebagai
`ReportSubmitter` setelah laporan berhasil diterima.
"""

import re

from django.core.exceptions import ValidationError as DjangoValidationError
from django.core.validators import validate_email
from drf_spectacular.utils import OpenApiResponse
from drf_spectacular.utils import extend_schema
from rest_framework import status
from rest_framework.response import Response

from borneo_biodiversity_portal.apps.api.models import MobileReport
from borneo_biodiversity_portal.apps.api.serializers import GenericSightingResponseSchemaSerializer
from borneo_biodiversity_portal.apps.api.serializers import MobileReportResponseSchemaSerializer
from borneo_biodiversity_portal.apps.api.views import EndemicFindingReportView
from borneo_biodiversity_portal.apps.api.views import GenericSightingView
from borneo_biodiversity_portal.apps.api.views import UnknownImageReportView

from .models import ReportSubmitter
from .serializers import ReporterMobileReportRequestSerializer
from .serializers import ReporterSightingRequestSerializer

MAX_NAME_LENGTH = 120
# Angka 8 sampai 15 digit, boleh diawali "+". Spasi dan tanda "-" dibuang dulu.
PHONE_PATTERN = re.compile(r"^\+?[0-9]{8,15}$")


class ReporterInfoMixin:
    """Menyimpan nama dan email pelapor bersama laporan yang diterima."""

    def _reporter_fields(self, request):
        name = " ".join(str(request.data.get("reporter_name") or "").split())
        email = str(request.data.get("reporter_email") or "").strip().lower()
        phone = re.sub(r"[\s\-()]", "", str(request.data.get("reporter_phone") or ""))
        if phone and not PHONE_PATTERN.fullmatch(phone):
            return None, Response(
                {"error": "reporter_phone harus 8 sampai 15 digit angka."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if len(name) > MAX_NAME_LENGTH:
            return None, Response(
                {"error": f"reporter_name maksimal {MAX_NAME_LENGTH} karakter."},
                status=status.HTTP_400_BAD_REQUEST,
            )
        if email:
            try:
                validate_email(email)
            except DjangoValidationError:
                return None, Response(
                    {"error": "reporter_email tidak valid."},
                    status=status.HTTP_400_BAD_REQUEST,
                )
        return {"name": name, "email": email, "phone": phone}, None

    def post(self, request, *args, **kwargs):
        reporter, error = self._reporter_fields(request)
        if error is not None:
            return error

        response = super().post(request, *args, **kwargs)

        if response.status_code in (status.HTTP_200_OK, status.HTTP_201_CREATED):
            client_id = str(request.data.get("client_id") or "").strip()
            report = MobileReport.objects.filter(client_id=client_id).first()
            if report is not None and any(reporter.values()):
                # Pengiriman ulang (balasan 200) tidak menimpa data pelapor pertama.
                ReportSubmitter.objects.get_or_create(report=report, defaults=reporter)
        return response


_COMMON_ERRORS = {
    400: OpenApiResponse(description="Data laporan atau data pelapor tidak valid."),
    409: OpenApiResponse(description="ID laporan bertabrakan."),
    413: OpenApiResponse(description="Ukuran citra melebihi batas."),
}


class ReporterUnknownImageReportView(ReporterInfoMixin, UnknownImageReportView):
    @extend_schema(
        summary="Kirim citra flora tidak dikenali beserta identitas pelapor",
        request=ReporterMobileReportRequestSerializer,
        responses={
            201: MobileReportResponseSchemaSerializer,
            200: MobileReportResponseSchemaSerializer,
            **_COMMON_ERRORS,
        },
        tags=["reports"],
    )
    def post(self, request, *args, **kwargs):
        return super().post(request, *args, **kwargs)


class ReporterEndemicFindingReportView(ReporterInfoMixin, EndemicFindingReportView):
    @extend_schema(
        summary="Kirim temuan flora endemik beserta koordinat dan identitas pelapor",
        request=ReporterMobileReportRequestSerializer,
        responses={
            201: MobileReportResponseSchemaSerializer,
            200: MobileReportResponseSchemaSerializer,
            **_COMMON_ERRORS,
        },
        tags=["reports"],
    )
    def post(self, request, *args, **kwargs):
        return super().post(request, *args, **kwargs)


class ReporterGenericSightingView(ReporterInfoMixin, GenericSightingView):
    @extend_schema(
        summary="Kirim citra flora non-endemik untuk dataset beserta identitas pelapor",
        request=ReporterSightingRequestSerializer,
        responses={
            201: GenericSightingResponseSchemaSerializer,
            200: GenericSightingResponseSchemaSerializer,
            404: OpenApiResponse(description="Spesies tidak ada di database."),
            **_COMMON_ERRORS,
        },
        tags=["reports"],
    )
    def post(self, request, *args, **kwargs):
        return super().post(request, *args, **kwargs)
