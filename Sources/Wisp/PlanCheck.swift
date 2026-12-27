import Foundation
import WispCore

extension PlanClient {
    /// Asks the command itself whether it is signed in. Wisp never looks at the sign-in. Cancelling ends the command, and
    /// this always returns after the command is gone.
    static func status(_ setup: PlanSetup = .standard) async -> PlanStatus {
        do {
            let process = try PlanProcess(setup: setup, arguments: PlanCommand.statusArguments)
            let timeout = Task {
                try await Task.sleep(for: setup.limits.status)
                process.stop()
            }
            defer { timeout.cancel() }
            return await withTaskCancellationHandler {
                var output = Data()
                for await line in process.lines { output += line }
                await process.waitForExit()
                return PlanStatus.from(output: output)
            } onCancel: {
                process.stop()
            }
        } catch PlanError.missingCLI {
            return .missingCLI
        } catch {
            return .unknown(error.localizedDescription)
        }
    }
}
