"""Pair direct edit checks with the broader regression journeys."""

from pathlib import Path

from workflow import Job, ROUTES, SCREENS, plan as broad_plan, tests

# Files containing shared views stay on the full path.
EDIT = {
    "WelcomeView": ("welcome", "testMineStartsEmptyAndPointsToFind"),
    "CompanyPageView": (
        "company find notices",
        "testCoreFlowKorean testNoticeReceiptOpensTheMatchingOriginalReference",
    ),
    "CompanyFilingsView": ("notices company", "testEarlierFilingOpensFromTheFullList"),
    "MyCompaniesView": ("mine", "testFollowedCompanyIsListedUnderMine"),
    "FilingsView": ("news", "testFilingsChipsFilterByKindAndRestoreAll"),
    "AskViews": (
        "company-typed answer-trend",
        "testTypedQuestionOpensTheMatchingAnswer",
    ),
    "AnnualReportView": ("annual", "testAnnualPageShowsTwoYearsAndOpensAFigure"),
    "QuarterReportView": (
        "quarter quarter-figure quarter-sec",
        "testCompanyRowOpensTheQuarterReportAndAFigure",
    ),
    "CompanyCompare": ("company-compare picker", "testCompareWithAnotherCompany"),
}


def full_only(paths):
    """Changed paths that only a full run covers.

    A regression run keeps its fixed scope and does not widen for these.
    """
    found = []
    for name in paths:
        if name.startswith(("backend/", "docs/")) or name in ("README.md", "AGENTS.md"):
            continue
        path = Path(name)
        if (
            path.parent != Path("ios/Footnote/Screens")
            or path.suffix != ".swift"
            or path.stem not in ROUTES
        ):
            found.append(name)
    return found


def plan(level, paths):
    if level not in ("focused", "changes"):
        return broad_plan(level, paths)
    screens, methods = set(), set()
    for name in paths:
        if name.startswith(("backend/", "docs/")) or name in ("README.md", "AGENTS.md"):
            continue
        path = Path(name)
        if (
            path.parent != Path("ios/Footnote/Screens")
            or path.suffix != ".swift"
            or path.stem not in EDIT
        ):
            return broad_plan("full", [])
        direct, journey = EDIT[path.stem]
        screens.update(direct.split())
        methods.update(journey.split())
    if not screens:
        return broad_plan(level, paths)
    if not screens <= set(SCREENS):
        raise ValueError(screens - set(SCREENS))
    jobs = []
    for device, audit in [
        ("phone", "testAuditKoreanDefault"),
        ("pad", "testAuditEnglishAccessibilitySize"),
    ]:
        requested = methods | {audit}
        cases = tuple(t for t in tests() if t.split("/")[1] in requested)
        if len(cases) != len(requested):
            raise ValueError(f"Missing or ambiguous methods: {requested}")
        jobs.append(Job(device, tuple(sorted(screens)), cases))
    return jobs
