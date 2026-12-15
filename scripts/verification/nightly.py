"""Verify a clean local main in the canonical checkout."""

from datetime import datetime
import os
from pathlib import Path
import plistlib
import shutil
import subprocess as sp
import sys

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build/verification"
# The LaunchAgent runs a copy of this file, made at install time.
SOURCE = ROOT / "scripts/verification/nightly.py"
LABEL = "com.filingfootnote.verify"
AGENT = Path.home() / "Library/LaunchAgents" / (LABEL + ".plist")
DOMAIN = "gui/" + str(os.getuid())


def config():
    return dict(
        Label=LABEL,
        WorkingDirectory=str(ROOT),
        ProgramArguments=[
            str(ROOT / ".venv/bin/python"),
            str(OUT / "launcher.py"),
            "run",
        ],
        EnvironmentVariables={
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        },
        StartCalendarInterval=dict(Hour=0, Minute=30),
        StandardOutPath=str(OUT / "nightly.log"),
        StandardErrorPath=str(OUT / "nightly.log"),
    )


def git(*args):
    return sp.check_output(["git", *args], cwd=ROOT, text=True)


def candidate():
    if git("branch", "--show-current").strip() != "main" or git(
        "status", "--porcelain"
    ):
        return None
    return git("rev-parse", "HEAD").strip()


def reasons():
    """Why the checkout cannot be verified tonight. Untracked files count as changes."""
    found = []
    branch = git("branch", "--show-current").strip()
    if branch != "main":
        found.append("the branch is " + (branch or "a detached HEAD"))
    paths = [line[3:] for line in git("status", "--porcelain").splitlines()]
    if paths:
        listed = ", ".join(paths[:8]) + (" and more" if len(paths) > 8 else "")
        found.append(f"{len(paths)} changed or untracked: {listed}")
    return found


def stop(message):
    """Leave the reason in the log and on screen, and exit non-zero."""
    sp.run(
        [
            "osascript",
            "-e",
            "on run argv",
            "-e",
            'display notification (item 1 of argv) with title "Footnote verification"',
            "-e",
            "end run",
            message,
        ],
        check=False,
        stdout=sp.DEVNULL,
        stderr=sp.DEVNULL,
        timeout=30,
    )
    raise SystemExit(message)


def nightly():
    print(datetime.now().isoformat(timespec="seconds"), flush=True)
    commit = candidate()
    if not commit:
        stop("Not verified tonight: " + "; ".join(reasons() or ["checkout changed"]))
    if Path(__file__).read_bytes() != SOURCE.read_bytes():
        stop(
            "Not verified tonight: the installed launcher differs from"
            " scripts/verification/nightly.py. Run make verify-nightly-remove"
            " and make verify-nightly-install."
        )
    if shutil.disk_usage(ROOT).free < 12 * 1024**3:
        stop("Not verified tonight: less than 12 GiB available")
    print("Overnight candidate", commit, flush=True)
    done = sp.run(
        ["caffeinate", "-i", "make", "verify-full"],
        cwd=ROOT,
        env={**os.environ, "VERIFY_CANDIDATE": commit},
    )
    if done.returncode:
        stop(f"Verification failed (exit {done.returncode}). See {OUT / 'nightly.log'}")
    if candidate() != commit:
        stop("Checkout changed during verification")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    action = sys.argv[1]
    if action == "run":
        nightly()
    elif action == "install":
        AGENT.parent.mkdir(exist_ok=True)
        with AGENT.open("xb") as stream:
            try:
                shutil.copyfile(SOURCE, OUT / "launcher.py")
                plistlib.dump(config(), stream)
                stream.close()
                sp.run(["launchctl", "bootstrap", DOMAIN, AGENT], check=True)
            except BaseException:
                AGENT.unlink(missing_ok=True)
                raise
    elif action == "remove":
        if plistlib.loads(AGENT.read_bytes()) != config():
            raise SystemExit("Launch agent differs from this checkout")
        service = DOMAIN + "/" + LABEL
        if (
            sp.call(
                ["launchctl", "print", service], stdout=sp.DEVNULL, stderr=sp.DEVNULL
            )
            == 0
        ):
            sp.run(["launchctl", "bootout", service], check=True)
        AGENT.unlink()
    else:
        raise SystemExit("Expected install, remove or run")
