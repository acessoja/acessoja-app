"""Private visit preparation. Dates/times are local wall time at the venue, not reminders."""
from django.contrib.auth import get_user_model
from django.db import transaction
from django.utils.decorators import method_decorator
from django.views.decorators.cache import never_cache
from rest_framework import serializers, viewsets
from rest_framework.exceptions import APIException, ValidationError
from rest_framework.pagination import PageNumberPagination
from rest_framework.permissions import IsAuthenticated
from rest_framework.response import Response
from acessoja.accessibility_catalog import CATALOG_VERSION, RESOURCE_IDS
from locais.models import Local
from locais.services.accessibility import populate_accessibility_filter_context
from .models import PlanoVisita
from .serializers import StrictPositiveId


class PlanConflict(APIException):
    status_code = 409
    default_detail = "O plano mudou. Recarregue antes de salvar."


class ChecklistItem(serializers.Serializer):
    texto = serializers.CharField(max_length=240)
    feito = serializers.BooleanField()

    def to_internal_value(self, data):
        if not isinstance(data, dict) or set(data) != {"texto", "feito"} or not isinstance(data["feito"], bool):
            raise serializers.ValidationError({"detail": "Informe texto e feito."})
        return super().to_internal_value(data)


class PlanPagination(PageNumberPagination):
    page_size = 20


class PlanSerializer(serializers.ModelSerializer):
    pendencias_essenciais = serializers.SerializerMethodField()
    local = serializers.PrimaryKeyRelatedField(queryset=Local.objects.all(), pk_field=StrictPositiveId(min_value=1))
    nome = serializers.CharField(source="local.nome", read_only=True)
    checklist = ChecklistItem(many=True, max_length=40, required=False)
    recursos = serializers.ListField(child=serializers.CharField(max_length=80), max_length=100, required=False)
    essenciais = serializers.ListField(child=serializers.CharField(max_length=80), max_length=100, required=False)
    revisao = serializers.IntegerField(min_value=1, required=False)

    class Meta:
        model = PlanoVisita
        fields = [
            "id", "local", "nome", "data", "horario", "recursos", "essenciais", "checklist", "origem",
            "catalog_version", "estado", "revisao", "atualizado_em", "pendencias_essenciais",
        ]
        read_only_fields = ["id", "nome", "atualizado_em", "catalog_version"]

    def get_pendencias_essenciais(self, obj) -> int:
        key = (obj.local_id, self.context["request"].user.pk)
        if key not in self.context.get("accessibility_states", {}):
            populate_accessibility_filter_context([obj.local], self.context, obj.essenciais)
        information = self.context.get("accessibility_states", {}).get(key, {})
        return sum(information.get(key, {}).get("state", "unknown") != "presence_reported" for key in obj.essenciais)

    def to_internal_value(self, data):
        readonly = {"id", "nome", "atualizado_em", "catalog_version", "pendencias_essenciais"}
        if not isinstance(data, dict) or set(data) - set(self.fields) or set(data) & readonly:
            raise serializers.ValidationError({"detail": "Campos não permitidos."})
        if "revisao" in data and (isinstance(data["revisao"], bool) or not isinstance(data["revisao"], int)):
            raise serializers.ValidationError({"revisao": "Informe uma revisão inteira."})
        return super().to_internal_value(data)

    def validate(self, attrs):
        current = self.instance
        resources = attrs.get("recursos", current.recursos if current else [])
        essentials = attrs.get("essenciais", current.essenciais if current else [])
        # Retired IDs already stored may be preserved, but never newly introduced.
        retained = set(current.recursos) if current else set()
        if set(resources) - set(RESOURCE_IDS) - retained or len(resources) != len(set(resources)):
            raise ValidationError({"recursos": "Recursos inválidos ou duplicados."})
        if not set(essentials).issubset(resources) or len(essentials) != len(set(essentials)):
            raise ValidationError({"essenciais": "Selecione recursos distintos do plano."})
        if current and "local" in attrs and attrs["local"].pk != current.local_id:
            raise ValidationError({"local": "O local do plano não pode mudar."})
        if current and attrs.get("revisao") != current.revisao:
            raise PlanConflict()
        if not current and attrs.get("estado", "active") != "active":
            raise ValidationError({"estado": "Crie um plano ativo."})
        attrs.pop("revisao", None)
        return attrs


@method_decorator(never_cache, name="dispatch")
class PlanViewSet(viewsets.ModelViewSet):
    permission_classes = [IsAuthenticated]
    serializer_class = PlanSerializer
    pagination_class = PlanPagination
    http_method_names = ["get", "post", "patch", "delete", "head", "options"]
    lookup_value_regex = "[1-9][0-9]*"

    def get_serializer(self, *args, **kwargs):
        if args and kwargs.get("many"):
            rows = list(args[0])
            args = (rows, *args[1:])
            context = self.get_serializer_context()
            resources = set(key for row in rows for key in row.essenciais)
            populate_accessibility_filter_context([row.local for row in rows], context, resources)
            kwargs["context"] = context
        return super().get_serializer(*args, **kwargs)

    def get_queryset(self):
        if getattr(self, "swagger_fake_view", False):
            return PlanoVisita.objects.none()
        qs = PlanoVisita.objects.filter(user=self.request.user).select_related("local")
        if set(self.request.query_params) - {"local", "page", "format"}:
            raise ValidationError("Filtro não permitido.")
        local = self.request.query_params.get("local")
        if local is not None:
            if not local.isascii() or not local.isdigit() or int(local) < 1:
                raise ValidationError("Local inválido.")
            qs = qs.filter(local_id=int(local), estado="active")
        return qs

    @transaction.atomic
    def create(self, request, *args, **kwargs):
        get_user_model().objects.select_for_update().get(pk=request.user.pk)
        serializer = self.get_serializer(data=request.data)
        serializer.is_valid(raise_exception=True)
        local = serializer.validated_data["local"]
        if PlanoVisita.objects.filter(user=request.user, local=local, estado="active").exists():
            raise PlanConflict()
        serializer.save(user=request.user, catalog_version=CATALOG_VERSION)
        return Response(serializer.data, status=201)

    @transaction.atomic
    def partial_update(self, request, *args, **kwargs):
        get_user_model().objects.select_for_update().get(pk=request.user.pk)
        instance = self.get_object()
        serializer = self.get_serializer(instance, data=request.data, partial=True)
        serializer.is_valid(raise_exception=True)
        state = serializer.validated_data.get("estado", instance.estado)
        active_plan_exists = PlanoVisita.objects.filter(
            user=request.user, local=instance.local, estado="active",
        ).exclude(pk=instance.pk).exists()
        if state == "active" and active_plan_exists:
            raise PlanConflict()
        serializer.save(revisao=instance.revisao + 1)
        return Response(serializer.data)

    @transaction.atomic
    def destroy(self, request, *args, **kwargs):
        get_user_model().objects.select_for_update().get(pk=request.user.pk)
        instance = self.get_object()
        if request.data != {"revisao": instance.revisao}:
            raise PlanConflict()
        instance.delete()
        return Response(status=204)
