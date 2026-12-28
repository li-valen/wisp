import XCTest
@testable import WispHandsCore

/// A signature is something that only the person can give, so it counts as handing in their details, whether a form asks for any or not.
final class SigningRiskTests: XCTestCase {
    private func assert(_ risk: Risk?, _ names: [String], kind: ElementKind? = .button, in app: FrontApp? = nil, line: UInt = #line) {
        for name in names { XCTAssertEqual(AskKit.click(name, kind: kind, in: app), risk, name, line: line) }
    }

    func testButtonsThatSign() {
        assert(.submit, [
            "Sign", "Sign Here", "Sign Now", "Sign document", "Sign the lease", "Sign this agreement", "Adopt and Sign", "Accept & Sign", "Agree and sign", "Finish Signing", "E-Sign",
            "eSign", "Click to sign", "Sign & date", "Sign and continue", "Sign & Submit", "Submit signature", "Unterschreiben", "Jetzt unterschreiben", "Signer le document", "Firmar documento", "签署", "確認簽署", "Подписать",
            "Onderteken", "署名する",
        ])
        assert(.submit, ["Sign"], kind: .item)
        assert(.send, ["Sign and send"])
        assert(.pay, ["Sign and pay"])
    }

    func testNamesThatOnlySoundLikeIt() {
        assert(nil, [
            "Sign in", "Sign In with Apple", "Sign-in options", "Sign up", "Sign out", "Sign off", "Signature", "Signatures", "Signing & Capabilities", "Sign Language", "Signed",
            "Design", "Assign", "Sign to Run Locally", "Add signer", "Signals", "Unsigned", "Edit signature", "Request signature", "Signer details", "Signieren lernen", "签名",
            "Подписаться", "Firma", "Anmelden",
        ])
        for kind in [ElementKind.link, .popup, .tab, .row, .cell] { assert(nil, ["Sign", "Sign document"], kind: kind) }
    }

    func testFinishingInAServiceForSignatures() {
        for title in ["Please DocuSign: Lease.pdf - Google Chrome", "Lease.pdf | Dropbox Sign", "Docusign | Sign Documents"] {
            let page = AskKit.app("Google Chrome", window: title)
            assert(.submit, ["Finish", "Fertigstellen", "Terminer"], in: page)
            assert(nil, ["Finish Later", "Next", "Start", "Done", "Complete"], in: page)
        }
        for title in ["Lease.pdf - Docusign", "Docusign", "Docusign eSignature - Safari", "Acrobat Sign: Lease.pdf"] {
            assert(.submit, ["Finish"], in: AskKit.app("Safari", "com.apple.Safari", window: title))
        }
        assert(nil, ["Finish"], in: AskKit.app("Google Chrome", window: "Lesson 3 - Duolingo"))
        // Mail, news and surveys can be about such a service.
        for title in [
            "Completed: Complete with Docusign: Lease.pdf - Gmail", "Inbox - Please DocuSign: Lease.pdf - anna@example.com - Gmail - Google Chrome", "DocuSign Stock Price - Google Finance - Google Chrome",
            "Docusign careers survey", "How to finish a form in Docusign | Help", "Dropbox Sign vs. Docusign compared - Blog",
        ] {
            assert(nil, ["Finish", "Done", "Complete"], in: AskKit.app("Google Chrome", window: title))
        }
    }
}
