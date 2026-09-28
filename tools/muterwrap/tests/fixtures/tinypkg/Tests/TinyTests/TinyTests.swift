import Testing
@testable import Tiny

// Boundary rows kill both `>` -> `>=` and `>` -> `<` mutants.
@Test(arguments: [(-1, false), (0, false), (1, true)])
func isPositiveMatchesSign(n: Int, expected: Bool) {
    #expect(isPositive(n) == expected)
}

@Test(arguments: [(-1, true), (0, false), (1, false)])
func isNegativeMatchesSign(n: Int, expected: Bool) {
    #expect(isNegative(n) == expected)
}

// Calls isSmall without checking the result, so its mutant survives.
@Test func isSmallIsCalled() {
    _ = isSmall(0)
}
