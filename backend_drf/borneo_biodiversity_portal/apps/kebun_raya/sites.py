"""Panel admin khusus Kebun Raya.

Panel ini adalah admin site kedua, terpisah dari admin portal (`admin.site`).
Tampilannya memakai Unfold dengan konfigurasi sendiri (`UNFOLD_KEBUN_RAYA`).
Yang boleh masuk hanya akun yang terdaftar sebagai staf kebun raya aktif,
ditambah superuser portal. Akun staf tidak perlu `is_staff`, sehingga staf
kebun raya tidak bisa membuka admin portal.
"""

from django.contrib.auth import REDIRECT_FIELD_NAME
from django.core.exceptions import ValidationError
from django.urls import reverse
from unfold.forms import AuthenticationForm
from unfold.sites import UnfoldAdminSite

from .models import gardens_for


def can_use_panel(user):
    return bool(
        user and user.is_active and user.is_authenticated and gardens_for(user).exists()
    )


class KebunRayaLoginForm(AuthenticationForm):
    error_messages = {
        **AuthenticationForm.error_messages,
        "not_garden_staff": (
            "Akun ini belum terdaftar sebagai staf kebun raya. Hubungi admin portal."
        ),
    }

    def confirm_login_allowed(self, user):
        # Tidak memanggil versi admin bawaan yang mewajibkan `is_staff`.
        if not user.is_active:
            raise ValidationError(self.error_messages["inactive"], code="inactive")
        if not can_use_panel(user):
            raise ValidationError(
                self.error_messages["not_garden_staff"],
                code="not_garden_staff",
            )


class KebunRayaAdminSite(UnfoldAdminSite):
    settings_name = "UNFOLD_KEBUN_RAYA"
    site_header = "Panel Kebun Raya"
    site_title = "Panel Kebun Raya"
    index_title = "Pemantauan laporan"
    index_template = "kebun_raya/admin/index.html"
    login_form = KebunRayaLoginForm
    enable_nav_sidebar = True

    def __init__(self, name="kebun_raya"):
        super().__init__(name)
        # UnfoldAdminSite memakai form login dari konfigurasi bila diisi.
        # Panel ini selalu memakai form yang memeriksa keanggotaan staf.
        self.login_form = KebunRayaLoginForm

    def has_permission(self, request):
        return can_use_panel(request.user)

    def login(self, request, extra_context=None):
        # Template login Unfold tidak mengirim field `next`. Tanpa ini, login
        # langsung di /kebun-raya/login/ diarahkan ke beranda portal.
        if (
            REDIRECT_FIELD_NAME not in request.GET
            and REDIRECT_FIELD_NAME not in request.POST
        ):
            request.GET = request.GET.copy()
            request.GET[REDIRECT_FIELD_NAME] = reverse(f"{self.name}:index")
        return super().login(request, extra_context)


kebun_raya_site = KebunRayaAdminSite()
