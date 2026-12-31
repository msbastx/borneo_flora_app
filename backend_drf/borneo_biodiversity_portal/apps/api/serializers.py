from drf_spectacular.utils import extend_schema_field
from rest_framework import serializers

from borneo_biodiversity_portal.apps.gis.models import Observation
from borneo_biodiversity_portal.apps.repository.models import PopulationEstimate
from borneo_biodiversity_portal.apps.repository.models import Species

# select_related chain untuk seluruh hierarki taksonomi sebuah spesies.
TAXONOMY_SELECT = "genus__family__order__class_field__phylum_division__kingdom"


def _class_name(species) -> str:
    try:
        return species.genus.family.order.class_field.name
    except AttributeError:
        return "Unknown"


def _kingdom_name(species) -> str:
    try:
        return species.genus.family.order.class_field.phylum_division.kingdom.name
    except AttributeError:
        return "Unknown"


class TaxonomySerializer(serializers.Serializer):
    kingdom = serializers.CharField()
    phylum_division = serializers.CharField()
    class_name = serializers.CharField()
    order = serializers.CharField()
    family = serializers.CharField()
    genus = serializers.CharField()


class LocationSerializer(serializers.Serializer):
    id = serializers.IntegerField()
    name = serializers.CharField()
    provinsi = serializers.CharField()


class DistributionSerializer(serializers.Serializer):
    observation_count = serializers.IntegerField()
    recorded_individuals_total = serializers.IntegerField()
    latest_observation_year = serializers.IntegerField(allow_null=True)
    locations = LocationSerializer(many=True)


class PopulationEstimateSerializer(serializers.ModelSerializer):
    kabupaten_id = serializers.IntegerField(source="city_id")
    kabupaten = serializers.CharField(source="city.name")
    provinsi = serializers.CharField(source="city.provinsi.name")

    class Meta:
        model = PopulationEstimate
        fields = ["kabupaten_id", "kabupaten", "provinsi", "estimate"]


class SpeciesListSerializer(serializers.ModelSerializer):
    """Representasi ringkas spesies untuk daftar katalog."""

    image = serializers.ImageField(read_only=True, allow_null=True)
    iucn_label = serializers.CharField(source="get_iucn_display", read_only=True)
    type_label = serializers.CharField(source="get_type_display", read_only=True)
    p106_label = serializers.CharField(source="get_p106_display", read_only=True)
    kingdom = serializers.SerializerMethodField()
    class_name = serializers.SerializerMethodField()

    class Meta:
        model = Species
        fields = [
            "id",
            "scientific_name",
            "common_name",
            "image",
            "kingdom",
            "class_name",
            "iucn",
            "iucn_label",
            "type",
            "type_label",
            "p106",
            "p106_label",
            "is_verified",
        ]

    def get_kingdom(self, obj) -> str:
        return _kingdom_name(obj)

    def get_class_name(self, obj) -> str:
        return _class_name(obj)


class SpeciesDetailSerializer(SpeciesListSerializer):
    """Representasi lengkap spesies untuk halaman detail."""

    cites_label = serializers.CharField(source="get_cites_display", read_only=True)
    cites_description = serializers.CharField(read_only=True)
    taxonomy = serializers.SerializerMethodField()
    distribution = serializers.SerializerMethodField()
    population_estimates = serializers.SerializerMethodField()

    class Meta(SpeciesListSerializer.Meta):
        fields = [
            *SpeciesListSerializer.Meta.fields,
            "description",
            "notes",
            "source",
            "ai_key",
            "cites",
            "cites_label",
            "cites_description",
            "taxonomy",
            "distribution",
            "population_estimates",
            "created_at",
            "updated_at",
        ]

    @extend_schema_field(TaxonomySerializer)
    def get_taxonomy(self, obj) -> dict:
        genus = obj.genus
        family = genus.family
        order = family.order
        cls = order.class_field
        phylum = cls.phylum_division
        return {
            "kingdom": phylum.kingdom.name,
            "phylum_division": phylum.name,
            "class_name": cls.name,
            "order": order.name,
            "family": family.name,
            "genus": genus.name,
        }

    @extend_schema_field(DistributionSerializer)
    def get_distribution(self, obj) -> dict:
        locations = obj.recorded_locations.select_related("provinsi")
        return {
            "observation_count": obj.observations.count(),
            "recorded_individuals_total": obj.recorded_individuals_total,
            "latest_observation_year": obj.latest_observation_year,
            "locations": [
                {"id": kab.pk, "name": kab.name, "provinsi": kab.provinsi.name}
                for kab in locations
            ],
        }

    @extend_schema_field(PopulationEstimateSerializer(many=True))
    def get_population_estimates(self, obj) -> list:
        estimates = obj.population_estimates.select_related("city__provinsi").order_by(
            "city__provinsi__name",
            "city__name",
        )
        return PopulationEstimateSerializer(estimates, many=True).data


class MapSpeciesSerializer(serializers.ModelSerializer):
    """Spesies untuk peta. Membutuhkan anotasi `observation_count`."""

    observation_count = serializers.IntegerField(read_only=True)
    class_name = serializers.SerializerMethodField()
    iucn_label = serializers.CharField(source="get_iucn_display", read_only=True)

    class Meta:
        model = Species
        fields = [
            "id",
            "scientific_name",
            "common_name",
            "class_name",
            "iucn",
            "iucn_label",
            "observation_count",
        ]

    def get_class_name(self, obj) -> str:
        return _class_name(obj)


class ObservationSerializer(serializers.ModelSerializer):
    species_id = serializers.IntegerField(read_only=True)
    lat = serializers.FloatField(source="point.y", read_only=True)
    lng = serializers.FloatField(source="point.x", read_only=True)

    class Meta:
        model = Observation
        fields = ["id", "species_id", "lat", "lng", "date", "count", "source_method"]


class MobileReportRequestSchemaSerializer(serializers.Serializer):
    client_id = serializers.CharField(max_length=64)
    image = serializers.ImageField()
    ai_key = serializers.IntegerField(required=False, allow_null=True)
    confidence = serializers.FloatField(required=False, allow_null=True)
    model_version = serializers.CharField(required=False, allow_blank=True)
    allow_training = serializers.BooleanField(required=False)
    latitude = serializers.FloatField(required=False, allow_null=True)
    longitude = serializers.FloatField(required=False, allow_null=True)
    coordinate_approximate = serializers.BooleanField(required=False)
    created_at = serializers.DateTimeField(required=False, allow_null=True)


class MobileReportResponseSchemaSerializer(serializers.Serializer):
    status = serializers.CharField()
    review_status = serializers.CharField()
    report_type = serializers.CharField()
    client_id = serializers.CharField()
    image_url = serializers.URLField(allow_null=True)
    ai_key = serializers.IntegerField(allow_null=True)
    confidence = serializers.FloatField(allow_null=True)
    model_version = serializers.CharField(allow_blank=True)
    allow_training = serializers.BooleanField()
    latitude = serializers.FloatField(allow_null=True)
    longitude = serializers.FloatField(allow_null=True)
    coordinate_approximate = serializers.BooleanField()
    species_metadata_verified = serializers.BooleanField()
    outside_conservation = serializers.BooleanField(allow_null=True)
    location_review_status = serializers.CharField()
    created_at = serializers.DateTimeField(allow_null=True)
    received_at = serializers.DateTimeField()
    duplicate = serializers.BooleanField()
    message = serializers.CharField()


class GenericSightingRequestSchemaSerializer(serializers.Serializer):
    client_id = serializers.CharField(max_length=64)
    image = serializers.ImageField()
    ai_key = serializers.IntegerField(required=False, allow_null=True)
    scientific_name = serializers.CharField(required=False, allow_blank=True)
    confidence = serializers.FloatField(required=False, allow_null=True)
    model_version = serializers.CharField(required=False, allow_blank=True)
    allow_training = serializers.BooleanField(required=False)
    latitude = serializers.FloatField(required=False, allow_null=True)
    longitude = serializers.FloatField(required=False, allow_null=True)
    coordinate_approximate = serializers.BooleanField(required=False)
    created_at = serializers.DateTimeField(required=False, allow_null=True)


class GenericSightingResponseSchemaSerializer(serializers.Serializer):
    status = serializers.CharField()
    review_status = serializers.CharField()
    report_type = serializers.CharField()
    client_id = serializers.CharField()
    image_url = serializers.URLField(allow_null=True)
    species_id = serializers.IntegerField(allow_null=True)
    scientific_name = serializers.CharField(allow_blank=True)
    common_name = serializers.CharField(allow_blank=True)
    ai_key = serializers.IntegerField(allow_null=True)
    confidence = serializers.FloatField(allow_null=True)
    model_version = serializers.CharField(allow_blank=True)
    allow_training = serializers.BooleanField()
    training_consent = serializers.BooleanField()
    latitude = serializers.FloatField(allow_null=True)
    longitude = serializers.FloatField(allow_null=True)
    coordinate_approximate = serializers.BooleanField()
    species_metadata_verified = serializers.BooleanField()
    location_review_status = serializers.CharField()
    created_at = serializers.DateTimeField(allow_null=True)
    received_at = serializers.DateTimeField()
    duplicate = serializers.BooleanField()
    message = serializers.CharField()
