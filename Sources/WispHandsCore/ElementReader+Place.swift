// Which app and window the reader is about. All of them are async so that nobody gets the protocol's own version by mistake.
extension ElementReader {
    /// Nil when nobody can say.
    public func inFront() async -> FrontApp? {
        do { return try desktop.personsApp() } catch { return nil }
    }

    /// Nil when there is nothing in front, and when the app does not answer: the next step then finds out for itself.
    public func workplace() async -> FrontApp? {
        do { return try desktop.frontApp() } catch { return nil }
    }

    /// The window of the question is known from its list, also if the person has gone to another desktop since.
    public func work(in app: FrontApp?) async {
        parents = nil
        let listed = memory.window.flatMap { $0.number == app?.windowNumber ? $0.node : nil }
        desktop.work(in: app, window: listed)
        if app == nil { await rest() }
    }

    /// Call it before anything is read or aimed at. Behind other windows the app may sleep, and would tell and show what was there before.
    /// Costs nothing while the window is in front.
    func wake() async {
        let covered: Int?
        do { covered = try desktop.coveredWindow() } catch {
            return  // it does not answer, and whoever asks next finds out
        }
        guard let covered else { return await rest() }
        isAwake = true
        _ = await waking.wake(covered)
        do { try desktop.refresh() } catch {
            // What it says is as old as it was.
        }
    }

    private func rest() async {
        guard isAwake else { return }
        isAwake = false
        await waking.rest()
    }

    /// An app that does not answer is taken to be where it was: the step finds out for itself.
    public func sight() async -> Sight {
        do { return try desktop.sight() } catch { return .inFront }
    }

    public func isUsed() async -> Bool {
        do { return try desktop.sight() == .inFront && !desktop.isKeyboardTaken() } catch { return true }
    }

    public func hasVisited(since moment: ContinuousClock.Instant) async -> Bool {
        desktop.lastVisit().map { $0 >= moment } ?? false
    }
}
