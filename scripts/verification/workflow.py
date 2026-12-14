"""Plan UI coverage independently of Xcode and simulator state."""
from dataclasses import dataclass, asdict
from hashlib import sha256
import json
from pathlib import Path
import re

UI = Path("ios/FootnoteUITests")
SCREENS = tuple(re.findall(r'Screen\(name: "([^"]+)"', (UI / "AccessibilityAuditUITests.swift").read_text()))


def tests():
    return sorted(f"{path.stem}/{case}" for path in UI.glob("*.swift")
                  for case in re.findall(r"\bfunc (test\w+)\(", path.read_text()))


AUDITS = tuple(t for t in tests() if "/testAudit" in t)
CORE = """testCoreFlowKorean testCoreFlowEnglish testPortraitOpensWithCompanyList
testPortraitSearchOpensTheSelectedFiling testBrowseFilingsMovesVoiceOverToTheQuarter
testFollowCompanyThenReadItsFilingsAfterRelaunch testCompareWithAnotherCompany
testQuestionOpensItsAnswerAndTheSourceFiling testControlsHaveLabelsAndTargets
testCompanyRowOpensTheQuarterReportAndAFigure testSourceSentenceOpensOnDemand""".split()
COMPANY = "find company mine notices filing-results company-typed company-typed-none"
FILINGS = " ".join(s for s in SCREENS if s.startswith("filing-"))
COMPARE = " ".join(s for s in SCREENS if s.startswith(("company-c", "refusal-")))
ANSWERS = " ".join(s for s in SCREENS if s.startswith("answer-"))
ROUTES = {
    "WelcomeView": ("welcome mine about", "CoreFlow"),
    "AboutView": ("about about-bottom welcome", "AccessibilityAudit"),
    "CompaniesView": (COMPANY + " glossary", "CoreFlow NewsGlossary"),
    "CompanyPageView": (COMPANY, "CoreFlow AskQuestions"),
    "CompanyFilingsView": ("company notices " + FILINGS, "CoreFlow FilingPages"),
    "MyCompaniesView": ("mine find company", "CoreFlow NewsGlossary"),
    "FilingsView": ("news company " + FILINGS, "NewsGlossary FilingPages"),
    "NewsAndGlossary": ("news glossary glossary-entry find", "NewsGlossary"),
    "AskViews": (COMPANY + " " + ANSWERS, "AskQuestions"),
    "AnnualReportView": ("annual figure company", "FilingPages FigureCompare"),
    "QuarterReportView": ("quarter quarter-figure quarter-sec company", "QuarterReport"),
    "FilingPageView": (FILINGS + " company annual quarter quarter-sec", "FilingPages QuarterReport"),
    "CompanyCompare": ("figure picker " + COMPARE, "FigureCompare"),
    "FigureScreens": ("figure picker annual quarter-figure " + COMPARE, "FigureCompare"),
}


@dataclass(frozen=True)
class Job:
    device: str
    screens: tuple
    cases: tuple


def plan(level, paths):
    screens, suites = set(), set()
    full = level == "full"
    for path in paths:
        if path.startswith(("backend/", "docs/")) or path in ("README.md", "AGENTS.md"):
            continue
        file = Path(path)
        if file.parent == Path("ios/Footnote/Screens") and file.suffix == ".swift" and file.stem in ROUTES:
            routes, groups = ROUTES[file.stem]
            screens.update(routes.split())
            suites.update(groups.split())
        else:
            full = True
    if level == "quick" or (level == "changes" and not screens and not full):
        return []
    if level == "changes":
        level = "focused"
    if level == "regression":
        full = False
        screens.update(["mine", "company", "welcome"])
    elif full or not screens:
        full = True
        screens = set(SCREENS)
    if not screens <= set(SCREENS):
        raise ValueError(screens - set(SCREENS))
    cases = []
    for case in tests():
        suite, method = case.split("/")
        if case in AUDITS:
            if full or level == "regression" or method in ("testAuditKoreanDefault", "testAuditEnglishAccessibilitySize", "testAuditKoreanDark"):
                cases.append(case)
        elif full or suite.removesuffix("UITests") in suites or (level == "regression" and method in CORE) or method == "testCoreFlowKorean":
            cases.append(case)
    return [Job(device, tuple(sorted(screens)), tuple(cases)) for device in ("phone", "pad")]


def fingerprint(job, source, runtime):
    return sha256(json.dumps([asdict(job), source, runtime], sort_keys=True).encode()).hexdigest()


def remaining(job, results):
    return [case for case in job.cases if results.get(case) not in ("passed", "expected skip")]
