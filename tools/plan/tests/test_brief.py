from tools.plan.brief import build_brief, protocol_sections

PROTOCOL = """# Wire Protocol

## 1. Discovery (mDNS)

mdns text

## 2. Control channel (TCP)

### 2.1 Framing

framing text

### 2.4 Pairing

pairing text

## 3. Media channel (UDP)

### 3.1 Packet

packet text
"""

TASK = {"id": "T9.1", "title": "x", "agent": "tv-engineer", "tier": "M",
        "deps": ["T1.1"], "raw": "| T9.1 | thing (§2.1) | tv-engineer | M | T1.1 |"}


def titles(text):
    return [s[0] for s in protocol_sections(PROTOCOL, text)]


def test_section_sign_number_selects_that_section():
    assert titles("uses §2.1") == ["2.1 Framing"]


def test_top_level_section_number_includes_its_subsections():
    assert titles("see §2") == ["2. Control channel (TCP)", "2.1 Framing", "2.4 Pairing"]


def test_keyword_from_header_title_selects_section():
    assert titles("PIN pairing flow") == ["2.4 Pairing"]


def test_generic_words_do_not_select_sections():
    assert titles("the control channel and media") == []


def test_no_reference_means_no_sections():
    assert titles("unrelated task") == []


def test_section_body_is_returned():
    assert "framing text" in protocol_sections(PROTOCOL, "§2.1")[0][1]


def test_brief_contains_row_deps_and_sections():
    brief = build_brief(TASK, PROTOCOL)
    assert TASK["raw"] in brief
    assert "T1.1" in brief
    assert "framing text" in brief


def test_brief_omits_protocol_heading_when_no_section_matches():
    task = dict(TASK, raw="| T9.1 | thing | tv-engineer | M | — |", deps=[])
    brief = build_brief(task, PROTOCOL)
    assert "protocol.md" not in brief
    assert "Dependencies: none" in brief


def test_report_template_is_at_most_ten_lines():
    brief = build_brief(TASK, PROTOCOL)
    template = brief.split("## Report template\n", 1)[1]
    lines = [l for l in template.splitlines() if l.strip()]
    assert 1 <= len(lines) <= 10
    for word in ("branch", "commits", "gate", "questions"):
        assert word in template.lower()
