"""Every summary prompt is pinned by SHA-256 next to the version labels in its cache key.

``input_sha256`` hashes ``prompt_version`` and ``lexicon_version``, not the prompt text
(``app.build.model.summary_input_sha256``). A prompt that changes without a version bump would
reuse cached output and keep old approvals current against a prompt that did not write them.
These tests fail on any change to a rendered system prompt, a response schema or the source
message layout while the versions stay the same.

When one fails: if the prompt change is intended, bump ``PROMPT_VERSION`` (annual) or
``EVENT_PROMPT_VERSION`` (event) in ``app.build.model`` (both for a schema or layout change),
or ``version`` in ``contracts/neutrality-lexicon.json`` for a word-list change, then record
the new versions and hashes below. Bumping invalidates every approval made under the old
version.
"""

from __future__ import annotations

import hashlib
import json

from app.build import model, summaries
from app.llm.neutrality_guard import load_lexicon

LEXICON_VERSION = 2

# EVENT_PROMPT_VERSION: event_system_prompt(category), None for the general prompt.
EVENT = {
    "version": "m6-2026-11-19-a",
    "prompts": {
        None: "11ea15661800cadc70be7fc7286a4bc35a797c63f5a235cacc3746a1a8a90a1c",
        "clarification": "cf45497be5ed59b94e031c1d9d267e7e7aabdc773b2fc07e9e7c76d86ab3eda5",
        "lending": "f8822424e75ed71a201978a8dd0c13673a3069f0058fecca5f251f9bca900740",
        "management": "54dc9239092f282db404d3fafcf15ca87a67b61556a43c31ea2b486b03abfe3d",
        "meeting": "e011a32b5efbc2ccd2ce80949bfbeb3bd9d05c191a97cdd3e6e94293e5fbb5d2",
        "operations": "d7823bdc510df777990fc362dd374f951f9833893f8f3a9695080f50091f7885",
        "outlook": "a528e8d8d380fa78bf230f38341386f48ac94f06d702ccaf7ec5e952710fe29b",
        "shareholder_value": "a74b85b72a77022f9ab19d7b2b8d4c921bef366188f4f955fbfb00bd730dcbfa",
    },
}

# PROMPT_VERSION: annual_system_prompt(section).
ANNUAL = {
    "version": "m6-2026-11-18-b",
    "prompts": {
        "one_line": "e013857222b56229e003a6ed16b355211ebc9afc0faf79846238080f995b6f93",
        "business": "baa04a0ddf949f9ff45e18ce1caaa4a3ba630e676d1c83af48d61431be6f4d6a",
        "changes": "f3413ec94f0ccc69fdd9031fa3efa7badb422295b63d100e7fbe4b0090adc941",
        "risks": "b339949c6cec57dcec84306330e4eeecb6cf7c023dca86817ce43a52bc0bdbf8",
    },
}

# Both versions: build_summary_json_schema(section) and the user message around the source.
SCHEMAS = {
    "summary": "7c248fb699ec06b7ac0f3b3884fd6f4d87c40472724c2ccf3625cf4b744e1791",
    "one_line": "b2c23bb93c4326e8ebc880c5cbd9be40e4960be65efcbac697776e6bfecd3e01",
    "business": "82b4a8b6e5d134306ee76c517ed4164a860057fcdefde2db4f97d8fbc57c1c12",
    "changes": "cf04d404f94dc0a85ac4f07d88c9dacde4ea673f7a4c3a00650a223e3ed9f924",
    "risks": "26f415607432667c841fb3074cd6f0f70c26b7da05addfcefe411599f2a21ace",
}
SOURCE_MESSAGE = "2caf05a68279ffb563ff790b5a5870979891dfc9e788d7660c7c4d72bb0db674"

HOW_TO_FIX = (
    "a summary prompt changed: bump its version in app.build.model (or the lexicon version) "
    "and update the pins in tests/test_prompt_pins.py"
)


def _sha256(text: str) -> str:
    return hashlib.sha256(text.encode("utf-8")).hexdigest()


def test_versions_are_the_pinned_ones() -> None:
    assert model.EVENT_PROMPT_VERSION == EVENT["version"], HOW_TO_FIX
    assert model.PROMPT_VERSION == ANNUAL["version"], HOW_TO_FIX
    assert load_lexicon().version == LEXICON_VERSION, HOW_TO_FIX


def test_every_event_prompt_is_pinned() -> None:
    assert set(EVENT["prompts"]) - {None} == set(summaries.CATEGORY_GUIDANCE), (
        "an event category gained or lost its own guidance; pin its prompt"
    )
    rendered = {c: _sha256(summaries.event_system_prompt(c)) for c in EVENT["prompts"]}
    assert rendered == EVENT["prompts"], HOW_TO_FIX
    # A category without guidance gets the general prompt.
    assert summaries.event_system_prompt("no_such_category") == summaries.event_system_prompt()


def test_every_annual_prompt_is_pinned() -> None:
    assert tuple(ANNUAL["prompts"]) == model.SUMMARY_SECTIONS["annual"]
    rendered = {s: _sha256(summaries.annual_system_prompt(s)) for s in ANNUAL["prompts"]}
    assert rendered == ANNUAL["prompts"], HOW_TO_FIX


def test_schemas_and_source_message_are_pinned() -> None:
    assert set(SCHEMAS) == set(summaries.LINE_COUNT)
    rendered = {
        s: _sha256(json.dumps(summaries.build_summary_json_schema(s), sort_keys=True))
        for s in SCHEMAS
    }
    assert rendered == SCHEMAS, HOW_TO_FIX
    assert _sha256(summaries._source_message("<source text>")) == SOURCE_MESSAGE, HOW_TO_FIX


def test_the_generator_sends_the_pinned_prompts() -> None:
    """``system_prompt(target)`` is what ``generate_one`` sends; it picks the pinned texts."""
    event = summaries.Target("dart:1", "event", "summary", (), "text", category="outlook")
    annual = summaries.Target("dart:2", "annual", "risks", (), "text")
    assert _sha256(summaries.system_prompt(event)) == EVENT["prompts"]["outlook"]
    assert _sha256(summaries.system_prompt(annual)) == ANNUAL["prompts"]["risks"]
