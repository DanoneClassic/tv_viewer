Feature: Ragged row fixture (fixture)

  Scenario Outline: a scenario with a ragged row
    Given input <a> and <b>
    Then result is <c>

    Examples:
      | a | b | c |
      | 1 | 2 | 3 |
      | 4 | 5 |
