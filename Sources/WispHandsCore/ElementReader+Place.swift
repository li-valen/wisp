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
    /// - Returns: Whether it is awake. Nil if it needs nobody for that.
    @discardableResult
    func wake() async -> Bool? {
        let covered: Int?
        do { covered = try desktop.coveredWindow() } catch {
            return desktop.isAppInFront ? nil : false  // it does not answer, and whoever asks next finds out
        }
        guard let covered else {
            await rest()
            return nil
        }
        if ShortDoing.isOn {
            refresh()
            return false
        }
        isAwake = true
        let isUp = await waking.wake(covered)
        refresh()
        return isUp
    }

    private func refresh() {
        do { try desktop.refresh() } catch {
            // What it says is as old as it was.
        }
    }

    public func canBeSeen() async -> Bool {
        // Its window shows something else, or lies where no picture has been tried.
        if desktop.isInTab { return false }
        switch await sight() {
        case .inFront: return true
        case .hidden, .closed: return false
        case .behind, .elsewhere:
            if let isAwake = await wake() { return isAwake }
            if isInTheOpen { return true }
            // They use another window of the same app. One that lies wholly under it stays asleep in a browser, whatever is done about it.
            guard desktop.pagesTakeClicks else { return true }
            refresh()
            return false
        }
    }

    private func rest() async {
        guard isAwake else { return }
        isAwake = false
        await waking.rest()
    }

    private var isInTheOpen: Bool {
        do { return try desktop.isInTheOpen() } catch { return false }
    }

    public func sight() async -> Sight { known(desktop.sight) }
    public func lastSight() async -> Sight { known(desktop.lastSight) }

    /// Which app is in front is known also if the one of the task does not answer. What is behind another app is never taken to be in front, or a picture
    /// of the whole screen would show what the person does there.
    private func known(_ sight: () throws -> Sight) -> Sight {
        do { return try sight() } catch { return desktop.isAppInFront ? .inFront : .behind }
    }

    public func isUsed() async -> Bool {
        do { return try desktop.sight() == .inFront && !desktop.isKeyboardTaken() } catch { return desktop.isAppInFront }
    }

    public func namedWindow() async -> Int? {
        do { return try desktop.namedWindow() } catch { return nil }  // it does not answer, and then nothing is known
    }

    public func staysInTab() async -> Bool {
        guard desktop.staysInTab() else { return false }
        parents = nil
        return true
    }

    public func hasVisited(since moment: ContinuousClock.Instant) async -> Bool {
        desktop.lastVisit().map { $0 >= moment } ?? false
    }

    /// In another window of the app, that would not matter. It still names the one that they were in.
    public func hasTyped(since moment: ContinuousClock.Instant) async -> Bool {
        guard let typed = desktop.lastTyping(), typed >= moment else { return false }
        do { return try desktop.hasKeys() } catch { return true }
    }
}
