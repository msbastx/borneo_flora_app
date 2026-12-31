# Excerpt of config/urls.py (lines 35-36) in biodiversitas_borneo, branch feat/mobile-api, commit 9b145bb.
# Shows where the mobile REST API is mounted in the portal.

    path("api/v1/reports/", include("borneo_biodiversity_portal.apps.mobile_review.urls")),
    path("api/v1/", include("borneo_biodiversity_portal.apps.api.urls")),
