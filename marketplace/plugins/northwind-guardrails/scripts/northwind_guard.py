#!/usr/bin/env python3
"""Northwind guardrail: find card numbers and secrets in Claude Code hook input.

This file is the "brain" of the guardrail. The Bash wrapper
(northwind-guard.sh) calls it like this:

    python3 northwind_guard.py <mode>  < hook-input.json

<mode> is one of:

    pre-tool-use        Block a tool call whose input holds a card number or secret.
    user-prompt-submit  Block a prompt that holds a card number or secret.
    post-tool-use       Mask card numbers and secrets in Bash output before Claude reads it.

It reads the hook's JSON input on stdin and prints the hook's JSON output on
stdout, in the shapes the Claude Code hooks reference documents:
https://code.claude.com/docs/en/hooks

If nothing is found it prints nothing and exits 0, which tells Claude Code
"no decision, carry on as normal".

Only the Python standard library is used, so there is nothing to install.

Important: this is a guardrail, not data loss prevention (DLP). It catches
common, accidental mistakes. It does not catch every encoding, every secret
format, or data that never passes through a hook. See the README.
"""

import json
import re
import signal
import sys

# ---------------------------------------------------------------------------
# Card numbers (PANs)
# ---------------------------------------------------------------------------

# A candidate is 13 to 19 digits. A single space or dash may sit between any
# two digits, so "4111 1111 1111 1111" and "4111-1111-1111-1111" both match.
# The look-behind and look-ahead stop us from matching the middle of a
# longer run of digits.
CARD_CANDIDATE = re.compile(r"(?<![0-9])(?:[0-9][ -]?){12,18}[0-9](?![0-9])")

# A candidate stops at 19 digits, so a date or an order number in front of a
# card number can use up part of it: "2026-12-22 4111 1111 1111 1111". To catch
# those, we also take each whole run of digit groups and look inside it for
# groups laid out the way card numbers are printed. Only these layouts count
# here. Trying every combination of groups would flag ordinary number tables.
#
# One separator may sit between groups: space, dash, dot, underscore,
# non-breaking space, or a Unicode hyphen or en dash.
GROUP_SEPARATOR = "[ ._\u00a0\u202f\u2010-\u2013-]"
DIGIT_RUN = re.compile("(?<![0-9])[0-9]+(?:" + GROUP_SEPARATOR + "[0-9]+)*")
CARD_LAYOUTS = [
    (4, 4, 4, 4),     # Visa, Mastercard, Discover and others
    (4, 4, 4, 4, 3),  # 19-digit cards
    (4, 6, 5),        # American Express
    (4, 6, 4),        # Diners Club
] + [(length,) for length in range(13, 20)]  # no separators


def luhn_is_valid(digits):
    """Return True if a string of digits passes the Luhn checksum.

    Walk the digits from right to left. Double every second digit. If the
    doubled value is over 9, subtract 9. Add everything up. A valid card
    number gives a total that divides evenly by 10.
    """
    total = 0
    for position, char in enumerate(reversed(digits)):
        value = int(char)
        if position % 2 == 1:
            value = value * 2
            if value > 9:
                value = value - 9
        total = total + value
    return total % 10 == 0


def looks_like_card_brand(digits):
    """Return True if the leading digits match a major card network.

    Without this check, about one in ten random long numbers would pass Luhn.
    Most long numbers in code (for example millisecond timestamps, which
    start with 1) do not start like a card, so this cuts false positives.

    3  = American Express, Diners Club, JCB
    4  = Visa
    5  = Mastercard (51-55) and some others
    6  = Discover, UnionPay, others
    2  = Mastercard 2-series (2221 to 2720)
    """
    first = digits[0]
    if first in "3456":
        return True
    if first == "2":
        return 2221 <= int(digits[:4]) <= 2720
    return False


def is_card_number(digits):
    """A card number is 13-19 digits, starts like a card brand, and passes Luhn."""
    return 13 <= len(digits) <= 19 and looks_like_card_brand(digits) and luhn_is_valid(digits)


def find_card_numbers(text):
    """Return a list of (start, end, digits) for each card number found in text.

    start and end are positions in text, so callers can mask the match.
    """
    found = []
    for match in CARD_CANDIDATE.finditer(text):
        candidate = match.group(0)
        digits = re.sub(r"[ -]", "", candidate)

        if is_card_number(digits):
            found.append((match.start(), match.end(), digits))
            continue

        # The whole candidate failed. It may be a card number glued to other
        # digit groups, for example "4111 1111 1111 1111 12". Try every run of
        # neighbouring groups, split on the separators.
        groups = re.split(r"[ -]", candidate)
        offsets = []
        position = match.start()
        for group in groups:
            offsets.append(position)
            position = position + len(group) + 1  # +1 for the separator
        for first in range(len(groups)):
            for last in range(first + 1, len(groups) + 1):
                joined = "".join(groups[first:last])
                if is_card_number(joined):
                    start = offsets[first]
                    end = offsets[last - 1] + len(groups[last - 1])
                    found.append((start, end, joined))

    for match in DIGIT_RUN.finditer(text):
        found.extend(find_card_layouts(match))
    return sorted(set(found))


def find_card_layouts(run):
    """Return (start, end, digits) for each printed card layout in a DIGIT_RUN match."""
    groups = [(g.start() + run.start(), g.group()) for g in re.finditer("[0-9]+", run.group())]
    lengths = [len(group) for _start, group in groups]
    found = []
    for first in range(len(groups)):
        for layout in CARD_LAYOUTS:
            last = first + len(layout) - 1
            if tuple(lengths[first:last + 1]) != layout:
                continue
            digits = "".join(group for _start, group in groups[first:last + 1])
            if is_card_number(digits):
                found.append((groups[first][0], groups[last][0] + lengths[last], digits))
    return found


# ---------------------------------------------------------------------------
# Secrets
# ---------------------------------------------------------------------------

# Values that are clearly placeholders, not real passwords.
PLACEHOLDER_VALUES = {
    "changeme", "change-me", "example", "password", "placeholder",
    "redacted", "secret", "xxxx", "xxxxxx", "xxxxxxxx", "********",
    # Type names, so code such as "password: string;" is not flagged.
    "string", "bytes", "none", "null", "true", "false", "required", "optional",
}

SECRET_PATTERNS = [
    # AWS access key IDs start with AKIA (long-term) or ASIA (temporary),
    # followed by 16 upper-case letters or digits.
    ("aws_access_key_id", re.compile(r"(?<![A-Z0-9])(?:AKIA|ASIA)[A-Z0-9]{16}(?![A-Z0-9])")),
    # PEM private keys: RSA, EC, DSA, OPENSSH, PGP, ENCRYPTED, or plain. The
    # match runs from the BEGIN line through the END line, or to the end of the
    # text if there is no END line, so masking covers the key and not only its header.
    ("private_key", re.compile(
        r"(?s)-----BEGIN (?:RSA |EC |DSA |OPENSSH |PGP |ENCRYPTED )?PRIVATE KEY(?: BLOCK)?-----"
        r".*?(?:-----END [A-Z ]*PRIVATE KEY(?: BLOCK)?-----|\Z)")),
    # GitHub tokens: ghp_ (personal), gho_ (OAuth), ghu_ (user-to-server),
    # ghs_ (server-to-server), ghr_ (refresh), and fine-grained github_pat_.
    ("github_token", re.compile(r"(?<![A-Za-z0-9_])gh[pousr]_[A-Za-z0-9]{36,255}(?![A-Za-z0-9_])")),
    ("github_token", re.compile(r"(?<![A-Za-z0-9_])github_pat_[A-Za-z0-9_]{22,255}")),
]

# password=, passwd:, DB_PASSWORD = "...", "password": "..." and so on.
# We do not match "pwd", because PWD and OLDPWD are ordinary shell variables.
# Group "value" is the assigned value. We skip values that are obviously not
# literals: environment lookups ($VAR, ${VAR}), templates ({{ }}, <...>, %s),
# and function calls such as getpass(). The key is matched only from the word
# "password" on, because matching what comes before it is very slow on long text.
PASSWORD_ASSIGNMENT = re.compile(
    r"""(?ix)
    (?:password|passwd)                    # the end of the key, such as DB_PASSWORD
    ["']?\s*[:=]\s*                        # optional closing quote, then = or :
    (?:
        (?P<quote>["'])(?P<quoted>[^"'\s]{4,})(?P=quote)   # a quoted value
      |
        (?P<bare>[^\s"'<{()\[\]},;]{4,})(?=[\s,;]|$)  # a bare value
    )
    """
)


# A reference to another variable, as in "password=args.password," in code.
PASSWORD_REFERENCE = re.compile(r"(?i)[a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)*\.[a-z0-9_]*(?:password|passwd)")


def find_password_assignments(text):
    """Return (start, end) for each password assignment with a literal value."""
    found = []
    for match in PASSWORD_ASSIGNMENT.finditer(text):
        value = match.group("quoted") or match.group("bare") or ""
        if value.lower() in PLACEHOLDER_VALUES:
            continue
        if value.startswith(("$", "<", "{", "%")):
            continue
        if match.group("bare") and PASSWORD_REFERENCE.fullmatch(value):
            continue
        found.append((match.start(), match.end()))
    return found


def find_secrets(text):
    """Return a list of (start, end, label) for each secret found in text."""
    found = []
    for label, pattern in SECRET_PATTERNS:
        for match in pattern.finditer(text):
            found.append((match.start(), match.end(), label))
    for start, end in find_password_assignments(text):
        found.append((start, end, "password_assignment"))
    return found


# ---------------------------------------------------------------------------
# Scanning and masking
# ---------------------------------------------------------------------------

def scan(text):
    """Return a sorted list of short, human-readable findings for text.

    Findings never contain the sensitive value itself. Card numbers show
    only the last four digits, which PCI DSS allows to be displayed.
    """
    findings = []
    for _start, _end, digits in find_card_numbers(text):
        findings.append("card number ending " + digits[-4:])
    for _start, _end, label in find_secrets(text):
        findings.append(label)
    return sorted(set(findings))


def mask(text):
    """Return (masked_text, count). Card numbers keep their last four digits."""
    spans = []
    for start, end, digits in find_card_numbers(text):
        spans.append((start, end, "[CARD-" + digits[-4:] + "]"))
    for start, end, label in find_secrets(text):
        spans.append((start, end, "[REDACTED:" + label + "]"))

    # Work from left to right. Where spans overlap, the first (and longest)
    # one supplies the label and everything any of them covers is removed.
    spans.sort(key=lambda span: (span[0], -span[1]))
    pieces = []
    position = 0
    count = 0
    for start, end, replacement in spans:
        if start >= position:
            pieces.append(text[position:start])
            pieces.append(replacement)
            count = count + 1
        position = max(position, end)
    pieces.append(text[position:])
    return "".join(pieces), count


def collect_strings(value):
    """Return the text inside a JSON value: strings, whole numbers and object keys.

    An MCP tool may send a card number as a JSON number. Numbers with a
    fraction, such as coordinates, are not card numbers and are left out.
    """
    if isinstance(value, str):
        return [value]
    if isinstance(value, bool):
        return []
    if isinstance(value, int) or (isinstance(value, float) and value.is_integer()):
        return [str(int(value))]
    if isinstance(value, dict):
        strings = []
        for key, item in value.items():
            strings.append(key)
            strings.extend(collect_strings(item))
        return strings
    if isinstance(value, list):
        strings = []
        for item in value:
            strings.extend(collect_strings(item))
        return strings
    return []


# ---------------------------------------------------------------------------
# Hook modes. Each returns a dict to print as JSON, or None for "no decision".
# ---------------------------------------------------------------------------

HELP_TEXT = (
    " Cardholder data and credentials must not go to Claude or into the repo."
    " Use a tokenized test fixture or a secrets manager reference instead."
    " If this is a false positive, contact #platform-ai."
)


def handle_pre_tool_use(event):
    """Deny a tool call whose input contains a card number or secret."""
    text = "\n".join(collect_strings(event.get("tool_input", {})))
    findings = scan(text)
    if not findings:
        return None
    reason = "Northwind guardrail blocked this tool call: found " + ", ".join(findings) + "." + HELP_TEXT
    return {
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        }
    }


def handle_user_prompt_submit(event):
    """Block a prompt that contains a card number or secret."""
    findings = scan(event.get("prompt", ""))
    if not findings:
        return None
    return {
        "decision": "block",
        "reason": "Northwind guardrail blocked this prompt: found " + ", ".join(findings) + "." + HELP_TEXT,
        "hookSpecificOutput": {
            "hookEventName": "UserPromptSubmit",
            # Keep the prompt text out of the block message. Note: the docs say
            # the text can still land in local transcript and history files.
            "suppressOriginalPrompt": True,
        },
    }


def handle_post_tool_use(event):
    """Mask card numbers and secrets in Bash output before Claude reads it.

    Only the Bash tool is handled, because its output shape (stdout, stderr,
    interrupted, isImage) is documented. The command has already run.
    """
    if event.get("tool_name") != "Bash":
        return None
    response = event.get("tool_response")
    if isinstance(response, str):
        # When a command exits non-zero, Claude Code sends its output as one
        # string. The replacement still has to have the Bash output shape.
        response = {"stdout": "", "stderr": response, "interrupted": False, "isImage": False}
    if not isinstance(response, dict):
        return None

    updated = dict(response)  # keep every field, so the shape still matches
    total = 0
    for field in ("stdout", "stderr"):
        if isinstance(response.get(field), str):
            updated[field], count = mask(response[field])
            total = total + count
    if total == 0:
        return None
    return {
        "hookSpecificOutput": {
            "hookEventName": "PostToolUse",
            "additionalContext": (
                "Northwind guardrail masked " + str(total)
                + " card number(s) or secret(s) in this command output. Do not try to recover them."
            ),
            "updatedToolOutput": updated,
        }
    }


HANDLERS = {
    "pre-tool-use": handle_pre_tool_use,
    "user-prompt-submit": handle_user_prompt_submit,
    "post-tool-use": handle_post_tool_use,
}


# Stop before Claude Code's own hook timeout (10 to 15 seconds). On a timeout
# Claude Code would use the unmasked output. If we stop first, the wrapper
# sees a failure and blocks the call or withholds the output.
TIME_LIMIT_SECONDS = 8


def main(argv):
    if len(argv) != 2 or argv[1] not in HANDLERS:
        sys.stderr.write("usage: northwind_guard.py {" + ",".join(HANDLERS) + "} < hook-input.json\n")
        return 64
    if hasattr(signal, "alarm"):
        signal.alarm(TIME_LIMIT_SECONDS)  # the default action ends this process
    try:
        event = json.load(sys.stdin)
    except ValueError as error:
        sys.stderr.write("northwind_guard: hook input is not valid JSON: " + str(error) + "\n")
        return 65
    if not isinstance(event, dict):
        sys.stderr.write("northwind_guard: hook input must be a JSON object\n")
        return 65
    result = HANDLERS[argv[1]](event)
    if result is not None:
        sys.stdout.write(json.dumps(result) + "\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
