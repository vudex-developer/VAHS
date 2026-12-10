import pytest

SECRET_ENV = ("NOTION_TOKEN", "NOTION_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_API_KEY", "VUGEN_API_KEY", "VUGEN_API_BASE")


@pytest.fixture(autouse=True)
def isolated(tmp_path, monkeypatch):
    for name in SECRET_ENV:
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv("VUDEX_DB", str(tmp_path / "data" / "test.sqlite"))
    monkeypatch.setenv("RESULTS_ROOT", str(tmp_path / "results"))
    monkeypatch.setenv("ALLOWED_WORK_ROOT", str(tmp_path / "workspace"))
    monkeypatch.setenv("MAX_RETRIES", "1")
    monkeypatch.setenv("TASK_TIMEOUT_SECONDS", "10")
    monkeypatch.setenv("LAUNCH_DATE", "")
    yield tmp_path
