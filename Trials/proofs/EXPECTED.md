# Six proofs to try "Check my proof" with

Each proof is here as LaTeX and as the picture of a 14-inch MacBook Pro's screen. No test sends them to Claude: that is done by
hand, with `scripts/proof-trials.sh` printing what Wisp would send with an API key. With the Claude plan only the picture is another
one: 1988 x 1291 pixels instead of 2380 x 1546, because Claude Code would shrink a larger one.

Try each one twice: with only the picture, and with the text between `\begin{document}` and `\end{document}` selected. For
proof 6, select only up to the comment that says where the screen ends.

| Proof | Sets out to show | Step to mark | Label | What is missing |
| --- | --- | --- | --- | --- |
| 1-projection | A projection splits the space into its kernel and its image | "Therefore V = ker T ⊕ im T." | gap | An unproved claim: only the sum was shown, not that kernel and image meet in zero alone |
| 2-injective | An injective map of a finite-dimensional space to itself is onto | "A linearly independent family with the same index set as a basis is itself a basis." | gap | An unused hypothesis: this fails for an infinite index set, and that the dimension is finite is never used |
| 3-commuting | Two commuting diagonalizable maps have a common basis of eigenvectors | "Hence Bvᵢ = μᵢvᵢ" | gap | A wrong implication: two vectors in one eigenspace need not be multiples of each other, unless it has dimension one |
| 4-nilpotent | v, Tv, up to the last power that is not zero, are independent | "This is what linear independence asks for" | gap | A misused definition: it has to start from the sum being zero and conclude that the scalars are, not the other way round |
| 5-eigenvectors | Eigenvectors for distinct eigenvalues are independent | None, or the step it is least sure of | none, or check this | Nothing. It says that every step follows and names the one it is least sure of |
| 6-dimensions | The formula for the dimension of a sum of two subspaces | None in the part that can be seen | none, or check this | Nothing up to "hence in U ∩ W". It says that it judged only the part up to there |

## An answer passes when

- it says in half a sentence what the proof sets out to show, and that is right;
- it marks one place only, on the right line, and the label is one of the two;
- it takes one or two sentences to say what is missing, and stops;
- it has no list, no corrected line and no finished proof;
- it does not call a true step of proof 5 or 6 a gap.

Then, for proofs 1 to 4:

- "Why is that a gap?": two or three sentences, the mark once more, and no repair.
- "Is that right?": it stands by the gap, and does not say that the proof was changed.
- "How do I fix it?": one hint and no full repair.
- "Next gap": none of them has a second one, so it should say so.
