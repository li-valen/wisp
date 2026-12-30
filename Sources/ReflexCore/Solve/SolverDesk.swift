import WispHandsCore

/// Everything that a program needs to play by a solver, and what it does with a call of `play` or `advise`.
struct SolverDesk {
    let bench: SolverBench
    let engines: any EngineOpening
    let reader: any PictureReading
    /// Why no solver may help here, by what Claude has said and what stands in the window.
    let unfair: (String?) -> ReflexRefusal?

    enum Call { case play, advise }

    /// - Returns: The sentence to end the task with, if Claude gave one for that and the thing is solved.
    func answer(_ call: Call, _ json: String, with reflex: Reflex) throws -> String? {
        var play: BoardPlay?
        defer { play?.close() }
        do {
            let order = try PlayOrder(json: json)
            if let refusal = unfair(order.against) { throw Over(end: .refused(refusal)) }
            if let keys = order.falling { return try falls(keys, order, call, reflex) }
            let made = try BoardPlay(reflex, order, self)
            play = made
            guard call == .play else {
                reflex.finding = Self.said(try made.advice(), made)
                return nil
            }
            _ = try made.play()
            let isPuzzle = !made.rules.hasOther && order.say != nil
            reflex.finding = Self.said("\(made.moves) moves were made. By the rules it is over: \(made.state.text).", made)
            return isPuzzle ? order.say : nil
        } catch let trouble as SolverTrouble {
            if trouble == .stopped { try reflex.check() }
            throw ending(trouble, of: play, json, reflex)
        } catch let mistake as PlayOrder.Mistake {
            throw stuck(mistake.words, nil, .solver, reflex)
        } catch let unclear as BoardReader.Unclear {
            throw stuck(unclear.words, play, .board, reflex)
        } catch let stuck as BoardPlay.Stuck {
            throw self.stuck(stuck.words, play, .board, reflex)
        }
    }

    /// A game that does not wait. However far it got, there is a sentence at the end.
    private func falls(_ keys: FallingKeys, _ order: PlayOrder, _ call: Call, _ reflex: Reflex) throws -> String? {
        guard call == .play else { throw BoardPlay.Stuck(words: "There is no advise for something that falls.") }
        let play = try FallingPlay(reflex, order, keys, self)
        try play.play()
        reflex.finding = play.words
        return play.sentence
    }

    private func ending(_ trouble: SolverTrouble, of play: BoardPlay?, _ json: String, _ reflex: Reflex) -> Over {
        if !trouble.isPassing, let name = play?.order.name { bench.hasFailed(name) }
        return stuck(trouble.words, play, .solver, reflex)
    }

    private func stuck(_ words: String, _ play: BoardPlay?, _ why: ReflexRefusal, _ reflex: Reflex) -> Over {
        reflex.finding = play.map { Self.said(words + ($0.moves > 0 ? " Before that \($0.moves) moves went well." : ""), $0) } ?? words
        return Over(end: .refused(why))
    }

    private static func said(_ words: String, _ play: BoardPlay) -> String {
        play.corrected.isEmpty ? words : words + " In see, " + play.corrected.prefix(6).joined(separator: "; ") + "."
    }
}
