/// The eight quaternions 1, i, j, k and their negatives, each as what it does to all eight when it is multiplied from the left.
enum Quaternions {
    static let names = ["1", "-1", "i", "-i", "j", "-j", "k", "-k"]

    static let elements = names.indices.map { left in Permutation(names.indices.map { product(left, $0) }) }

    /// By their places in `names`: the unit is the half of a place, and an odd place is a negative one.
    private static func product(_ first: Int, _ second: Int) -> Int {
        let (a, b) = (first / 2, second / 2)
        let isNegative = (first + second) % 2 == 1
        if a == 0 || b == 0 { return (a + b) * 2 + (isNegative ? 1 : 0) }
        if a == b { return isNegative ? 0 : 1 }
        // i, j, k and i again: with the circle the product is the third one, and against it its negative.
        let isBackward = (b - a + 3) % 3 == 2
        return (6 - a - b) * 2 + (isNegative != isBackward ? 1 : 0)
    }
}
