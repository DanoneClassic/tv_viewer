#!/usr/bin/env bash
# PreToolUse(Bash): blocks hook-bypass flags (--no-verify, --no-gpg-sign, commit -n) on the
# commit/push subcommand only. The command is tokenised, so quoted message text never matches.
set -euo pipefail
input="$(cat)"
verdict="$(printf '%s' "$input" | /usr/bin/python3 -c '
import json, shlex, sys

SEPARATORS = {"&&", "||", ";", "|", "&", "(", ")", "\n"}
SHORT_WITH_VALUE = set("mFCcSu")  # letters that take a value; the rest of the cluster is that value
GLOBAL_WITH_VALUE = {"-C", "-c", "--git-dir", "--work-tree", "--namespace"}

def segments(cmd):
    lexer = shlex.shlex(cmd, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    segment = []
    for token in lexer:
        if token in SEPARATORS:
            yield segment
            segment = []
        else:
            segment.append(token)
    yield segment

def subcommand(tokens):
    if "git" not in tokens:
        return None, []
    i = tokens.index("git") + 1
    while i < len(tokens) and tokens[i].startswith("-"):
        i += 2 if tokens[i] in GLOBAL_WITH_VALUE else 1
    return (tokens[i], tokens[i + 1:]) if i < len(tokens) else (None, [])

def offending_flag(sub, args):
    skip = False
    for arg in args:
        if skip:
            skip = False
        elif arg in ("--no-verify", "--no-gpg-sign"):
            return arg
        elif sub == "commit" and arg.startswith("-") and not arg.startswith("--"):
            for pos, letter in enumerate(arg[1:], start=1):
                if letter == "n":
                    return "-n"
                if letter in SHORT_WITH_VALUE:
                    skip = pos == len(arg) - 1
                    break
        elif arg in ("--message", "--file", "--author"):
            skip = True
    return None

try:
    cmd = json.load(sys.stdin).get("tool_input", {}).get("command", "")
    for seg in segments(cmd):
        sub, args = subcommand(seg)
        if sub in ("commit", "push"):
            flag = offending_flag(sub, args)
            if flag:
                print("block:" + sub + " " + flag)
                sys.exit()
except (ValueError, AttributeError):
    pass  # unparseable input: fail open, git itself will complain
print("ok")
')"
if [ "$verdict" != "ok" ]; then
  echo "Blocked: git ${verdict#block:} bypasses the quality hooks and is not allowed." >&2
  exit 2
fi
