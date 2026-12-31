"""Skema dokumentasi endpoint laporan berpelapor.

Hanya menambah dua kolom ke skema milik app `api`, tanpa mengubah aslinya.
"""

from rest_framework import serializers

from borneo_biodiversity_portal.apps.api.serializers import GenericSightingRequestSchemaSerializer
from borneo_biodiversity_portal.apps.api.serializers import MobileReportRequestSchemaSerializer


class _ReporterFieldsMixin(serializers.Serializer):
    reporter_name = serializers.CharField(required=False, allow_blank=True, max_length=120)
    reporter_email = serializers.EmailField(required=False, allow_blank=True)
    reporter_phone = serializers.CharField(required=False, allow_blank=True, max_length=20)


class ReporterMobileReportRequestSerializer(
    _ReporterFieldsMixin, MobileReportRequestSchemaSerializer
):
    pass


class ReporterSightingRequestSerializer(
    _ReporterFieldsMixin, GenericSightingRequestSchemaSerializer
):
    pass
