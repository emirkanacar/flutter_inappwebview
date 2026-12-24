import Foundation

@main
struct CallbackResultTests {
    static func main() {
        testReleaseWithoutReplyRunsDefaultBehaviourOnce()
        testReleaseAfterReplyDoesNotRunDefaultBehaviour()
        testReleaseAfterExplicitDefaultBehaviourDoesNotRunItAgain()
        print("iOS callback result tests passed (3)")
    }

    // Same deinit as the callback classes in WebViewChannelDelegate.swift.
    private final class TestCallback: BaseCallbackResult<String> {
        override init() {
            super.init()
            decodeResult = { $0 as? String }
        }

        deinit {
            completeDefaultBehaviour(nil)
        }
    }

    private static func testReleaseWithoutReplyRunsDefaultBehaviourOnce() {
        var defaultCalls = 0
        do {
            let callback = TestCallback()
            callback.defaultBehaviour = { _ in defaultCalls += 1 }
        }
        expect(defaultCalls == 1, "a callback released without a reply must run its default behaviour once")
    }

    private static func testReleaseAfterReplyDoesNotRunDefaultBehaviour() {
        var defaultCalls = 0
        var replies = 0
        do {
            let callback = TestCallback()
            callback.nonNullSuccess = { _ in
                replies += 1
                return false
            }
            callback.defaultBehaviour = { _ in defaultCalls += 1 }
            callback.success("reply")
        }
        expect(replies == 1, "the reply must be handled once")
        expect(defaultCalls == 0, "a handled callback must not run its default behaviour on release")
    }

    private static func testReleaseAfterExplicitDefaultBehaviourDoesNotRunItAgain() {
        var defaultCalls = 0
        do {
            let callback = TestCallback()
            callback.defaultBehaviour = { _ in defaultCalls += 1 }
            callback.defaultBehaviour(nil)
        }
        expect(defaultCalls == 1, "default behaviour must run exactly once")
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fatalError(message) }
    }
}
