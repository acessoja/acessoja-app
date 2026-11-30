import math
from django.db import transaction
from usuarios.account_services import locked_request_user
from django.db.models import Q, Exists, OuterRef, Subquery
from drf_spectacular.utils import OpenApiExample, OpenApiParameter, extend_schema, extend_schema_view
from rest_framework import viewsets
from rest_framework.decorators import action
from rest_framework.response import Response
from rest_framework.exceptions import PermissionDenied, ValidationError
from rest_framework.permissions import BasePermission, IsAuthenticated, SAFE_METHODS
from .models import Local, VisitaRecente
from .discovery import DiscoveryOptions, OPTIONS
from .serializers import ArrivalRequestSerializer, LocalSerializer, VisitaRecenteSerializer
from acessoja.accessibility_catalog import catalog
from .accessibility import matching_resources, parse_filters, presence_count
from .accessibility_serializers import ResourceCatalogSerializer
from .services.accessibility import (
    local_accessibility,
    populate_accessibility_context,
    populate_accessibility_filter_context,
)


class LocalWritePermission(BasePermission):
    def has_permission(self, request, view):
        return request.method in SAFE_METHODS or (
            request.user.is_authenticated
            and (request.method == "POST" or (request.user.is_staff and request.user.is_superuser))
        )


@extend_schema(tags=["Locais"])
class LocalViewSet(viewsets.ModelViewSet):
    queryset = Local.objects.all()
    serializer_class = LocalSerializer
    permission_classes = [LocalWritePermission]

    def get_queryset(self):
        from evidencias.query_projection import annotate_quality

        return annotate_quality(self.queryset).order_by("id_local")

    @extend_schema(
        summary="Consultar locais com estados explícitos e filtros AND",
        description="Categorias e origens combinam por OR; todos os recursos são exigidos (AND). "
        "Desconhecimento é opcional; ausência, divergência, não aplicabilidade "
        "e acesso parcial são excluídos. "
        "Booleanos legados continuam na resposta, sem comprovar presença ou ausência.",
        parameters=[
            *[
                OpenApiParameter(key, str, description=description)
                for key, description in [
                    ("paginated", "true: count/next/previous/results; false: lista legada (padrão)."),
                    ("page", "Inteiro positivo."),
                    ("page_size", "1..50; padrão 20."),
                    ("ordering", "name, proximity (exige origem), rating; ordena antes de paginar."),
                    ("origin_lat", "Latitude da origem; não persistida."),
                    ("origin_lon", "Longitude da origem."),
                    ("bbox", "sul,oeste,norte,leste; opcional; aceita antimeridiano."),
                ]
            ],
            OpenApiParameter("combinacao_recursos", str, description="todos (padrão) ou qualquer."),
            OpenApiParameter(
                "modo_recursos",
                str,
                description="filtrar (padrão) ou priorizar; priorizar não aceita combinação/unknown.",
            ),
            OpenApiParameter("subcategorias", str, description="IDs filhos do catálogo; pais omitidos são derivados."),
            OpenApiParameter("recursos", str, description="IDs do catálogo separados por vírgula (AND)."),
            OpenApiParameter("categorias", str, description="Categorias separadas por vírgula (OR)."),
            OpenApiParameter(
                "origens", str, description="acessoja,openstreetmap (OR); este endpoint só lista cadastrados."
            ),
            OpenApiParameter(
                "incluir_desconhecidos", bool, description="Padrão false. Só admite unknown adicionalmente."
            ),
            OpenApiParameter("search", str, description="Nome ou endereço; máximo 180 caracteres."),
        ],
        responses={
            200: {
                "oneOf": [
                    {"type": "array", "items": {"$ref": "#/components/schemas/Local"}},
                    {
                        "type": "object",
                        "required": ["count", "next", "previous", "results"],
                        "properties": {
                            "count": {"type": "integer"},
                            "next": {"type": "string", "nullable": True},
                            "previous": {"type": "string", "nullable": True},
                            "results": {"type": "array", "items": {"$ref": "#/components/schemas/Local"}},
                        },
                    },
                ]
            }
        },
        examples=[
            OpenApiExample(
                "Recursos informados",
                response_only=True,
                value={
                    "accessibility_information": {},
                    "accessibility": {
                        "rampa_acesso": {
                            "state": "unknown",
                            "evidence": [],
                            "community_state": "not_evaluated",
                            "legacy_not_comparable": 0,
                        }
                    },
                    "missing_resources": [],
                },
            )
        ],
    )
    def list(self, request, *args, **kwargs):
        try:
            options = DiscoveryOptions(request.query_params)
            filters = parse_filters(
                {key: request.query_params[key] for key in request.query_params if key not in OPTIONS}
            )
        except ValueError as exc:
            raise ValidationError({"filters": str(exc)}) from None
        # Reject repeated parameters rather than silently accepting the last value.
        if any(len(request.query_params.getlist(key)) != 1 for key in request.query_params):
            raise ValidationError({"filters": "Envie cada parâmetro uma vez; listas usam vírgula."})
        # A plain, name/proximity-sorted page does not need evidence from every
        # place.  Select the page from the cheap place rows first, then build
        # its accessibility context.  Evidence filters, personalized rating
        # order, and subcategory resolution still use the full-set path below
        # because their semantics depend on information from every candidate.
        page_can_be_selected_early = (
            options.paginated
            and not filters["resources"]
            and filters["mode"] == "filtrar"
            and options.ordering in ("name", "proximity")
            and not filters["subcategories"]
        )
        # Accessibility filters need the complete candidate set to preserve
        # their count, ranking and ordering semantics.  They do not need the
        # correlated JSONB evidence projection: populate_accessibility_context
        # can load the same public evidence set in batches for plain Local rows.
        # Keep get_queryset() unchanged for detail and other API consumers.
        use_batch_evidence = bool(filters["resources"] or filters["subcategories"] or filters["mode"] == "priorizar")
        qs = self.queryset.all() if page_can_be_selected_early or use_batch_evidence else self.get_queryset()
        if filters["categories"]:
            qs = qs.filter(categoria__in=filters["categories"])
        if filters["search"]:
            qs = qs.filter(Q(nome__icontains=filters["search"]) | Q(endereco__icontains=filters["search"]))
        if filters["sources"] == ["openstreetmap"]:
            from .catalog_models import CatalogEntry, CatalogScope

            editions = CatalogEntry.objects.filter(
                batch_id__in=Subquery(
                    CatalogScope.objects.filter(active_batch__isnull=False).values("active_batch_id")
                ),
                poi__local_id=OuterRef("pk"),
            )
            qs = qs.annotate(has_catalog=Exists(editions)).filter(
                Q(has_catalog=True) | (Q(osm_id__isnull=False) & ~Q(osm_id=""))
            )
        if page_can_be_selected_early:
            candidates = [local for local in qs if options.contains(local)]
            rows = options.order(candidates, self.get_serializer_context())
            context = self.get_serializer_context()
            context["missing_resources"] = {}

            def serialize_page(page):
                populate_accessibility_context(page, context)
                return self.get_serializer(page, many=True, context=context).data

            response = options.response(rows, request, serialize_page)
            response["Cache-Control"] = "private, no-store"
            response["Vary"] = "Authorization, Cookie"
            return response
        from .services.categories import matches_category

        locals_ = [local for local in qs if options.contains(local)]
        paged_resource_filter = options.paginated and bool(filters["resources"])
        context = (
            populate_accessibility_filter_context(locals_, self.get_serializer_context(), filters["resources"])
            if paged_resource_filter
            else populate_accessibility_context(locals_, self.get_serializer_context())
        )
        context["missing_resources"] = {}
        matched = []
        for local in locals_:
            if not matches_category(
                local.categoria,
                context["resolved_subcategories"][local.pk],
                filters["categories"],
                filters["subcategories"],
            ):
                continue
            accepted, missing = matching_resources(
                local_accessibility(local, context),
                filters["resources"],
                filters["include_unknown"],
                filters["combination"],
                filters["mode"],
            )
            if accepted:
                matched.append(local)
                context["missing_resources"][local.pk] = missing
        rows = options.order(matched, context)
        if filters["mode"] == "priorizar":
            rows.sort(key=lambda local: -presence_count(local_accessibility(local, context), filters["resources"]))

        if paged_resource_filter:
            def serialize_page(page):
                page_context = self.get_serializer_context()
                page_context["missing_resources"] = {
                    local.pk: context["missing_resources"].get(local.pk, []) for local in page
                }
                populate_accessibility_context(page, page_context)
                return self.get_serializer(page, many=True, context=page_context).data
        else:
            def serialize_page(page):
                return self.get_serializer(page, many=True, context=context).data

        response = options.response(
            rows, request, serialize_page
        )
        response["Cache-Control"] = "private, no-store"
        response["Vary"] = "Authorization, Cookie"
        return response

    @extend_schema(summary="Catálogo compartilhado de recursos", responses=ResourceCatalogSerializer)
    @action(detail=False, methods=["get"], url_path="recursos")
    def resources(self, request):
        return Response(catalog())


@extend_schema(
    tags=["Visitas"], description="Histórico privado do próprio usuário. Chegada declarada por GPS, não verificada."
)
@extend_schema_view(create=extend_schema(request=ArrivalRequestSerializer))
class VisitaRecenteViewSet(viewsets.ModelViewSet):
    queryset = VisitaRecente.objects.all()
    serializer_class = VisitaRecenteSerializer
    permission_classes = [IsAuthenticated]
    http_method_names = ["get", "post", "delete", "head", "options"]

    def initial(self, request, *args, **kwargs):
        super().initial(request, *args, **kwargs)
        if set(request.query_params) - {"format"}:
            raise ValidationError("A identidade da conta vem exclusivamente da sessão autenticada.")

    def get_queryset(self):
        return self.queryset.filter(user=self.request.user)

    @transaction.atomic
    def perform_create(self, serializer):
        user = locked_request_user(self.request)
        if not user.historico_visivel or not user.compartilhar_localizacao:
            raise PermissionDenied("Registro de chegada desativado nas preferências.")
        local = serializer.validated_data["local"]
        data = self.request.data
        try:
            lat, lon, accuracy = (float(data[k]) for k in ["latitude", "longitude", "accuracy"])
            if not all(math.isfinite(x) for x in [lat, lon, accuracy]) or abs(lat) > 90 or abs(lon) > 180:
                raise ValueError
            if not 0 < accuracy <= 50 or local.latitude is None or local.longitude is None:
                raise ValueError
            dlat = math.radians(local.latitude - lat)
            dlon = math.radians(local.longitude - lon)
            a = (
                math.sin(dlat / 2) ** 2
                + math.cos(math.radians(lat)) * math.cos(math.radians(local.latitude)) * math.sin(dlon / 2) ** 2
            )
            meters = 6371000 * 2 * math.asin(min(1, math.sqrt(a)))
            if meters > 50:
                raise ValueError
        except (KeyError, ValueError, TypeError):
            raise ValidationError("Chegada exige coordenadas próximas e GPS preciso.")
        serializer.save(user=user, arrival_confirmed=True)

    @extend_schema(request=None, responses={204: None}, summary="Apagar somente minhas visitas guardadas")
    @action(detail=False, methods=["delete"], url_path="limpar")
    def clear_own(self, request):
        if request.data or set(request.query_params) - {"format"}:
            raise ValidationError("A conta vem exclusivamente da autenticação.")
        with transaction.atomic():
            user = locked_request_user(request)
            VisitaRecente.objects.filter(user=user).delete()
        return Response(status=204)
