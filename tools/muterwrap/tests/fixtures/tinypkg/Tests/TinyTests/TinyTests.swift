import Testing
@testable import Tiny

// Boundary rows kill both `>` -> `>=` and `>` -> `<` mutants.
@Test(arguments: [(-1, false), (0, false), (1, true)])
func isPositiveMatchesSign(n: Int, expected: Bool) {
    #expect(isPositive(n) == expected)
}
