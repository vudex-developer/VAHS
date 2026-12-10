from fastapi.testclient import TestClient

from app.engine import Engine
from app.main import create_app
from tests.fakes import FakeNotion, adapters


def client(**kwargs) -> TestClient:
    engine = Engine(adapters=kwargs.get("adapters") or adapters(), notion=kwargs.get("notion") or FakeNotion(), backoff=0.01)
    return TestClient(create_app(engine))


def test_post_requires_csrf_header_and_sets_security_headers():
    with client() as c:
        assert c.post("/api/sync").status_code == 403
        response = c.get("/api/state")
        assert response.status_code == 200
        assert "frame-ancestors 'none'" in response.headers["content-security-policy"]
        assert response.headers["x-content-type-options"] == "nosniff"


def test_invalid_ids_and_korean_errors():
    with client(notion=FakeNotion(connected=False)) as c:
        headers = {"X-VUDEX": "1"}
        assert c.post("/api/tasks/../../etc/run", headers=headers).status_code in (400, 404)
        assert c.post("/api/runs/not-hex/stop", headers=headers).status_code == 400
        response = c.post("/api/sync", headers=headers)
        assert response.status_code == 400 and "Notion" in response.json()["error"]


def test_real_adapters_report_not_connected_without_credentials():
    with TestClient(create_app(Engine(notion=FakeNotion(connected=False)))) as c:
        agents = {a["name"]: a for a in c.get("/api/state").json()["agents"]}
        assert set(agents) == {"gpt", "codex", "claude", "vugen"}
        assert not any(a["connected"] for a in agents.values())
