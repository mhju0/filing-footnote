"""Keeps credentials exported in the shell out of Xcode's build records."""

import re

# ios/scripts/clean-env.sh applies the same rule to the shell scripts.
CREDENTIAL = re.compile(
    r"TOKEN|SECRET|PASSWORD|PASSWD|CREDENTIAL|API_?KEY|_KEY$|_PAT$", re.IGNORECASE
)


def scrub(env):
    """Remove credential-like names from env in place and return them."""
    names = sorted(name for name in env if CREDENTIAL.search(name))
    for name in names:
        del env[name]
    return names
