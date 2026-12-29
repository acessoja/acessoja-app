"""Read-only resolution of namespaced public establishment identities."""
import re

from django.http import Http404
from drf_spectacular.utils import PolymorphicProxySerializer, extend_schema
from rest_framework.exceptions import ValidationError
from rest_framework.permissions import AllowAny
from rest_framework.views import APIView

from .catalog_models import CatalogPOI
from .catalog_views import CatalogDetailAPIView
from .catalog_serializers import CatalogPlaceSerializer
from .models import Local
from .serializers import LocalSerializer
from acessoja.api_schema import ErroSerializer
from .views import LocalViewSet


class PublicPlaceAPIView(APIView):
    permission_classes = [AllowAny]
    authentication_classes = []

    @extend_schema(
        tags=["Locais"],
        summary="Resolver identidade pública de estabelecimento sem cadastro",
        responses={
            200: PolymorphicProxySerializer(
                component_name="PublicPlace",
                serializers=[LocalSerializer, CatalogPlaceSerializer],
                resource_type_field_name=None,
            ),
            400: ErroSerializer,
            404: ErroSerializer,
        },
    )
    def get(self, request, identity):
        if request.query_params or not re.fullmatch(
            r"(?:local:[1-9][0-9]{0,18}|osm:(?:node|way|relation):[1-9][0-9]{0,18})", identity
        ):
            raise ValidationError({"code": "invalid_place_link"})
        if identity.startswith("local:"):
            local_id = int(identity.split(":")[1])
        else:
            poi = CatalogPOI.objects.filter(external_id=identity).first()
            local_id = Local.objects.filter(osm_id=identity).values_list("pk", flat=True).first()
            if local_id is None and poi:
                local_id = poi.local_id
            if local_id is None:
                if poi is None:
                    raise Http404
                # Reuse the active, moderated public catalog projection. No import.
                return CatalogDetailAPIView.as_view(authentication_classes=[])(request._request, poi_id=poi.pk)
        # Reuse the public detail projection, without personal authentication.
        return LocalViewSet.as_view({"get": "retrieve"}, authentication_classes=[])(
            request._request, pk=local_id
        )
