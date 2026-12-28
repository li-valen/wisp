/// Words that a speech recognizer writes as others because it seldom hears them. Only rare ones stand here: "span" and "basis" it knows, and hearing them too often would
/// be worse.
public enum RareWords {
    /// macOS takes no more than this.
    public static let most = 100

    static let own = ["Wisp", "LaTeX", "Overleaf"]
    static let math = [
        "nullity", "rank nullity", "coset", "cosets", "eigenvalue", "eigenvalues", "eigenvector", "eigenvectors", "eigenspace", "eigenbasis", "homomorphism", "isomorphism", "automorphism",
        "endomorphism", "homeomorphism", "bijection", "bijective", "injective", "surjective", "epsilon", "lemma", "corollary", "contrapositive", "abelian", "quotient group", "quotient space",
        "normal subgroup", "subspace", "orthonormal", "adjugate", "Cayley Hamilton", "Gram Schmidt", "Jordan form", "diagonalizable", "nilpotent", "idempotent", "dual space", "tensor product",
        "wedge product", "limsup", "liminf", "infimum", "supremum", "Cauchy", "Riemann", "Lebesgue", "Hausdorff", "Heine Borel", "Bolzano Weierstrass", "antiderivative", "Fourier", "Laplace",
        "Jacobian", "Hessian", "sigma algebra", "modulo", "Fermat", "Euler", "Bayes", "covariance", "annihilator", "bilinear", "sesquilinear", "Hermitian", "unitary",
    ]

    /// - Parameter names: What is on the person's screen or shelf and could be named now, the most likely first.
    public static func expected(with names: [String]) -> [String] {
        let known = own + math
        let new = names.reduce(into: [String]()) { names, name in
            if !name.isEmpty, name.count <= longestName, !name.contains("\\"), !name.contains("$"), !names.contains(name), !known.contains(name) { names.append(name) }
        }
        return own + new.prefix(most - known.count) + math
    }

    private static let longestName = 40
}
