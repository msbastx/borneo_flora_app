from django.apps import AppConfig


class ApiConfig(AppConfig):
    default_auto_field = "django.db.models.BigAutoField"
    name = "borneo_biodiversity_portal.apps.api"
    label = "api"
    verbose_name = "REST API (mobile)"
