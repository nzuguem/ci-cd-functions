"""ci-cd-functions: library shared by the Python tasks.

Python port of lib/common.sh, with the same conventions: logs on stderr
with the [cicdfn] prefix, colors, GitHub Actions annotations, exit codes,
dry-run and tool version checks.
Golden rule: tasks CHECK tools, they never INSTALL them.
Standard library only (the tasks run with uv --offline).
"""

from __future__ import annotations

import os
import re
import shutil
import subprocess
import sys
from typing import NoReturn

# --- Exit codes --------------------------------------------------------------
EXIT_USAGE = 2  # invalid argument
EXIT_MISSING_TOOL = 3  # tool missing or too old


def is_true(value: str | None) -> bool:
    """True for true/1/yes/on (case-insensitive)."""
    return (value or "").lower() in ("true", "1", "yes", "on")


# --- Colors ------------------------------------------------------------------
# Same decision order as lib/common.sh:
#   1. CICDFN_COLOR=always|never  (explicit choice wins)
#   2. NO_COLOR set               -> off
#   3. FORCE_COLOR set            -> on
#   4. auto: on if stderr is a terminal or CI=true
def _color_enabled() -> bool:
    choice = os.environ.get("CICDFN_COLOR", "auto")
    if choice == "always":
        return True
    if choice == "never":
        return False
    if os.environ.get("NO_COLOR"):
        return False
    if os.environ.get("FORCE_COLOR"):
        return True
    return sys.stderr.isatty() or is_true(os.environ.get("CI"))


if _color_enabled():
    RESET, DIM, RED, GREEN, YELLOW, BLUE = (
        "\033[0m",
        "\033[2m",
        "\033[1;31m",
        "\033[1;32m",
        "\033[1;33m",
        "\033[1;34m",
    )
else:
    RESET = DIM = RED = GREEN = YELLOW = BLUE = ""


# --- Logging (always on stderr so task output stays clean) -------------------
def _log(color: str, label: str, message: str) -> None:
    label = f"{label} " if label else ""
    print(f"{color}[cicdfn]{RESET} {color}{label}{message}{RESET}", file=sys.stderr)


def _on_github() -> bool:
    return os.environ.get("GITHUB_ACTIONS") == "true"


def log_info(message: str) -> None:
    print(f"{BLUE}[cicdfn]{RESET} {message}", file=sys.stderr)


def log_success(message: str) -> None:
    _log(GREEN, "OK", message)


def log_warn(message: str) -> None:
    if _on_github():
        print(f"::warning::{message}", file=sys.stderr)
    else:
        _log(YELLOW, "WARN", message)


def log_error(message: str) -> None:
    if _on_github():
        print(f"::error::{message}", file=sys.stderr)
    else:
        _log(RED, "ERROR", message)


def die(code: int, message: str) -> NoReturn:
    log_error(message)
    sys.exit(code)


def dry_run() -> bool:
    """--dry-run flag or CICDFN_DRY_RUN=true."""
    return is_true(os.environ.get("usage_dry_run", os.environ.get("CICDFN_DRY_RUN", "false")))


def run(*cmd: str) -> None:
    """Prints the command (dimmed), then runs it unless dry-run is on.
    A failing command ends the task with its own exit code."""
    print(f"{DIM}+ {' '.join(cmd)}{RESET}", file=sys.stderr)
    if dry_run():
        log_info("dry-run: command not executed")
        return
    status = subprocess.run(cmd, check=False).returncode
    if status != 0:
        sys.exit(status)


# --- Versions ----------------------------------------------------------------
_ANSI = re.compile(r"\033\[[0-9;]*[A-Za-z]")
_VERSION = re.compile(r"[0-9]+(?:\.[0-9]+)*")


def tool_version(tool: str) -> str:
    """Installed version of a tool (e.g. 2.47.1), empty if unknown."""
    args = [tool, "-version"] if tool == "java" else [tool, "--version"]
    try:
        out = subprocess.run(args, capture_output=True, text=True, check=False)
    except OSError:
        return ""
    raw = out.stdout + out.stderr if tool == "java" else out.stdout
    match = _VERSION.search(_ANSI.sub("", raw))
    return match.group(0) if match else ""


def _parts(version: str) -> tuple[int, int, int]:
    core = re.split(r"[-+]", version, maxsplit=1)[0]
    nums = [int(n) if n.isdigit() else 0 for n in core.split(".")[:3]]
    return tuple(nums + [0] * (3 - len(nums)))  # type: ignore[return-value]


def version_ge(a: str, b: str) -> bool:
    """True if a >= b (numeric x.y.z comparison)."""
    return _parts(a) >= _parts(b)


def require_tool(tool: str, minimum: str) -> None:
    """Fails (code 3) if the tool is missing or older than the minimum."""
    if shutil.which(tool) is None:
        die(
            EXIT_MISSING_TOOL,
            f"{tool} >= {minimum} is required but was not found in PATH. "
            f"ci-cd-functions never installs tools: install it (e.g. 'mise use {tool}').",
        )
    found = tool_version(tool)
    if not found:
        log_warn(f"unable to read the {tool} version (expected >= {minimum})")
    elif not version_ge(found, minimum):
        die(EXIT_MISSING_TOOL, f"{tool} {found} found, but the minimum supported version is {minimum}.")
