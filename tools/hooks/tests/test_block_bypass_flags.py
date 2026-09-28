"""block-bypass-flags: only flags of the commit/push subcommand count, not message text."""

import pytest

from tools.hooks.tests.hookrun import bash_payload, run


def code(cmd):
    return run("block-bypass-flags.sh", bash_payload(cmd))


@pytest.mark.parametrize("cmd", [
    "git commit -n -m 'x'",
    "git commit --no-verify -m 'x'",
    "git commit --no-gpg-sign -m 'x'",
    "git commit -nm 'x'",
    "git commit -m 'x' -n",
    "git -C /tmp/r commit --no-verify -m x",
    "echo hi && git commit --no-verify -m 'x'",
    "git push --no-verify origin feature/x",
])
def test_blocks_bypass_flags(cmd):
    rc, _, err = code(cmd)
    assert rc == 2
    assert err.strip()


@pytest.mark.parametrize("cmd", [
    "git commit -m 'test'",
    'git commit -m "fix -n"',
    'git commit -m "docs: mention --no-verify"',
    "git log -n 5",
    "git push -n",
    "git push origin feature/x",
    "git commit -am 'x'",
    "make test",
    "git status",
])
def test_allows_legitimate_commands(cmd):
    assert code(cmd)[0] == 0
