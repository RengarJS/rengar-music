"""Pass optional Flutter environment files without requiring private files in CI."""

from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent


def dart_defines(environment, project=PROJECT):
    path = project / f".env.{environment}"
    if not path.is_file() and environment == "dev":
        path = project / ".env.example"
    return [f"--dart-define-from-file={path.name}"] if path.is_file() else []
