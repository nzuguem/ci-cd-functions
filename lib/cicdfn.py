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
    """--dry-run flag, or CICDFN_DRY_RUN=true through its env= in mise."""
    return is_true(os.environ.get("usage_dry_run", "false"))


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


# --- Task outputs ------------------------------------------------------------
def _dotenv_file() -> str:
    """Path of the dotenv file, empty when none is wanted."""
    if os.environ.get("CICDFN_DOTENV"):
        return os.environ["CICDFN_DOTENV"]
    if os.environ.get("GITLAB_CI") == "true":
        return "cicdfn.env"
    return ""


def set_output(name: str, value: str) -> None:
    """Hands a value to the next steps/jobs of the CI, as cicdfn_set_output:
    GITHUB_OUTPUT (GitHub Actions) and a dotenv file (CICDFN_DOTENV, or
    cicdfn.env on GitLab CI). Empty values are left out of the dotenv file."""
    if "\n" in value:
        log_warn(f"output {name} not written: multiline values are not supported")
        return
    targets = [os.environ.get("GITHUB_OUTPUT", "")]
    if value:
        targets.append(_dotenv_file())
    for path in filter(None, targets):
        with open(path, "a", encoding="utf-8") as out:
            out.write(f"{name}={value}\n")


# --- Home folder -------------------------------------------------------------
def ensure_home() -> None:
    """Makes sure HOME is a writable folder, as cicdfn_ensure_home: otherwise
    HOME moves to <RUNNER_TEMP or TMPDIR>/cicdfn-home-<uid>."""
    current = os.environ.get("HOME", "")
    if current and os.path.isdir(current) and os.access(current, os.W_OK):
        return
    home = os.path.join(
        os.environ.get("RUNNER_TEMP") or os.environ.get("TMPDIR") or "/tmp", f"cicdfn-home-{os.getuid()}"
    )
    try:
        os.makedirs(home, exist_ok=True)
    except OSError:
        pass
    if not os.access(home, os.W_OK):
        die(1, f"HOME ({current or 'unset'}) is not writable, and neither is {home}: set HOME to a writable folder")
    log_info(f"HOME ({current or 'unset'}) is not writable: using {home}")
    os.environ["HOME"] = home


# --- Git ---------------------------------------------------------------------
def git(*args: str) -> subprocess.CompletedProcess[str]:
    """Runs git and captures its output (never fails by itself)."""
    return subprocess.run(["git", *args], capture_output=True, text=True, check=False)


# --- Versions ----------------------------------------------------------------
_ANSI = re.compile(r"\033\[[0-9;]*[A-Za-z]")
_VERSION = re.compile(r"[0-9]+(?:\.[0-9]+)*")


def tool_version(tool: str) -> str:
    """Installed version of a tool (e.g. 2.47.1), empty if unknown."""
    # No --version for kubectl and helm (and no cluster call with these)
    special = {
        "java": [tool, "-version"],
        "kubectl": [tool, "version", "--client"],
        "helm": [tool, "version", "--short"],
    }
    args = special.get(tool, [tool, "--version"])
    try:
        out = subprocess.run(args, capture_output=True, text=True, check=False)
    except OSError:
        return ""
    raw = out.stdout + out.stderr if tool == "java" else out.stdout
    raw = _ANSI.sub("", raw)
    if tool == "sonar-scanner":
        # Log lines start with a timestamp ("15:14:00.311 INFO  SonarScanner
        # CLI 7.3.0.5189"): only the number after "SonarScanner" is kept
        found = re.search(r"SonarScanner\D*([0-9][0-9.]*)", raw)
        raw = found.group(1) if found else ""
    match = _VERSION.search(raw)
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
