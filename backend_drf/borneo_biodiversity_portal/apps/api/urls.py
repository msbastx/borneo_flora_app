from django.urls import include
from django.urls import path
from drf_spectacular.views import SpectacularAPIView
from drf_spectacular.views import SpectacularSwaggerView
from rest_framework.routers import SimpleRouter

from . import views

app_name = "api"

router = SimpleRouter()
router.register("species", views.SpeciesViewSet, basename="species")

urlpatterns = [
    path("", include(router.urls)),
    # Peta distribusi
    path("map/regions/", views.RegionListView.as_view(), name="map-regions"),
    path(
        "map/regions/<int:pk>/species/",
        views.RegionSpeciesView.as_view(),
        name="map-region-species",
    ),
    path(
        "map/regions/<int:pk>/subregions/",
        views.RegionSubregionsView.as_view(),
        name="map-region-subregions",
    ),
    path("map/species/", views.MapSpeciesListView.as_view(), name="map-species"),
    path(
        "map/observations/",
        views.ObservationListView.as_view(),
        name="map-observations",
    ),
    path("map/forests/", views.ForestListView.as_view(), name="map-forests"),
    # Reporting
    path(
        "unknown-images/", views.UnknownImageReportView.as_view(), name="unknown-images"
    ),
    path("findings/", views.EndemicFindingReportView.as_view(), name="findings"),
    # Dokumentasi OpenAPI
    path("schema/", SpectacularAPIView.as_view(), name="schema"),
    path("docs/", SpectacularSwaggerView.as_view(url_name="api:schema"), name="docs"),
    path("sightings/", views.GenericSightingView.as_view(), name="sightings"),
]
