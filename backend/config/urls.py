from allauth.socialaccount.providers.keycloak.views import (
    KeycloakOAuth2Adapter,
)
from dj_rest_auth.registration.views import SocialLoginView, VerifyEmailView
from django.conf import settings
from django.conf.urls.static import static
from django.contrib import admin
from django.urls import include, path, re_path, reverse_lazy
from django.views.generic.base import RedirectView
from drf_yasg import openapi
from drf_yasg.views import get_schema_view
from rest_framework import permissions
from rest_framework.routers import DefaultRouter

from metagrid.api_globus.views import (
    do_globus_reset_tokens,
    globus_download_request,
)
from metagrid.api_proxy.views import (
    do_citation,
    do_globus_auth,
    do_globus_logout,
    do_globus_search_endpoints,
    do_search,
    do_stac_search,
    do_status,
    do_wget,
    fetch_stac_aggregations,
    get_frontend_config,
    get_temp_storage,
    set_temp_storage,
)
from metagrid.cart.views import CartViewSet, SearchViewSet
from metagrid.observability.views import liveness, readiness
from metagrid.projects.views import ProjectsViewSet
from metagrid.users.views import UserCreateViewSet, UserViewSet


class LegacyRouter(DefaultRouter):
    """
    Custom router that allows multiple viewsets with the same basename.
    This maintains backward compatibility with the existing URL structure
    where UserViewSet and UserCreateViewSet both use basename='user'.
    """

    def is_already_registered(self, _basename):
        """Override to allow duplicate basenames for user viewsets."""
        return False


router = LegacyRouter()
router.register(r"users", UserViewSet, basename="user")
router.register(r"users", UserCreateViewSet, basename="user")
router.register(r"projects", ProjectsViewSet)
router.register(r"carts/datasets", CartViewSet)
router.register(r"carts/searches", SearchViewSet)

admin_path = settings.ADMIN_URL.strip("/")


class KeycloakLogin(SocialLoginView):
    """Keycloak social authentication view for dj-rest-auth
    https://dj-rest-auth.readthedocs.io/en/latest/installation.html#social-authentication-optional
    """

    adapter_class = KeycloakOAuth2Adapter


urlpatterns = [
    path(
        admin_path,
        RedirectView.as_view(url=f"/{admin_path}/", permanent=False),
    ),
    path(f"{admin_path}/", admin.site.urls),
    path("api/v1/", include(router.urls)),
    # the 'api-root' from django rest-frameworks default router
    # http://www.django-rest-framework.org/api-guide/routers/#defaultrouter
    re_path(
        r"^$",
        RedirectView.as_view(url=reverse_lazy("api-root"), permanent=False),
    ),
    # social_auth
    path("", include("social_django.urls", namespace="social")),
    path("proxy/globus-logout/", do_globus_logout, name="globus-logout"),
    path("proxy/globus-auth/", do_globus_auth, name="globus-auth"),
    path(
        "proxy/globus-reset-tokens/",
        do_globus_reset_tokens,
        name="globus_reset_tokens",
    ),
    path(
        "proxy/globus-search-endpoints/",
        do_globus_search_endpoints,
        name="globus-search-endpoints",
    ),
    # all-auth
    path("accounts/", include("allauth.urls"), name="socialaccount_signup"),
    # dj-rest-auth
    re_path(r"^dj-rest-auth/", include("dj_rest_auth.urls")),
    path("proxy/search", do_search, name="do-search"),
    path("proxy/stac/search", do_stac_search, name="do-stac-search"),
    path(
        "proxy/stac/aggregations",
        fetch_stac_aggregations,
        name="fetch-stac-aggregations",
    ),
    path("proxy/citation", do_citation, name="do-citation"),
    path("proxy/wget", do_wget, name="do-wget"),
    path("proxy/status", do_status, name="do-status"),
    path(
        "dj-rest-auth/keycloak", KeycloakLogin.as_view(), name="keycloak_login"
    ),
    path("tempStorage/get", get_temp_storage, name="temp_storage_get"),
    path("tempStorage/set", set_temp_storage, name="temp_storage_set"),
    path("globus/transfer", globus_download_request, name="globus_transfer"),
    path("frontend-config.js", get_frontend_config, name="frontend_config"),
    path("liveness", liveness, name="liveness"),
    path("readiness", readiness, name="readiness"),
    re_path(
        r"^account-confirm-email/",
        VerifyEmailView.as_view(),
        name="account_email_verification_sent",
    ),
    re_path(
        r"^account-confirm-email/(?P<key>[-:\w]+)/$",
        VerifyEmailView.as_view(),
        name="account_confirm_email",
    ),
] + static(settings.MEDIA_URL, document_root=settings.MEDIA_ROOT)

# drf-yasg configuration
# https://drf-yasg.readthedocs.io/en/stable/readme.html#quickstart
schema_view = get_schema_view(
    openapi.Info(
        title="Snippets API",
        default_version="v1",
        description="Test description",
        terms_of_service="https://www.google.com/policies/terms/",
        contact=openapi.Contact(email="contact@snippets.local"),
        license=openapi.License(name="BSD License"),
    ),
    public=True,
    permission_classes=(permissions.AllowAny,),
)

urlpatterns += [
    re_path(
        r"^swagger(?P<format>\.json|\.yaml)$",
        schema_view.without_ui(cache_timeout=0),
        name="schema-json",
    ),
    re_path(
        r"^swagger/$",
        schema_view.with_ui("swagger", cache_timeout=0),
        name="schema-swagger-ui",
    ),
    re_path(
        r"^redoc/$",
        schema_view.with_ui("redoc", cache_timeout=0),
        name="schema-redoc",
    ),
]
