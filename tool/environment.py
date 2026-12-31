"""Pass optional Flutter environment files without requiring private files in CI."""

from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent


def dart_defines(environment, project=PROJECT):
    path = project / "env" / f".env.{environment}"
    if not path.is_file() and environment == "dev":
        path = project / "env" / ".env.example"
    return [f"--dart-define-from-file={path.relative_to(project).as_posix()}"] if path.is_file() else []
