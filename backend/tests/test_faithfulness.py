"""The build-time faithfulness check (D97): alignment, verdicts, the release gate and the eval."""

from __future__ import annotations

import json

import pytest

from app.build import faithfulness as f

SKHYNIX = (
    "Report: 사업보고서 (2025.12)\n\n[1. 사업의 개요]\n"
    "당사는 경기도 이천시에 위치한 본사를 거점으로 4개의 생산기지와 3개의 연구개발법인 및 "
    "미국, 중국, 싱가포르, 대만, 홍콩 등 판매법인과 사무소를 운영하고 있는 글로벌 반도체 "
    "기업입니다.\n당사 및 당사의 종속기업의 주력 제품은 DRAM 및 NAND를 중심으로 하는 메모리 "
    "반도체이며, Foundry 사업도 병행하고 있습니다."
)
SKHYNIX_LINES = {
    "ko": [
        "회사는 경기도 이천시에 본사를 둔 글로벌 반도체 기업이라고 밝혔어요.",
        "회사는 주력 제품이 DRAM과 NAND 중심의 메모리 반도체이며 파운드리 사업도 한다고 보고했어요.",
        "회사는 미국, 중국, 싱가포르, 대만, 홍콩에 판매법인과 사무소를 운영한다고 적었어요.",
    ],
    "en": [
        "The company said it is a global semiconductor company with its headquarters in Icheon, "
        "Gyeonggi Province.",
        "The company reported that its main products are memory semiconductors centered on DRAM "
        "and NAND, and it also runs a Foundry business.",
        "The company stated that it operates sales subsidiaries and offices in the United States, "
        "China, Singapore, Taiwan, and Hong Kong.",
    ],
}
DISPOSAL = (
    "Filing title: 주요사항보고서(자기주식처분결정)\n\nFiling text:\n자기주식 처분 결정 "
    "1. 처분예정주식(주) 보통주식 917,385 5. 처분목적 2026년 임금협상 결과에 따른 주식지급 "
    "6. 처분방법 기 타(주) 917,385 7. 처분상대방 직원 61,159명 13. 기타 투자판단에 참고할 사항 "
    "- 본 자기주식 처분 결정은 2026년 임금협상 결과에 따라 주식을 지급하기 위한 건으로, "
    "정기 주주총회에서 승인받은 자기주식 보유ㆍ처분 계획에 따른 처분임."
)
DISPOSAL_LINES = {
    "ko": ["회사는 임금협상 결과에 따라 직원에게 자기주식을 처분하기로 결정했어요"],
    "en": ["The company decided to dispose of treasury shares to employees based on the wage "
           "negotiation results."],
}  # fmt: skip
DIVIDEND = (
    "Filing title: 8-K\n\nFiling text:\nItem 8.01. Other Events\nThe Board of Directors declared "
    "a quarterly cash dividend on the Company's common stock and approved a quarterly increase "
    "from $1.30 to $1.47 per share. The dividend is payable May 15, 2026, to shareholders of "
    "record at the close of business on May 1, 2026."
)
CLARIFICATION = (
    "Filing title: 풍문또는보도에대한해명(미확정)\n\nFiling text:\n1. 풍문 또는 보도의 내용 "
    "[단독] LG전자 美자회사 베어로보틱스, 나스닥 상장 도전 2. 풍문 또는 보도의 매체 한국경제 "
    "4. 풍문 또는 보도의 내용에 대한 해명내용 - 당사의 해외 종속회사인 베어로보틱스는 해외 "
    "상장과 관련하여 결정된 바가 없습니다. - 추후 구체적인 내용이 확정되는 시점 또는 1개월 "
    "이내 재공시 하겠습니다."
)


def verdicts(lines: dict[str, list[str]], source: str) -> dict[str, list[str]]:
    return {lang: [r.verdict for r in rs] for lang, rs in f.check_section(lines, source).items()}


# -- words and terms -----------------------------------------------------------------------------


def test_korean_stems_drop_particles_and_endings() -> None:
    assert "이천시" in f.ko_stems("이천시에")
    assert "결정" in f.ko_stems("결정되거나")
    assert "승용" in f.ko_stems("승용차와")  # a compound the filing writes short


def test_terms_resolve_to_one_id_in_both_languages() -> None:
    lexicon = f.load_lexicon()

    def ids(text: str) -> list[str]:
        return [term for term, _, _ in f.scan_terms(text, lexicon)]

    assert ids("파운드리") == ids("Foundry") == ["product.foundry"]
    assert ids("중화권") == ids("Greater China") == ["place.greater_china"]
    assert ids("Greater China and China") == ["place.greater_china", "place.china"]
    assert ids("아시아 태평양") == ids("Asia-Pacific") == ["place.asia_pacific"]
    assert ids("美자회사") == ["place.us", "term.subsidiary"]
    assert ids("U.S. and US") == ["place.us", "place.us"]
    assert ids("let us") == []  # an acronym keeps its case


def test_look_alike_words_are_not_terms() -> None:
    lexicon = f.load_lexicon()
    assert f.scan_terms("부산물", lexicon) == []  # a by-product, not Busan
    assert f.scan_terms("사유로", lexicon) == []  # a reason, not the euro
    assert f.scan_terms("이 중 동일", lexicon) == []  # not 중동 across a space
    assert [t for t, _, _ in f.scan_terms("대중국 수출", lexicon)] == ["place.china"]


def test_a_term_inside_a_compound_and_a_hanja_country() -> None:
    lexicon = f.load_lexicon()
    ids = [t for t, _, _ in f.scan_terms("日 키옥시아 지분 차익 특별배당 추진", lexicon)]
    assert ids == ["place.japan", "term.special", "term.dividend"]


def test_equivalences_added_for_the_december_study_edition() -> None:
    """D134: each pair resolves to one id in either language."""
    lexicon = f.load_lexicon()

    def ids(text: str) -> list[str]:
        return [term for term, _, _ in f.scan_terms(text, lexicon)]

    assert ids("D램") == ids("디램") == ids("DRAM") == ["product.dram"]
    assert ids("미국 D램 팹") == ["place.us", "product.dram"]
    # The English name is one entry, so its Korea is not read as the place.
    assert ids("사회복지공동모금회") == ids("Community Chest of Korea")
    assert ids("Community Chest of Korea") == ["term.community_chest_of_korea"]
    assert ids("Korea and the Community Chest of Korea") == [
        "place.korea", "term.community_chest_of_korea"]  # fmt: skip
    assert ids("잠정치") == ids("가마감수치") == ids("preliminary") == ids("provisional")
    assert ids("preliminary") == ["term.provisional"]
    assert ids("감소") == ids("줄었다") == ids("decrease") == ids("fell") == ["term.decrease"]
    assert ids("증가") == ids("늘었다") == ids("increase") == ids("rose") == ["term.increase"]
    assert ids("전년 동월") == ["term.same_month"] == ids("same month")
    assert ids("변경") == ids("변동") == ids("바뀔") == ids("change") == ["term.change"]
    assert ids("동월") == ids("same month")


def test_the_dram_sign_does_not_loosen_the_product_check() -> None:
    source = "Filing text:\n당사는 오하이오주에 D램 생산공장을 추진한 사실이 없습니다."
    lines = {"en": ["The company said it has not decided on a DRAM plant in Ohio."]}
    assert verdicts(lines, source)["en"] != [f.UNSUPPORTED]
    other = "Filing text:\n당사는 오하이오주에 낸드 생산공장을 추진한 사실이 없습니다."
    assert verdicts(lines, other)["en"] == [f.UNSUPPORTED]  # NAND is not DRAM


def test_a_provisional_caveat_is_supported_by_the_filing_wording() -> None:
    source = ("Filing text:\n※ 동 정보는 잠정치로서 향후 확정치와는 다를 수 있음.\n"
              "※ 상기 내용은 가마감수치로 변경될 수 있음.")  # fmt: skip
    lines = {"ko": ["회사는 잠정 수치가 바뀔 수 있다고 밝혔어요."],
             "en": ["The company said the preliminary figures may change."]}  # fmt: skip
    assert verdicts(lines, source) == {"ko": [f.SUPPORTED], "en": [f.SUPPORTED]}


def test_a_year_on_year_decrease_in_other_words_is_not_dropped() -> None:
    source = "Filing text:\n- '26년 11월 전 세계 시장서 총 331,494대 판매, 전년 동월 대비 5.9% 감소"
    lines = {"ko": ["회사는 전 세계 시장 판매 대수가 줄었다고 밝혔어요."],
             "en": ["The company said worldwide sales fell from the same month a year earlier."]}  # fmt: skip
    assert verdicts(lines, source)["ko"] == [f.SUPPORTED]
    flipped = {"ko": ["회사는 전 세계 판매가 전년 동월 대비 늘었다고 밝혔어요."]}
    assert verdicts(flipped, source)["ko"] != [f.SUPPORTED]  # direction still matters


def test_the_donation_recipient_is_the_same_organization_in_both_languages() -> None:
    source = "Filing text:\n1. 제목 사회복지공동모금회 연말성금 출연"
    lines = {"ko": ["회사는 사회복지공동모금회에 연말성금을 출연하기로 했어요."],
             "en": ["The company disclosed a year-end donation to the Community Chest of Korea."]}  # fmt: skip
    assert verdicts(lines, source)["en"] != [f.UNSUPPORTED]


def test_an_acronym_the_source_spells_out_is_supported() -> None:
    source = ("Filing text:\nEach Global Note will be payable to Cede & Co., as nominee of The "
              "Depository Trust Company.")  # fmt: skip
    lines = {"en": ["The company said the global notes are payable to Cede & Co. as nominee of "
                    "DTC."]}  # fmt: skip
    assert verdicts(lines, source)["en"] == [f.SUPPORTED]
    lines = {"en": ["The company said the global notes are payable to Cede & Co. as nominee of "
                    "NYSE."]}  # fmt: skip
    assert verdicts(lines, source)["en"] == [f.UNSUPPORTED]


def test_sentences_keep_offsets_and_decimals() -> None:
    text = "주요사항보고서 6.4 현대자동차 5. 처분목적 임금협상 결과. 6. 처분방법 기타"
    sentences = f.split_sentences(text)
    assert all(text[s.start : s.end] == s.text for s in sentences)
    assert any("6.4 현대자동차" in s.text for s in sentences)
    assert [s.text for s in sentences if s.text.startswith("5.")] == ["5. 처분목적 임금협상 결과."]


def test_a_dot_between_a_latin_name_and_hangul_is_not_a_sentence_end() -> None:
    # NAVER, dart:20261027800510: "L.P." is a name, so the sentence runs on after it.
    text = ("- 본 공시는 당사 및 당사의 종속회사인 네이버클라우드(주)가 Green Holding L.P.와 체결한 "
            "투자 및 운영계약에 관한 것입니다. Brookfield는 Green Holding L.P.를 통하여 국내에 "
            "투자목적회사를 설립할 예정입니다. 채권자는 Abc Pte. Ltd.(이하 '회사')에서 변경됩니다.")  # fmt: skip
    sentences = f.split_sentences(text)
    assert all(text[s.start : s.end] == s.text for s in sentences)
    starts = ("- 본 공시는", "Brookfield는", "채권자는 Abc Pte. Ltd.(이하")
    assert len(sentences) == len(starts)
    assert all(s.text.startswith(start) for s, start in zip(sentences, starts, strict=True))
    # A sentence that ends in Hangul before the next one still ends there.
    assert len(f.split_sentences("결정하였습니다.이사회는 승인하였습니다.")) == 2


def test_a_soft_wrapped_line_is_not_a_sentence_end() -> None:
    # An 8-K's text keeps the printed line breaks; a line that runs on is one sentence.
    text = ("Item 5.07 Submission of Matters to a Vote of Security Holders\n"
            "The compensation of our named executive officers\n"
            "as disclosed in the proxy statement was approved in an advisory vote, as set\n"
            "forth below:\n"
            "The transaction is subject to certain closing conditions, including\n"
            "receipt of required regulatory approvals.\n\n"
            "[Item 9.01 Financial Statements and Exhibits]\n"
            "exhibits are filed with this report.\n"
            "- the press release,\n"
            "dated July 30, 2026.\n"
            "$2,250,000,000 aggregate principal amount of its 6.250%\n"
            "notes due 2066.")  # fmt: skip
    sentences = f.split_sentences(text)
    assert all(text[s.start : s.end] == s.text for s in sentences)
    assert [s.text for s in sentences] == [
        "Item 5.07 Submission of Matters to a Vote of Security Holders",
        "The compensation of our named executive officers\nas disclosed in the proxy statement "
        "was approved in an advisory vote, as set\nforth below:",
        "The transaction is subject to certain closing conditions, including\nreceipt of "
        "required regulatory approvals.",
        # "[Item 9.01 Financial Statements and Exhibits]" is a label the pipeline added (D103).
        "exhibits are filed with this report.",
        "- the press release,\ndated July 30, 2026.",
        "$2,250,000,000 aggregate principal amount of its 6.250%\nnotes due 2066.",
    ]


def test_a_quoted_or_attached_list_number_is_not_a_sentence_end() -> None:
    # DART notes point back at a numbered field: "상기 '4. …'은", "상기4. 및 5.와", "'2.…'".
    text = ("3. 상기 '4. 채무보증내역-채무보증금액'은 채무금액의 당사 지분비율에 해당하는 금액임. "
            "- 상기4. 및 5.와 관련하여 당사는 주식기준보상 제도를 운영 중임. "
            "'2.금전대여내역'의 금액은 변동될 수 있음. 그 결과는 순위다. 다음 문장임.")  # fmt: skip
    assert [s.text for s in f.split_sentences(text)] == [
        "3. 상기 '4. 채무보증내역-채무보증금액'은 채무금액의 당사 지분비율에 해당하는 금액임.",
        "- 상기4. 및 5.와 관련하여 당사는 주식기준보상 제도를 운영 중임.",
        "'2.금전대여내역'의 금액은 변동될 수 있음.",
        "그 결과는 순위다.",
        "다음 문장임.",
    ]


def test_the_lines_the_pipeline_adds_are_not_sentences() -> None:
    # The title and text labels, the report name and section labels come from
    # app.build.model and app.clients.sec_8k, not from the filing (D103).
    event = "Filing title: 타인에대한채무보증결정\n\nFiling text:\n[8-K]\n이사회 결의로 채무보증을 결정함."
    assert [s.text for s in f.split_sentences(event)] == ["이사회 결의로 채무보증을 결정함."]
    annual = "Report: Form 10-K\n\n[Item 1. Business]\nThe Company designs smartphones."
    assert [s.text for s in f.split_sentences(annual)] == ["The Company designs smartphones."]
    # A bracket inside a sentence stays: only a line that is the label alone is left out.
    inline = "[변경 후 대표이사의 약력]은 아래와 같음."
    assert [s.text for s in f.split_sentences(inline)] == [inline]


def test_a_line_break_inside_an_open_quote_or_bracket_runs_on() -> None:
    text = ("Notes due 2036 (the “2036\nNotes”), issued under the Indenture with the “Prior\n"
            "Trustee”).\nCloud Services\nThe Company’s cloud services store content.")  # fmt: skip
    assert [s.text for s in f.split_sentences(text)] == [
        "Notes due 2036 (the “2036\nNotes”), issued under the Indenture with the “Prior\n"
        "Trustee”).",
        "Cloud Services",
        "The Company’s cloud services store content.",
    ]


def test_a_time_of_day_is_not_a_sentence_end() -> None:
    text = "The call starts at 4:30 p.m. Central Time (5:30 p.m. Eastern Time) on the day."
    assert [s.text for s in f.split_sentences(text)] == [text]


def test_a_list_marker_inside_a_quoted_reference_is_not_a_cut() -> None:
    text = ("- 상기 '8. 취득전 자기주식보유현황 - 기타취득(보통주식)' 자기주식수는 교환사채 상환분임. "
            "상세 내용은 'II. 사업의 내용 - 2. 주요제품 및 서비스'를 참조하시기 바랍니다. "
            "자세한 사항은 『Ⅲ. 재무에 관한 사항 중 3. 연결재무제표 주석』에 기재하였습니다. "
            "2. 처분목적 - 주주가치 제고")  # fmt: skip
    assert [s.text for s in f.split_sentences(text)] == [
        "- 상기 '8. 취득전 자기주식보유현황 - 기타취득(보통주식)' 자기주식수는 교환사채 상환분임.",
        "상세 내용은 'II. 사업의 내용 - 2. 주요제품 및 서비스'를 참조하시기 바랍니다.",
        "자세한 사항은 『Ⅲ. 재무에 관한 사항 중 3. 연결재무제표 주석』에 기재하였습니다.",
        "2. 처분목적",
        "- 주주가치 제고",
    ]


def test_a_date_before_a_particle_is_not_a_sentence_end() -> None:
    text = "기준일 2024.12.31.이 속하는 사업연도의 배당금임. 다음 항목임."
    assert [s.text for s in f.split_sentences(text)] == [
        "기준일 2024.12.31.이 속하는 사업연도의 배당금임.",
        "다음 항목임.",
    ]


def test_english_references_and_abbreviations_before_a_lowercase_word_run_on() -> None:
    text = ("(see General Instruction A.2. below): Adj. operating income rose. "
            'Read it with "Item 1A. Risk Factors" and "Item 1. Business" above. '
            'Brands include "Wonder Nation." The Company also sells online.')  # fmt: skip
    assert [s.text for s in f.split_sentences(text)] == [
        "(see General Instruction A.2. below): Adj. operating income rose.",
        'Read it with "Item 1A. Risk Factors" and "Item 1. Business" above.',
        'Brands include "Wonder Nation."',
        "The Company also sells online.",
    ]


def test_a_bullet_alone_on_its_line_and_a_line_after_a_bracket_run_on() -> None:
    text = ("Factors such as:\n•\nintense competition in all of our markets.\n"
            "Pursuant to Section 13 or 15(d)\nof the Securities Exchange Act of 1934")  # fmt: skip
    assert [s.text for s in f.split_sentences(text)] == [
        "Factors such as:",
        "•\nintense competition in all of our markets.",
        "Pursuant to Section 13 or 15(d)\nof the Securities Exchange Act of 1934",
    ]


# -- verdicts ------------------------------------------------------------------------------------


def test_korean_and_cross_language_lines_are_supported() -> None:
    results = f.check_section(SKHYNIX_LINES, SKHYNIX)
    assert [r.verdict for r in results["ko"]] == [f.SUPPORTED] * 3
    assert [r.verdict for r in results["en"]] == [f.SUPPORTED] * 3
    assert {r.method for r in results["en"]} == {"pivot"}
    # The span is the source sentence, by offset.
    span = results["ko"][0].spans[0]
    assert SKHYNIX[span.start : span.end] == span.text and "이천시" in span.text


def test_english_lines_against_english_source() -> None:
    lines = {
        "en": ["The company said its Board of Directors declared a quarterly cash dividend on "
               "common stock."],
        "ko": ["회사는 이사회가 보통주에 대해 분기 현금 배당을 결정했다고 밝혔어요"],
    }  # fmt: skip
    assert verdicts(lines, DIVIDEND) == {"en": [f.SUPPORTED], "ko": [f.SUPPORTED]}


def test_a_place_the_source_never_names_is_unsupported() -> None:
    swapped = {
        "ko": [SKHYNIX_LINES["ko"][2].replace("싱가포르", "일본")],
        "en": [SKHYNIX_LINES["en"][2].replace("Singapore", "Japan")],
    }
    results = f.check_section(swapped, SKHYNIX)
    assert [r.verdict for r in results["ko"]] == [f.UNSUPPORTED]
    assert [r.verdict for r in results["en"]] == [f.UNSUPPORTED]
    assert "place.japan" in results["ko"][0].reasons[0]


def test_an_english_place_is_checked_against_a_korean_source() -> None:
    lines = {"ko": SKHYNIX_LINES["ko"][:1], "en": ["The company said it is a global semiconductor "
             "company with its headquarters in Icheon and offices in Germany."]}  # fmt: skip
    assert verdicts(lines, SKHYNIX)["en"] == [f.UNSUPPORTED]


def test_a_number_the_source_does_not_state_is_unsupported() -> None:
    lines = {"en": ["The company approved a quarterly increase from $1.30 to $1.62 per share."]}
    assert verdicts(lines, DIVIDEND)["en"] == [f.UNSUPPORTED]
    lines = {"en": ["The company approved a quarterly increase from $1.30 to $1.47 per share."]}
    assert verdicts(lines, DIVIDEND)["en"] == [f.SUPPORTED]


def test_a_rival_action_is_unsupported() -> None:
    assert verdicts(DISPOSAL_LINES, DISPOSAL) == {"ko": [f.SUPPORTED], "en": [f.SUPPORTED]}
    cancel = {
        "ko": ["회사는 임금협상 결과에 따라 직원에게 자기주식을 소각하기로 결정했어요"],
        "en": ["The company decided to cancel treasury shares based on the wage negotiation "
               "results."],
    }  # fmt: skip
    assert verdicts(cancel, DISPOSAL) == {"ko": [f.UNSUPPORTED], "en": [f.UNSUPPORTED]}
    special = {"en": ["The company said its Board declared a special cash dividend."]}
    assert verdicts(special, DIVIDEND)["en"] == [f.UNSUPPORTED]


def test_a_flipped_negation_is_flagged() -> None:
    faithful = {"ko": ["회사는 베어로보틱스의 해외 상장에 관해 결정된 사항이 없다고 밝혔어요."]}
    assert verdicts(faithful, CLARIFICATION)["ko"] == [f.SUPPORTED]
    flipped = {"ko": ["회사는 베어로보틱스의 나스닥 상장을 결정했다고 밝혔어요."]}
    result = f.check_section(flipped, CLARIFICATION)["ko"][0]
    assert result.verdict == f.PARTLY and "negation differs" in result.reasons


def test_hanja_and_refiling_wording_are_supported() -> None:
    lines = {
        "ko": ["회사는 한국경제가 미국 자회사 베어로보틱스의 나스닥 상장 추진을 보도했다고 밝혔어요.",
               "회사는 내용이 확정되거나 공시에서 정한 기한이 되면 다시 공시할 계획이라고 밝혔어요."],
        "en": ["The company said the Korea Economic Daily reported that its US subsidiary Bear "
               "Robotics was pursuing a Nasdaq listing.",
               "The company said it plans to file again when details are finalized or by the "
               "deadline it disclosed."],
    }  # fmt: skip
    assert verdicts(lines, CLARIFICATION) == {"ko": [f.SUPPORTED] * 2, "en": [f.SUPPORTED] * 2}


def test_an_ambiguous_korean_word_does_not_block() -> None:
    source = "Filing text:\nIn the fourth quarter, we produced over 434,000 vehicles and delivered "
    source += "over 418,000 vehicles."
    lines = {
        "en": ["The company reported quarterly production and deliveries of vehicles."],
        "ko": ["회사는 분기 차량 생산과 인도를 보고했어요"],  # 인도: delivery here, not India
    }
    assert verdicts(lines, source)["ko"] != [f.UNSUPPORTED]


def test_template_and_missing_source_rows() -> None:
    row = {"filing_id": "dart:1", "section": "summary", "input_sha256": "a" * 64,
           "review_state": "staged", "line1": "회사는 자기주식을 처분하기로 결정했어요",
           "line2": None, "line3": None}  # fmt: skip
    rows = [{**row, "lang": "ko", "model": "template"}]
    assert [r["verdict"] for r in f.check_pair(rows, f.Source("x"))] == [f.TEMPLATE]
    rows = [{**row, "lang": "ko", "model": "qwen/qwen3.8-27b"}]
    assert [r["verdict"] for r in f.check_pair(rows, None)] == [f.NO_SOURCE]


def test_records_carry_hashes_spans_and_version() -> None:
    rows = [
        {"filing_id": "dart:20260317000635", "section": "business", "lang": lang,
         "model": "qwen/qwen3.8-27b", "review_state": "approved", "input_sha256": "b" * 64,
         **{f"line{n}": line for n, line in enumerate(SKHYNIX_LINES[lang], start=1)}}
        for lang in ("ko", "en")
    ]  # fmt: skip
    records = f.check_rows(rows, {("dart:20260317000635", "business"): f.Source(SKHYNIX)})
    assert len(records) == 6
    first = next(r for r in records if r["lang"] == "ko" and r["line_no"] == 1)
    assert first["line_sha256"] == f.line_sha256(SKHYNIX_LINES["ko"][0])
    assert first["aligner_version"] == f.ALIGNER_VERSION
    assert first["coverage"] == "1.00"
    span = first["spans"][0]
    assert SKHYNIX[span["start"] : span["end"]] == span["text"]


# -- release gate --------------------------------------------------------------------------------


def _summary(line1: str, lang: str = "ko") -> dict[str, object]:
    return {"filing_id": "dart:1", "lang": lang, "section": "summary", "line1": line1,
            "line2": None, "line3": None, "input_sha256": "c" * 64}  # fmt: skip


def _record(line: str, verdict: str, **extra: object) -> dict[str, object]:
    return {"filing_id": "dart:1", "lang": "ko", "section": "summary", "line_no": 1,
            "line_sha256": f.line_sha256(line), "input_sha256": "c" * 64, "verdict": verdict,
            "aligner_version": f.ALIGNER_VERSION, "reasons": ["not in source: place.japan"],
            **extra}  # fmt: skip


@pytest.mark.parametrize(
    ("verdict", "policy", "blocked"),
    [
        (f.UNSUPPORTED, "unsupported", True),
        (f.PARTLY, "unsupported", False),
        (f.PARTLY, "partly", True),
        (f.SUPPORTED, "partly", False),
        (f.TEMPLATE, "partly", False),
        (f.NO_SOURCE, "unsupported", True),
        (f.UNSUPPORTED, "warn", False),
        (f.UNSUPPORTED, "off", False),
    ],
)
def test_the_policy_decides_what_blocks(verdict: str, policy: str, blocked: bool) -> None:
    line = "회사는 일본에 판매법인을 둔다고 밝혔어요"
    gate = f.ReleaseGate([_record(line, verdict)], policy)
    problems = gate.problems([_summary(line)])
    assert bool(problems) is blocked
    if blocked:
        assert problems[0].startswith(f"dart:1 ko/summary line 1: faithfulness {verdict}")


def test_a_line_needs_a_record_for_its_exact_text_and_aligner() -> None:
    line = "회사는 자기주식을 처분하기로 결정했어요"
    gate = f.ReleaseGate([_record("다른 문장", f.SUPPORTED)])
    assert "no faithfulness record" in gate.problems([_summary(line)])[0]
    old = f.ReleaseGate([_record(line, f.SUPPORTED, aligner_version="f0")])
    assert "no faithfulness record" in old.problems([_summary(line)])[0]
    assert f.ReleaseGate([_record(line, f.SUPPORTED)]).problems([_summary(line)]) == []


def test_an_owner_accepted_line_passes_and_is_counted() -> None:
    line = "회사는 일본에 판매법인을 둔다고 밝혔어요"
    accepted = [{"filing_id": "dart:1", "lang": "ko", "section": "summary", "line_no": 1,
                 "line_sha256": f.line_sha256(line), "input_sha256": "c" * 64,
                 "note": "the filing's table names Japan"}]  # fmt: skip
    gate = f.ReleaseGate([_record(line, f.UNSUPPORTED)], "unsupported", accepted)
    assert gate.problems([_summary(line)]) == []
    assert "accepted 1" in gate.notes[0]


def test_an_unknown_policy_is_refused() -> None:
    assert "is not one of" in f.ReleaseGate([], "strict").problems([])[0]


def test_records_round_trip_through_the_report_file(tmp_path) -> None:
    path = tmp_path / "faithfulness.jsonl"
    f.write_records(path, [_record("b", f.SUPPORTED), _record("a", f.PARTLY, line_no=0)])
    assert [r["line_no"] for r in f.read_records(path)] == [0, 1]
    assert f.read_records(tmp_path / "missing.jsonl") == []


def test_accept_writes_one_entry_per_line(tmp_path) -> None:
    rows = tmp_path / "approved.jsonl"
    rows.write_text(json.dumps({**_summary("회사는 일본에 판매법인을 둔다고 밝혔어요"),
                                "review_state": "approved"}, ensure_ascii=False) + "\n",
                    encoding="utf-8")  # fmt: skip
    accepted = tmp_path / "accepted.jsonl"
    args = ["accept", "--filing", "dart:1", "--section", "summary", "--lang", "ko", "--line",
            "1", "--note", "checked", "--rows", str(rows), "--accepted", str(accepted)]  # fmt: skip
    assert f.run(args) == 0 and f.run(args) == 0
    assert len(f.read_records(accepted)) == 1
    assert f.run([*args[:8], "2", *args[9:]]) == 1  # no line two


# -- eval ----------------------------------------------------------------------------------------


def test_the_eval_reproduces_the_recorded_numbers() -> None:
    """The numbers of D97 as updated by D134 (lexicon 2). Change them only with a new aligner
    version or a new version of contracts/faithfulness-lexicon.json."""
    result = f.run_eval()
    assert len(result.pairs) == 73
    assert result.confusion() == {
        "supported": {"supported": 41, "partly": 4, "unsupported": 0},
        "partly": {"supported": 3, "partly": 1, "unsupported": 0},
        "unsupported": {"supported": 5, "partly": 5, "unsupported": 14},
    }
    unsupported = frozenset({f.UNSUPPORTED})
    assert result.precision_recall(unsupported) == (14, 14, 24)
    assert result.subset(split="dev").precision_recall(unsupported) == (10, 10, 15)
    assert result.subset(split="test").precision_recall(unsupported) == (4, 4, 9)
    flagged = frozenset({f.PARTLY, f.UNSUPPORTED})
    assert result.precision_recall(flagged) == (20, 24, 28)
    assert result.subset(split="test").precision_recall(flagged) == (6, 10, 11)


def test_review_signals_cover_the_ten_misses_without_changing_release_verdicts():
    pairs = f.run_eval().pairs
    missed = [(case["id"], line) for case, gold, line in pairs
              if gold == f.UNSUPPORTED and line.verdict != gold]
    assert len(missed) == 10
    for name, line in missed:
        assert f.review_signals(line), (name, line.lang)
    assert sum(bool(f.review_signals(line)) for _, gold, line in pairs
               if gold == f.SUPPORTED) <= 2


@pytest.mark.parametrize(("lang", "sentence"), [
    ("en", "The board granted stock options to employees."),
    ("en", "The board approved an annual cash incentive."),
    ("ko", "회사는 임직원에게 주식매수선택권을 부여했어요."),
    ("ko", "회사는 수소전기차 생산 계획을 발표했어요."),
    ("ko", "한국일보가 신규 공장 계획을 보도했어요."),
])
def test_supported_control_claims_do_not_trigger_review(lang, sentence):
    result = f.check_section({lang: [sentence]}, sentence)[lang][0]
    assert result.verdict == f.SUPPORTED
    assert not f.review_signals(result)
