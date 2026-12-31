from django.urls import path

from . import views

app_name = "mobile_review"

urlpatterns = [
    path(
        "unknown-images/",
        views.ReporterUnknownImageReportView.as_view(),
        name="unknown-images",
    ),
    path("findings/", views.ReporterEndemicFindingReportView.as_view(), name="findings"),
    path("sightings/", views.ReporterGenericSightingView.as_view(), name="sightings"),
]
