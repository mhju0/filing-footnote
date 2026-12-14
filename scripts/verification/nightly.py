"""Verify a clean local main in the canonical checkout."""

import os
from pathlib import Path
import plistlib
import shutil
import subprocess as sp
import sys

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build/verification"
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


def candidate():
    def git(*args):
        return sp.check_output(["git", *args], cwd=ROOT, text=True).strip()

    if git("branch", "--show-current") != "main" or git("status", "--porcelain"):
        return None
    return git("rev-parse", "HEAD")


def nightly():
    commit = candidate()
    if not commit:
        print("Deferred until the checkout is on clean main.")
        return
    if shutil.disk_usage(ROOT).free < 12 * 1024**3:
        raise SystemExit("Less than 12 GiB available for the overnight run")
    print("Overnight candidate", commit, flush=True)
    sp.run(
        ["caffeinate", "-i", "make", "verify-full"],
        cwd=ROOT,
        check=True,
        env={**os.environ, "VERIFY_CANDIDATE": commit},
    )
    if candidate() != commit:
        raise SystemExit("Checkout changed during verification")


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    action = sys.argv[1]
    if action == "run":
        nightly()
    elif action == "install":
        AGENT.parent.mkdir(exist_ok=True)
        with AGENT.open("xb") as stream:
            try:
                shutil.copyfile(Path(__file__), OUT / "launcher.py")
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
