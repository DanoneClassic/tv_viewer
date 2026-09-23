public func addTwo(_ a: Int, _ b: Int) -> Int {
    return a + b
}

public func classify(_ n: Int) -> String {
    if n < 0 {
        return "negative"
    } else if n == 0 {
        return "zero"
    } else if n < 10 {
        return "small"
    } else {
        return "large"
    }
}

public func neverCalled(_ n: Int) -> Int {
    if n > 100 {
        return 1
    }
    return 0
}
