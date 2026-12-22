import AppKit
import JavaScriptCore
import WebKit
import XCTest
@testable import CodexLimitBar

@MainActor
final class LoginAssistanceTests: XCTestCase {
    func testNativeShortcutsRouteToActiveEditor() async throws {
        let edit = try XCTUnwrap(EditingMenu.make().items.last?.submenu)
        for (key, action) in ["v": "paste:", "c": "copy:", "a": "selectAll:", "x": "cut:"] {
            let item = try XCTUnwrap(edit.items.first { $0.keyEquivalent == key })
            XCTAssertEqual(item.keyEquivalentModifierMask, .command)
            XCTAssertEqual(item.action, NSSelectorFromString(action))
            XCTAssertNil(item.target)
        }
        XCTAssertEqual(CreditService.allCases.filter(\.usesBrowser), [.qwenCloud, .openAIBilling])
        XCTAssertEqual(CreditService.allCases.filter { !$0.usesBrowser }, [.gptunnel, .elevenLabs, .vidiq])
    }

    func testQwenFederatedLoginHintsEmailAndVerificationCodeOnlyForQwen() async throws {
        for client in ["qwencloud", "other"] {
            let context = try XCTUnwrap(JSContext())
            context.evaluateScript("""
            const location = {origin: 'https://account.alibabacloud.com', pathname: '/sso/login', search: '?client_id=\(client)'};
            function URLSearchParams(search) { this.get = name => search.split('=')[1]; }
            function field() {
              return {hasAttribute: () => false, setAttribute(k,v) {this.hint=v;}};
            }
            const email = field(), code = field();
            const form = {
              querySelector: s => s.includes('Verification Code') ? code : null,
              querySelectorAll: s => s.includes('Email') ? [email] : []
            };
            const document = {forms:[form]};
            function MutationObserver() { this.observe = () => {}; }
            """)
            context.evaluateScript(LoginAssistance.autocompleteHints)
            XCTAssertNil(context.exception)
            XCTAssertEqual(context.evaluateScript("email.hint === 'username'")?.toBool(), client == "qwencloud")
            XCTAssertEqual(context.evaluateScript("code.hint === 'one-time-code'")?.toBool(), client == "qwencloud")
        }
    }

    func testLoginHintsApplyToProviderFormsAndLeaveExplicitSettingsAlone() async throws {
        for host in ["auth.openai.com", "account.qwencloud.com", "unrelated.example"] {
            let context = try XCTUnwrap(JSContext())
            context.evaluateScript("""
            const location = {origin: "https://\(host)", pathname: "/login"};
            const username = {type:"email", hasAttribute: () => false, setAttribute: (k,v) => username.hint = v};
            const password = {type:"password", hasAttribute: () => true, setAttribute: () => {throw Error("overwrite")}};
            const form = {querySelector: () => null, querySelectorAll: s => s.includes("password") ? [password] : [username]};
            const document = {forms:[form]};
            function MutationObserver() { this.observe = () => {}; }
            """)
            context.evaluateScript(LoginAssistance.autocompleteHints)
            XCTAssertNil(context.exception)
            XCTAssertEqual(context.evaluateScript("username.hint === 'username'")?.toBool(), host != "unrelated.example")
        }
    }
}
