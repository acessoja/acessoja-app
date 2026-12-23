"""Own-channel integration, optimistic concurrency and one effective author vote."""
import uuid
import pytest
from midia.test_images import api
from midia import test_images
from evidencias.models import ResourceEvidence
from .test_cards_47_51 import URL, OBS, statement

pytestmark = pytest.mark.django_db
scene = test_images.scene


def snapshot(owner, local):
    rows = api(owner).get(OBS, {"local_id": local.pk}).data["results"]
    return {
        r["resource"]: (
            f'{r["revision"]}:{str(r["withdrawn"]).lower()}:'
            f'{str(r["superseded"]).lower()}:{str(r["is_valid"]).lower()}'
        )
        for r in rows
    }


def test_report_to_review_preserves_history_and_one_vote(scene):
    owner, reader, _, local, review = scene
    result = api(owner).post(OBS, statement(local, "rampa_acesso", value="no"), format="json")
    assert result.status_code == 200
    before = snapshot(owner, local)
    assert snapshot(reader, local) == {}
    response = api(owner).patch(f"{URL}{review.pk}/", {
        "operation_id": str(uuid.uuid4()), "questionnaire_version": 3,
        "answers": {"rampa_acesso": "no"},
        "expected_revision": str(review.content_revision), "expected_observations": before,
    }, format="json")
    assert response.status_code == 200, response.data
    root = ResourceEvidence.objects.get(pk=result.data["evidence_id"])
    assert root.revisions.exists()
    summary = api(owner).get(f"{URL}recursos/", {"local_id": local.pk}).data
    resource = next(r for r in summary["features"] if r["id"] == "rampa_acesso")
    assert resource["respondents"] == 1


def test_changed_report_blocks_review_without_silent_overwrite(scene):
    owner, _, _, local, review = scene
    before = snapshot(owner, local)
    assert api(owner).post(OBS, statement(local, "rampa_acesso"), format="json").status_code == 200
    response = api(owner).patch(f"{URL}{review.pk}/", {
        "answers": {"rampa_acesso": "no"}, "questionnaire_version": 3,
        "expected_observations": before,
    }, format="json")
    assert response.status_code == 409


def test_review_to_report_and_changed_review_conflict(scene):
    owner, _, _, local, review = scene
    stale = str(review.content_revision)
    response = api(owner).patch(
        f"{URL}{review.pk}/", {"comentario": "Uma nova observação"}, format="json"
    )
    assert response.status_code == 200
    body = statement(local, "rampa_acesso", expected_review_revision=stale)
    assert api(owner).post(OBS, body, format="json").status_code == 409
    review.refresh_from_db()
    body["expected_review_revision"] = str(review.content_revision)
    assert api(owner).post(OBS, body, format="json").status_code == 200
