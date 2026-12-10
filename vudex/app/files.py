import re
import subprocess
from pathlib import Path

from app.config import allowed_root, results_root
from app.errors import OrchestratorError
from app.security import redact

RUN_ID = re.compile(r"^[0-9a-f]{32}$")
_SKIP_NAMES = {".env", ".pem", ".key"}


def ensure_dir(path: Path) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    return path


def assert_inside(root: Path, path: Path) -> Path:
    base = root.resolve()
    resolved = path.resolve()
    if resolved != base and base not in resolved.parents:
        raise PermissionError("허용된 작업 경로 밖입니다.")
    return resolved


def _safe_leaf(name: str) -> str:
    leaf = Path(name).name
    if not leaf or leaf in {".", ".."} or leaf.startswith(".") or leaf in _SKIP_NAMES:
        raise PermissionError("허용되지 않은 파일 이름입니다.")
    return leaf


def write_text(run_id: str, name: str, content: str) -> Path:
    if not RUN_ID.fullmatch(run_id):
        raise PermissionError("잘못된 실행 ID")
    directory = ensure_dir(results_root() / run_id)
    path = assert_inside(results_root(), directory / _safe_leaf(name))
    path.write_text(redact(content), encoding="utf-8")
    return path


def write_bytes(run_id: str, name: str, content: bytes) -> Path:
    if not RUN_ID.fullmatch(run_id):
        raise PermissionError("잘못된 실행 ID")
    directory = ensure_dir(results_root() / run_id)
    path = assert_inside(results_root(), directory / _safe_leaf(name))
    path.write_bytes(content)
    return path


def open_allowed(path: Path) -> Path:
    resolved = path.resolve()
    if not resolved.is_file():
        raise FileNotFoundError("파일이 없습니다.")
    if resolved.name in _SKIP_NAMES or resolved.suffix in {".pem", ".key"}:
        raise PermissionError("허용되지 않은 파일입니다.")
    if any(part == ".git" for part in resolved.parts):
        raise PermissionError("git 내부 파일은 열 수 없습니다.")
    for root in (results_root(), allowed_root()):
        base = root.resolve()
        if resolved == base or base in resolved.parents:
            return resolved
    raise PermissionError("허용된 작업 경로 밖입니다.")


def _git(cwd: Path, args: list[str]) -> str:
    proc = subprocess.run(
        ["git", *args],
        cwd=cwd,
        capture_output=True,
        text=True,
        timeout=30,
        check=False,
    )
    if proc.returncode != 0:
        detail = redact((proc.stderr or proc.stdout or "git 실패").strip())
        raise OrchestratorError(detail[:400] or "git 실패")
    return proc.stdout.strip()


def prepare_worktree(run_id: str) -> tuple[Path, str]:
    if not RUN_ID.fullmatch(run_id):
        raise OrchestratorError("잘못된 실행 ID")
    root = ensure_dir(allowed_root())
    if not (root / ".git").exists():
        _git(root, ["init", "-b", "main"])
        _git(root, ["config", "user.email", "vudex@local"])
        _git(root, ["config", "user.name", "VUDEX"])
        _git(root, ["config", "commit.gpgsign", "false"])
        _git(root, ["commit", "--allow-empty", "-m", "vudex sandbox"])
    branch = f"vudex/{run_id}"
    worktree = root / "worktrees" / run_id
    if worktree.exists():
        raise OrchestratorError("작업 경로가 이미 있습니다.")
    ensure_dir(worktree.parent)
    _git(root, ["worktree", "add", "-b", branch, str(worktree), "HEAD"])
    assert_inside(root, worktree)
    return worktree, branch


def commit_all(cwd: Path, message: str) -> str | None:
    """Commits on the run's own branch only; merging stays a Founder decision."""
    if not _git(cwd, ["status", "--porcelain"]):
        head = _git(cwd, ["rev-parse", "HEAD"])
        base = _git(cwd, ["rev-parse", "main"])
        return head if head != base else None
    _git(cwd, ["add", "-A"])
    _git(cwd, ["commit", "-m", message[:200]])
    return _git(cwd, ["rev-parse", "HEAD"])


def changed_files(cwd: Path) -> list[Path]:
    proc = subprocess.run(
        ["git", "diff", "--name-only", "main", "HEAD"],
        cwd=cwd,
        capture_output=True,
        text=True,
        timeout=20,
        check=False,
    )
    if proc.returncode != 0:
        return []
    found: list[Path] = []
    for line in proc.stdout.splitlines():
        raw = line.strip().strip('"')
        if not raw or raw.startswith(".git"):
            continue
        path = (cwd / raw).resolve()
        try:
            allowed = open_allowed(path)
        except (PermissionError, FileNotFoundError, OSError):
            continue
        found.append(allowed)
    return found
