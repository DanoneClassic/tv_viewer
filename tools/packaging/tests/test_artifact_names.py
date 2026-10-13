import pytest

from tools.packaging.cli import main


@pytest.mark.parametrize("version,expected", [
    ("0.1.0", "TVCast-0.1.0.dmg"),
    ("1.2.3-rc1", "TVCast-1.2.3-rc1.dmg"),
])
def test_dmg_name_carries_the_version(version, expected, capsys):
    assert main(["dmg-name", version]) == 0
    assert capsys.readouterr().out.strip() == expected


@pytest.mark.parametrize("version", ["", "v1", "1.0 beta", "../x", "1.0/2"])
def test_unsafe_or_malformed_versions_are_rejected(version):
    assert main(["dmg-name", version]) == 2
