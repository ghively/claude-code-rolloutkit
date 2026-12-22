"""Unit tests for hooks/northwind_guard.py.

Run with:  python3 -m pytest tests/

Fake secrets are built at runtime from pieces, so no complete secret-shaped
string is ever stored in this repository. Card numbers are from the public
test sets that card networks and payment processors publish.
"""

import json
import os
import shutil
import subprocess
import sys
import time

import pytest

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO, "hooks"))

import northwind_guard as guard  # noqa: E402

# Public test card numbers.
VISA_TEST = "4111111111111111"
MASTERCARD_TEST = "5555555555554444"
AMEX_TEST = "378282246310005"
LUHN_INVALID = "4111111111111112"  # one digit off from the Visa test number

# Fake secrets, assembled at runtime.
FAKE_AWS_KEY_ID = "AKIA" + "IOSFODNN7" + "EXAMPLE"  # AWS's documented example key ID
FAKE_PRIVATE_KEY_HEADER = "-----BEGIN " + "RSA PRIVATE KEY-----"
FAKE_GITHUB_TOKEN = "gh" + "p_" + "x" * 36
FAKE_GITHUB_PAT = "github" + "_pat_" + "Y" * 30


# --- Luhn and card detection -------------------------------------------------

@pytest.mark.parametrize("number", [VISA_TEST, MASTERCARD_TEST, AMEX_TEST])
def test_luhn_accepts_test_cards(number):
    assert guard.luhn_is_valid(number)


def test_luhn_rejects_off_by_one():
    assert not guard.luhn_is_valid(LUHN_INVALID)


@pytest.mark.parametrize("number", [VISA_TEST, MASTERCARD_TEST, AMEX_TEST])
def test_finds_plain_test_cards(number):
    found = guard.find_card_numbers("charge card " + number + " now")
    assert [digits for _s, _e, digits in found] == [number]


@pytest.mark.parametrize("text", [
    "4111-1111-1111-1111",
    "4111 1111 1111 1111",
    "5555 5555 5555 4444",
    "3782-822463-10005",
])
def test_finds_cards_with_separators(text):
    assert len(guard.find_card_numbers(text)) == 1


def test_ignores_luhn_invalid_digits():
    assert guard.find_card_numbers("order " + LUHN_INVALID) == []


def test_ignores_millisecond_timestamps():
    # 13 digits that start with 1 do not look like a card brand.
    assert guard.find_card_numbers("created_at = 1700000000000") == []


def test_ignores_short_numbers_and_phone_numbers():
    assert guard.find_card_numbers("call 615-555-0100 or use id 123456789012") == []


def test_finds_card_glued_to_extra_digit_group():
    found = guard.find_card_numbers("pan 4111 1111 1111 1111 12")
    assert [digits for _s, _e, digits in found] == [VISA_TEST]


def test_does_not_match_inside_a_longer_digit_run():
    # The Visa number with extra digits on both sides is not a card number.
    assert guard.find_card_numbers("9" + VISA_TEST + "9") == []


@pytest.mark.parametrize("text", [
    "2026-12-22 4111 1111 1111 1111 declined",
    "2026-12-22 4111111111111111 declined",
    "2026-12-22 4111-1111-1111-1111 declined",
    "order 1001 4111 1111 1111 1111",
    "03 28 4111 1111 1111 1111",
    "123456789012 4111 1111 1111 1111",
    "terminal 7 batch 12 0042 4111 1111 1111 1111 12 27",
])
def test_finds_card_after_other_digits(text):
    assert VISA_TEST in [digits for _s, _e, digits in guard.find_card_numbers(text)]
    assert "1111 1111" not in guard.mask(text)[0]
    assert VISA_TEST not in guard.mask(text)[0]


@pytest.mark.parametrize("separator", [".", "_", "\u00a0", "\u202f", "\u2011", "\u2013"])
def test_finds_cards_with_other_separators(separator):
    assert guard.scan("pan " + separator.join(["4111", "1111", "1111", "1111"])) == ["card number ending 1111"]
    assert guard.scan("pan " + separator.join(["3782", "822463", "10005"])) == ["card number ending 0005"]


@pytest.mark.parametrize("text", [
    # Timestamps
    "2026-12-22 14:05:33.123456",
    "2026-12-22T14:05:33.123456789Z",
    "20261222140533",
    "2026-12-22 1766412333000 41873 200",
    "ts=1766412333000 ts=1766412333000000 ts=1766412333000000000",
    "22 12 2026 14 05 33",
    # IDs
    "550e8400-e29b-41d4-a716-446655440000",
    "order 1001 2002 3003",
    "order 2026-12-22-000417 batch 88120044",
    "account 123456789012 in us-east-1",
    "commit 5e0209e4b7c1d2f3a4b5c6d7e8f9a0b1c2d3e4f5",
    "ticket 4111 1111 1111 1112",
    # Ordinary numbers
    "1024 2048 4096 8192 16384 32768",
    "2021 2022 2023 2024 2025 2026",
    "3.14159265358979",
    "10.0.0.1 192.168.100.200 5432",
    "+1 615-555-0100",
    "4.18.0-553.16.1",
    "1_000_000_000",
    "4  8  15  16  23  42",
])
def test_ignores_timestamps_ids_and_ordinary_numbers(text):
    assert guard.find_card_numbers(text) == []
    assert guard.mask(text) == (text, 0)


def test_padded_number_columns_are_not_joined():
    # Two spaces or a tab usually separate table columns, not card digits.
    assert guard.scan("4111  1111  1111  1111") == []
    assert guard.scan("4111\t1111\t1111\t1111") == []


# --- Secret detection ----------------------------------------------------------

def labels(text):
    return sorted({label for _s, _e, label in guard.find_secrets(text)})


def test_finds_aws_access_key_id():
    assert labels("aws_access_key_id = " + FAKE_AWS_KEY_ID) == ["aws_access_key_id"]


def test_finds_private_key_header():
    assert labels(FAKE_PRIVATE_KEY_HEADER + "\nMIIE...") == ["private_key"]


def test_finds_github_tokens():
    assert labels("token: " + FAKE_GITHUB_TOKEN) == ["github_token"]
    assert labels(FAKE_GITHUB_PAT) == ["github_token"]


@pytest.mark.parametrize("text", [
    "password=Tr0ub4dor3",
    "DB_PASSWORD=Tr0ub4dor3",
    'password = "Tr0ub4dor3"',
    '{"password": "Tr0ub4dor3"}',
    "passwd: 'Tr0ub4dor3'",
    "DB_PASSWORD=Tr0ub$4dor3",
    "DB_PASSWORD=Tr0ub%4dor3",
])
def test_finds_password_assignments(text):
    assert labels(text) == ["password_assignment"]


@pytest.mark.parametrize("text", [
    'password = os.environ["DB_PASSWORD"]',
    "password=$DB_PASSWORD",
    "password=${DB_PASSWORD}",
    'password: "{{ vault_db_password }}"',
    "password = getpass.getpass()",
    "password=changeme",
    "function login(user: string, password: string) {}",
    "def login(user, password: Optional[str] = None):",
    "export OLDPWD=/home/dev/project",
    "user.password = req.body.password;",
    "connect(user=args.user, password=args.db_password, port=5432)",
    "password=%s",
    "password=%DB_PASSWORD%",
])
def test_ignores_password_references_and_placeholders(text):
    assert labels(text) == []


def test_normal_code_is_clean():
    code = (
        "def total(items):\n"
        "    return sum(item.price * item.qty for item in items)\n"
        "TIMEOUT_MS = 1700000000000\n"
    )
    assert guard.scan(code) == []


# --- Masking -------------------------------------------------------------------

def test_mask_keeps_last_four_digits():
    masked, count = guard.mask("pan=4111-1111-1111-1111 ok")
    assert masked == "pan=[CARD-1111] ok"
    assert count == 1


def test_mask_redacts_secrets():
    masked, count = guard.mask("key " + FAKE_AWS_KEY_ID)
    assert masked == "key [REDACTED:aws_access_key_id]"
    assert count == 1


FAKE_KEY_BODY = "FAKEKEYBODY1\nFAKEKEYBODY2 4111 1111 1111 1111\nFAKEKEYBODY3"
FAKE_PRIVATE_KEY_FOOTER = "-----END " + "RSA PRIVATE KEY-----"


def test_mask_covers_the_whole_private_key():
    text = "before\n" + FAKE_PRIVATE_KEY_HEADER + "\n" + FAKE_KEY_BODY + "\n" + FAKE_PRIVATE_KEY_FOOTER + "\nafter"
    assert guard.mask(text) == ("before\n[REDACTED:private_key]\nafter", 1)


def test_mask_covers_a_private_key_that_is_cut_off():
    text = "before\n" + FAKE_PRIVATE_KEY_HEADER + "\n" + FAKE_KEY_BODY
    assert guard.mask(text) == ("before\n[REDACTED:private_key]", 1)


def test_mask_covers_two_private_keys_and_keeps_text_between():
    key = FAKE_PRIVATE_KEY_HEADER + "\n" + "FAKEKEYBODY\n" + FAKE_PRIVATE_KEY_FOOTER
    assert guard.mask(key + " and " + key) == ("[REDACTED:private_key] and [REDACTED:private_key]", 2)


@pytest.mark.parametrize("text", [
    "a" * 200000,
    "7 " * 100000,
    "4111 " * 40000,
    "password=" + "x" * 200000,
])
def test_long_text_is_scanned_quickly(text):
    started = time.monotonic()
    guard.scan(text)
    guard.mask(text)
    assert time.monotonic() - started < 5


def test_findings_never_contain_the_full_number():
    findings = guard.scan("card " + VISA_TEST)
    assert findings == ["card number ending 1111"]
    assert VISA_TEST not in json.dumps(findings)


# --- Hook handlers -------------------------------------------------------------

def test_pre_tool_use_denies_card_in_write_content():
    event = {"tool_name": "Write", "tool_input": {"file_path": "/tmp/x.csv", "content": "id,pan\n1," + VISA_TEST}}
    result = guard.handle_pre_tool_use(event)
    assert result["hookSpecificOutput"]["hookEventName"] == "PreToolUse"
    assert result["hookSpecificOutput"]["permissionDecision"] == "deny"
    assert "ending 1111" in result["hookSpecificOutput"]["permissionDecisionReason"]


def test_pre_tool_use_scans_nested_mcp_input():
    event = {"tool_name": "mcp__tickets__create", "tool_input": {"fields": [{"body": "key " + FAKE_AWS_KEY_ID}]}}
    assert guard.handle_pre_tool_use(event)["hookSpecificOutput"]["permissionDecision"] == "deny"


@pytest.mark.parametrize("tool_input", [
    {"pan": int(VISA_TEST)},
    {"pan": float(VISA_TEST)},
    {"items": [{"pan": int(VISA_TEST)}]},
    {VISA_TEST: "x"},
])
def test_pre_tool_use_scans_numbers_and_keys(tool_input):
    event = {"tool_name": "mcp__pay__refund", "tool_input": tool_input}
    assert guard.handle_pre_tool_use(event)["hookSpecificOutput"]["permissionDecision"] == "deny"


@pytest.mark.parametrize("tool_input", [
    {"created_ms": 1766412333000, "created_us": 1766412333000000, "created_ns": 1766412333000000000},
    {"limit": 100, "offset": 0, "enabled": True, "parent": None},
    {"lat": 36.30477012345678, "lon": -86.62012345678901, "score": 4.111111111111111},
    {"order_id": int(LUHN_INVALID)},
])
def test_pre_tool_use_allows_ordinary_numbers(tool_input):
    assert guard.handle_pre_tool_use({"tool_name": "mcp__tickets__list", "tool_input": tool_input}) is None


def test_pre_tool_use_allows_clean_input():
    event = {"tool_name": "Bash", "tool_input": {"command": "npm test"}}
    assert guard.handle_pre_tool_use(event) is None


def test_user_prompt_submit_blocks_and_suppresses_prompt():
    result = guard.handle_user_prompt_submit({"prompt": "why does " + MASTERCARD_TEST + " fail?"})
    assert result["decision"] == "block"
    assert result["hookSpecificOutput"]["suppressOriginalPrompt"] is True


def test_post_tool_use_masks_bash_output_and_keeps_shape():
    event = {
        "tool_name": "Bash",
        "tool_response": {"stdout": "row: " + AMEX_TEST, "stderr": "", "interrupted": False, "isImage": False},
    }
    output = guard.handle_post_tool_use(event)["hookSpecificOutput"]["updatedToolOutput"]
    assert output == {"stdout": "row: [CARD-0005]", "stderr": "", "interrupted": False, "isImage": False}


def test_post_tool_use_masks_failed_command_output():
    # Claude Code sends the output of a failed command as one string.
    event = {"tool_name": "Bash", "tool_response": "Error: Exit code 1\nrow: " + AMEX_TEST}
    output = guard.handle_post_tool_use(event)["hookSpecificOutput"]["updatedToolOutput"]
    assert output == {
        "stdout": "", "stderr": "Error: Exit code 1\nrow: [CARD-0005]", "interrupted": False, "isImage": False,
    }


def test_post_tool_use_leaves_clean_failed_output_alone():
    assert guard.handle_post_tool_use({"tool_name": "Bash", "tool_response": "Error: Exit code 1"}) is None


def test_post_tool_use_ignores_other_tools():
    event = {"tool_name": "Read", "tool_response": {"stdout": VISA_TEST}}
    assert guard.handle_post_tool_use(event) is None


# --- End to end through the Bash wrapper ---------------------------------------

WRAPPER = os.path.join(REPO, "hooks", "northwind-guard.sh")


def run_wrapper(mode, payload):
    return subprocess.run(
        ["bash", WRAPPER, mode], input=payload, capture_output=True, text=True, check=False
    )


def test_wrapper_denies_card_and_exits_zero():
    result = run_wrapper("pre-tool-use", json.dumps({"tool_name": "Bash", "tool_input": {"command": "echo " + VISA_TEST}}))
    assert result.returncode == 0
    assert json.loads(result.stdout)["hookSpecificOutput"]["permissionDecision"] == "deny"


def test_wrapper_prints_nothing_for_clean_input():
    result = run_wrapper("pre-tool-use", json.dumps({"tool_name": "Bash", "tool_input": {"command": "ls -la"}}))
    assert result.returncode == 0
    assert result.stdout == ""


def test_wrapper_fails_closed_on_bad_input():
    result = run_wrapper("pre-tool-use", "this is not json")
    assert result.returncode == 2
    assert "Blocking to stay safe" in result.stderr


def test_wrapper_rejects_unknown_mode():
    assert run_wrapper("whatever", "{}").returncode == 2


def assert_output_withheld(result):
    assert result.returncode == 0
    output = json.loads(result.stdout)["hookSpecificOutput"]
    assert output["hookEventName"] == "PostToolUse"
    assert output["updatedToolOutput"]["stdout"] == ""
    assert "withheld" in output["updatedToolOutput"]["stderr"]
    assert VISA_TEST not in result.stdout


def test_wrapper_withholds_output_on_bad_input():
    assert_output_withheld(run_wrapper("post-tool-use", "not json " + VISA_TEST))


@pytest.mark.parametrize("helper", [
    None,                                       # missing
    "raise RuntimeError('broken')\n",           # crashes
    "import signal\nsignal.alarm(1)\nwhile True: pass\n",  # runs out of time
])
def test_wrapper_fails_closed_when_the_helper_does_not_finish(tmp_path, helper):
    wrapper = tmp_path / "northwind-guard.sh"
    shutil.copy(WRAPPER, wrapper)
    if helper is not None:
        (tmp_path / "northwind_guard.py").write_text(helper)

    def run(mode):
        return subprocess.run(["bash", str(wrapper), mode], input="{}", capture_output=True, text=True, check=False)

    assert run("pre-tool-use").returncode == 2
    assert run("user-prompt-submit").returncode == 2
    assert_output_withheld(run("post-tool-use"))


def test_helper_time_limit_is_below_the_hook_timeouts():
    with open(os.path.join(REPO, "hooks", "settings-snippet.json"), encoding="utf-8") as snippet:
        events = json.load(snippet)["hooks"].values()
    timeouts = [hook["timeout"] for groups in events for group in groups for hook in group["hooks"]]
    assert guard.TIME_LIMIT_SECONDS < min(timeouts)
