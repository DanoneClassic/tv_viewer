from tools.crap.formula import crap_score


def test_crap_of_comp_five_cov_zero_is_thirty():
    assert crap_score(comp=5, cov=0.0) == 30.0


def test_crap_of_comp_ten_cov_half_is_twenty_two_point_five():
    assert crap_score(comp=10, cov=0.5) == 22.5


def test_crap_at_full_coverage_equals_comp():
    assert crap_score(comp=7, cov=1.0) == 7.0


def test_crap_of_comp_twenty_cov_eighty_percent_matches_table():
    assert round(crap_score(comp=20, cov=0.8), 1) == 23.2
