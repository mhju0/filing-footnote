"""Base URLs come from the environment, so Settings refuses unsafe ones."""

import pytest
from pydantic import ValidationError

from app.config import Settings

FIELDS = ("dart_base_url", "llm_base_url", "sec_base_url")


@pytest.mark.parametrize("field", FIELDS)
@pytest.mark.parametrize(
    "url",
    [
        "http://opendart.fss.or.kr/api",
        "http://localhost.example.com/api",
        "ftp://opendart.fss.or.kr/api",
        "file:///etc/passwd",
        "https://user:secret@opendart.fss.or.kr/api",
        "https:///api",
        "opendart.fss.or.kr/api",
        "",
    ],
)
def test_unsafe_base_url_is_refused(field: str, url: str) -> None:
    with pytest.raises(ValidationError):
        Settings(_env_file=None, **{field: url})


@pytest.mark.parametrize("field", FIELDS)
@pytest.mark.parametrize(
    "url",
    ["https://example.com/api", "http://localhost:8080/v1", "http://127.0.0.1:9", "http://[::1]:9"],
)
def test_https_and_loopback_base_urls_are_accepted(field: str, url: str) -> None:
    assert getattr(Settings(_env_file=None, **{field: url}), field) == url


def test_defaults_are_accepted() -> None:
    settings = Settings(_env_file=None)
    assert [getattr(settings, field).split(":")[0] for field in FIELDS] == ["https"] * 3
