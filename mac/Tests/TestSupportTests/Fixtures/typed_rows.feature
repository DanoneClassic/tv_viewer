Feature: Typed row helpers fixture (fixture)

  Scenario Outline: typed fields
    Given a widget named <name>
    Then enabled is <enabled> and retries is <retries> and tags are <tags>

    Examples:
      | name  | enabled | retries | tags  |
      | alpha | true    | 0       | []    |
      | beta  | false   | 3       | [1,2] |
