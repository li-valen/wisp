import WispCore
import WispHandsCore
import XCTest

/// What the list of questions keeps of a task.
final class DiaryStepsTests: XCTestCase {
    private func done(_ command: HandCommand, in trace: TaskTrace) -> TaskTrace { trace.beginning(command, at: Aim()).ending(hasWorked: true) }

    func testEveryStepSaysWhatBecameOfIt() {
        let question = RiskQuestion(risk: .send, app: "Mail", name: "Send")
        let trace = done(.open("Notes"), in: TaskTrace())
            .beginning(.wait(), at: Aim()).ending(hasWorked: false)
            .answering(question, isYes: false)
            .beginning(.type(text: "Secret words"), at: Aim(label: "Body"))
            .ended(.stopped(.escape))
        XCTAssertEqual(trace.diarySteps.map(\.state), [.done, .failed, .refused, .cutOff])
        XCTAssertEqual(trace.diarySteps.map(\.words), ["open \"Notes\"", "wait", "\"Send\"", "type 12 characters into \"Body\""])
        XCTAssertEqual(TaskTrace().diarySteps, [])
    }

    func testTheListKnowsHowManyStepsThereAreAtMost() {
        let trace = (0 ..< 30).reduce(TaskTrace()) { trace, _ in done(.open("Notes"), in: trace) }
        XCTAssertEqual(trace.diarySteps.count, DiaryEntry.mostSteps)
    }
}
