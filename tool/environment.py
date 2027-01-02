"""Pass optional Flutter environment files without requiring private files in CI."""

import os
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent


def dart_defines(environment, project=PROJECT):
    path = project / "env" / f".env.{environment}"
    if not path.is_file() and environment == "dev":
        path = project / "env" / ".env.example"
    defines = [f"--dart-define-from-file={path.relative_to(project).as_posix()}"] if path.is_file() else []
    if environment == "prod":
        for name in ("APP_ENV", "API_BASE_URL"):
            value = os.environ.get(f"RENGAR_BUILD_{name}", "").strip()
            if value:
                defines.append(f"--dart-define={name}={value}")
    return defines
