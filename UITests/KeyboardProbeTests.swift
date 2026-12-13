// SPDX-License-Identifier: AGPL-3.0-or-later
import XCTest

/// Runs only inside the Hank guest. Switches to the KeyStone keyboard, taps each probe, and prints
/// what the keyboard reports. Results are printed as "PROBE <name>: <text>" lines.
@MainActor
final class KeyboardProbeTests: XCTestCase {
    /// Walks the real Settings flow users follow: General > Keyboard > Keyboards > Add New Keyboard > KeyStone.
    func testAEnableKeyboard() throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for _ in 0..<3 where settings.staticTexts["Optimizing Search and Siri"].waitForExistence(timeout: 3) {
            settings.swipeDown(); if settings.staticTexts["Optimizing Search and Siri"].exists { settings.terminate(); settings.launch() }
        }
        func tap(_ label: String, scroll: Bool = true) {
            var el = settings.cells.staticTexts[label].firstMatch
            if !el.exists { el = settings.buttons[label].firstMatch }
            if !el.exists { el = settings.staticTexts[label].firstMatch }
            var n = 0
            while !(el.exists && el.isHittable) && scroll && n < 10 { settings.swipeUp(); n += 1 }
            if !el.waitForExistence(timeout: 5) {
                print("PROBE missing \(label); texts=\(settings.staticTexts.allElementsBoundByIndex.map { $0.label }.prefix(30)) buttons=\(settings.buttons.allElementsBoundByIndex.map { $0.label }.prefix(20))")
                XCTFail("could not find \(label)"); return
            }
            el.tap()
        }
        tap("General"); tap("Keyboard")
        for _ in 0..<3 { settings.swipeDown() }     // the Keyboards row sits at the top of this page
        tap("Keyboards", scroll: false)
        if settings.staticTexts["KeyStone"].exists { print("PROBE settings: KeyStone already enabled") }
        else {
            tap("Add New Keyboard", scroll: false); tap("KeyStone")
            print("PROBE settings: added KeyStone")
        }
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "keyboards-list"; a.lifetime = .keepAlways; add(a)
        settings.terminate()
    }

    /// Grants Full Access to KeyStone through the real Settings flow (the extension needs it for network, haptics, clipboard).
    func testBFullAccess() throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        func tap(_ label: String) {
            var el = settings.cells.staticTexts[label].firstMatch
            if !el.exists { el = settings.buttons[label].firstMatch }
            if !el.exists { el = settings.staticTexts[label].firstMatch }
            var n = 0
            while !(el.exists && el.isHittable) && n < 10 { settings.swipeUp(); n += 1 }
            XCTAssertTrue(el.waitForExistence(timeout: 5), "missing \(label)"); el.tap()
        }
        tap("General"); tap("Keyboard")
        for _ in 0..<3 { settings.swipeDown() }
        tap("Keyboards"); tap("KeyStone")
        let sw = settings.switches.firstMatch
        XCTAssertTrue(sw.waitForExistence(timeout: 5))
        if (sw.value as? String) != "1" { sw.tap(); sleep(1); if settings.alerts.buttons["Allow"].waitForExistence(timeout: 3) { settings.alerts.buttons["Allow"].tap() } }
        print("PROBE full access: \(settings.switches.firstMatch.value as? String ?? "?")")
        settings.terminate()
    }

    func testNumberRowSwipe() throws {
        let (app, _) = openKeyboard()
        func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        shot("nr-before")
        p(201, 560).press(forDuration: 0.05, thenDragTo: p(201, 500)); sleep(1); shot("nr-after-swipe-up")
        p(201, 500).press(forDuration: 0.05, thenDragTo: p(201, 560)); sleep(1); shot("nr-after-swipe-down")
    }

    private func openKeyboard() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication(); app.launch()
        let field = app.descendants(matching: .any)["tryfield"]
        XCTAssertTrue(field.waitForExistence(timeout: 10)); field.tap()
        // Long-press the globe and choose KeyStone from the input-mode list.
        let globe = app.buttons["Next keyboard"]
        if globe.waitForExistence(timeout: 5) {
            globe.press(forDuration: 1.2)
            let item = app.staticTexts.matching(NSPredicate(format: "label == %@", "KeyStone")).allElementsBoundByIndex.last ?? app.buttons["KeyStone"]
            if item.waitForExistence(timeout: 3) { item.tap() } else { print("PROBE no KeyStone in globe menu: \(app.staticTexts.allElementsBoundByIndex.map { $0.label })") }
        }
        sleep(2)
        return (app, field)
    }
    static let kbTop: CGFloat = 516, kbTotal: CGFloat = 266
    private func shot(_ name: String) {
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a)
    }
    private func tapAt(_ app: XCUIApplication, _ x: CGFloat, _ y: CGFloat) {
        // Our keys are not accessibility elements; tap by fraction of the keyboard frame.
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 402 * x, dy: Self.kbTop + Self.kbTotal * y)).tap()
    }

    func testTypingAndGestures() throws {
        let (app, field) = openKeyboard()
        shot("keyboard-initial")
        // Row geometry (no number row): bar 44, rows of 54 -> letters y centres.
        let barH: CGFloat = 44, rowH: CGFloat = 54, total = barH + rowH * 4 + 6
        func key(_ c: Character) -> (CGFloat, CGFloat)? {
            let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]; let offs: [CGFloat] = [0, 0.5, 1.5]
            for (r, row) in rows.enumerated() { if let i = row.firstIndex(of: c) {
                let col = CGFloat(row.distance(from: row.startIndex, to: i))
                return ((offs[r] + col + 0.5) / 10, (barH + rowH * CGFloat(r) + rowH / 2) / total)
            } }
            return nil
        }
        func type(_ s: String) { for c in s { if c == " " { tapAt(app, 0.5, (barH + rowH * 3 + rowH / 2) / total) } else if let k = key(c) { tapAt(app, k.0, k.1) } } }
        type("hello world ")
        print("PROBE typed1: \(field.value as? String ?? "nil")")
        type("teh ")
        print("PROBE autocorrect: \(field.value as? String ?? "nil")")
        // Keep typing after many operations (the earlier "stuck" report).
        for _ in 0..<3 { type("abc "); }
        print("PROBE still-typing: \(field.value as? String ?? "nil")")
        shot("after-typing")
        // Swipe down on the suggestion bar to reveal the number row.
        let barY = (barH / 2) / total
        let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 201, dy: Self.kbTop + Self.kbTotal * barY))
        from.press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 201, dy: Self.kbTop + Self.kbTotal * (barY + 0.2))), withVelocity: .fast, thenHoldForDuration: 0)
        sleep(1); shot("number-row-shown")
    }

    /// Types a long phrase as fast as XCUITest can tap and reports how many characters made it.
    func testFastTyping() throws {
        let (app, field) = openKeyboard()
        let barH: CGFloat = 44, rowH: CGFloat = 54, total = barH + rowH * 4 + 6
        func key(_ c: Character) -> (CGFloat, CGFloat)? {
            let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]; let offs: [CGFloat] = [0, 0.5, 1.5]
            for (r, row) in rows.enumerated() { if let i = row.firstIndex(of: c) {
                let col = CGFloat(row.distance(from: row.startIndex, to: i))
                return ((offs[r] + col + 0.5) / 10, (barH + rowH * CGFloat(r) + rowH / 2) / total)
            } }
            return nil
        }
        let phrase = "the quick brown fox jumps over the lazy dog "
        var sent = 0
        let t0 = Date()
        for _ in 0..<4 { for c in phrase { sent += 1
            if c == " " { tapAt(app, 0.5, (barH + rowH * 3 + rowH / 2) / total) } else if let k = key(c) { tapAt(app, k.0, k.1) } } }
        let got = (field.value as? String) ?? ""
        print("PROBE fast: sent \(sent) taps in \(Int(Date().timeIntervalSince(t0)))s, field has \(got.count) chars: \(got)")
        shot("fast-typing")
    }

    /// A quick vertical stroke on the keys steps the number row: hidden, digits in the toolbar space, digits plus toolbar.
    func testNumberRowKeySwipe() throws {
        let (app, field) = openKeyboard()
        func p(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        shot("nr0-start")
        p(200, 620).press(forDuration: 0.02, thenDragTo: p(200, 700), withVelocity: .fast, thenHoldForDuration: 0); sleep(1); shot("nr1-after-down")
        p(200, 620).press(forDuration: 0.02, thenDragTo: p(200, 700), withVelocity: .fast, thenHoldForDuration: 0); sleep(1); shot("nr2-after-down2")
        p(200, 700).press(forDuration: 0.02, thenDragTo: p(200, 620), withVelocity: .fast, thenHoldForDuration: 0); sleep(1); shot("nr3-after-up")
        print("PROBE field: \(field.value as? String ?? "nil")")
    }

    func testPanels() throws {
        let (app, field) = openKeyboard()
        func abs(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap() }
        // Emoji key (bottom row, second key), then close with ABC.
        abs(72, 757); sleep(2); shot("panel-emoji")
        abs(402 * 0.5, 600); sleep(1)
        abs(30, 770); sleep(1)                      // ABC
        abs(60, 546); sleep(2); shot("panel-ai")    // first tool: sparkles
        abs(370, 546); sleep(1)                     // Done
        abs(150, 546); sleep(2); shot("panel-clipboard")
        print("PROBE field: \(field.value as? String ?? "nil")")
    }

    func testGifAndTheme() throws {
        let (app, field) = openKeyboard()
        func at(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap() }
        at(150, 546); sleep(2); shot("gif-consent")     // second tool = GIF
        at(201, 585); sleep(1); shot("gif-after-tap-allow"); sleep(5); shot("gif-results")
        print("PROBE field: \(field.value as? String ?? "nil")")
    }

    /// App-side screens for the store listing and the in-app purchase review screenshot.
    func testAppScreens() throws {
        let app = XCUIApplication(bundleIdentifier: "com.wemiller.keystone")
        app.launch(); sleep(3)
        shot("app-setup")
        let pro = app.buttons["Get Pro"]
        if pro.waitForExistence(timeout: 5) { pro.tap() } else { print("PROBE no Get Pro button") }
        sleep(4); shot("app-pro-sheet")
    }

    /// Opens every panel and captures it, so layout can be judged from screenshots.
    func testPanelTour() throws {
        let (app, field) = openKeyboard()
        func at(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap() }
        shot("tour-bar")
        at(32, 546); sleep(2); shot("tour-ai"); at(356, 512); sleep(1)
        at(257, 546); sleep(2); shot("tour-settings"); at(356, 512); sleep(1)
        at(201, 546); sleep(2); shot("tour-clipboard"); at(356, 512); sleep(1)
        at(145, 546); sleep(2); shot("tour-emoji")
        at(201, 516); sleep(2); shot("tour-emoji-search-empty")
        at(80, 649); at(322, 703); at(301, 595); sleep(1); shot("tour-emoji-search-smi")
        at(360, 424); sleep(1)
        at(88, 546); sleep(2); shot("tour-gif")
        at(360, 424); sleep(1)
        at(257, 546); sleep(1)
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 201, dy: 700)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 201, dy: 560)))
        sleep(1); shot("tour-settings-scrolled")
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 201, dy: 700)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: 201, dy: 600)))
        sleep(1); shot("tour-settings-themes")
        print("PROBE field: \(field.value as? String ?? "nil")")
    }

    func testGifAndThemeCards() throws {
        let (app, _) = openKeyboard()
        func pt(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        pt(88, 546).tap(); sleep(2); shot("g-gif")
        pt(360, 424).tap(); sleep(1)
        pt(257, 546).tap(); sleep(1)
        for n in 0..<2 { pt(201, 660).press(forDuration: 0.3, thenDragTo: pt(201, 540)); sleep(1); if n == 0 { shot("g-settings-a") } }
        shot("g-settings-b")
    }

    func testApplyTheme() throws {
        let (app, field) = openKeyboard()
        func pt(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        pt(257, 546).tap(); sleep(1)
        pt(318, 607).tap(); sleep(1); shot("t-settings-midnight")
        pt(356, 512).tap(); sleep(2); shot("t-midnight-keyboard")
        for (x, y) in [(80.0, 649.0), (322.0, 703.0), (301.0, 595.0)] { pt(x, y).tap() }
        sleep(1); shot("t-midnight-typed")
        print("PROBE field: \(field.value as? String ?? "nil")")
    }

    /// Captures the keyboard's top edge in several hosts and after re-showing it, to see when iOS adds a strip above it.
    func testStripProbe() throws {
        let (app, field) = openKeyboard()
        shot("strip-1-app-first")
        app.swipeDown(); sleep(1); field.tap(); sleep(2); shot("strip-2-app-reshown")
        XCUIDevice.shared.press(.home); sleep(2)
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 0.05, thenDragTo: sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)))
        sleep(3); shot("strip-3-spotlight")
        XCUIDevice.shared.press(.home); sleep(1)
        let safari = XCUIApplication(bundleIdentifier: "com.apple.mobilesafari"); safari.launch(); sleep(3)
        let bar = safari.textFields.firstMatch; if bar.waitForExistence(timeout: 5) { bar.tap() } else { safari.buttons["Address"].firstMatch.tap() }
        sleep(3); shot("strip-4-safari")
        app.activate(); sleep(3); shot("strip-5-app-again")
        if !app.buttons["Next keyboard"].exists { field.tap(); sleep(3) }
        shot("strip-6-app-again-tapped")
        app.swipeDown(); sleep(1); field.tap(); sleep(3); shot("strip-7-reshown")
    }

    /// Prints what XCUI can see in the keyboard so capture tests can target controls by label.
    func testDumpKeyboard() throws {
        let (app, _) = openKeyboard()
        let d = app.debugDescription.split(separator: "\n").filter { $0.contains("Button") || $0.contains("Keyboard") || $0.contains("Other, ") && $0.contains("label") }
        for l in d.prefix(80) { print("PROBE el: \(l.trimmingCharacters(in: .whitespaces))") }
    }

    /// Real keyboard captures for the website and store: typing with suggestions, the number row, emoji, GIFs, Writing Tools,
    /// Settings and themes. Names are prefixed "cap-" so they can be collected in one go.
    func testMarketingCaptures() throws {
        let (app, field) = openKeyboard()
        let top: CGFloat = 531, barH: CGFloat = 44, rowH: CGFloat = 54
        func pt(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        func key(_ c: Character) -> CGPoint? {
            let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]; let offs: [CGFloat] = [0, 0.5, 1.5]
            for (r, row) in rows.enumerated() { if let i = row.firstIndex(of: c) {
                let col = CGFloat(row.distance(from: row.startIndex, to: i))
                return CGPoint(x: 402 * (offs[r] + col + 0.5) / 10, y: top + barH + rowH * CGFloat(r) + rowH / 2)
            } }
            return nil
        }
        func type(_ s: String) {
            for c in s {
                if c == " " { pt(201, top + barH + rowH * 3 + rowH / 2).tap() }
                else if let k = key(c) { pt(k.x, k.y).tap() }
                usleep(120_000)
            }
        }
        func tool(_ label: String) { let b = app.buttons[label].firstMatch; if b.waitForExistence(timeout: 4) { b.tap() } else { print("PROBE missing \(label)") } }
        func close() { pt(356, top + 18).tap(); sleep(1) }
        shot("cap-0-start")
        type("the quick brown fo")
        sleep(1); shot("cap-1-typing-suggestions")
        type("x jumped ov")
        sleep(1); shot("cap-1b-typing")
        // Number row: the handle cycles hidden -> digits in the bar -> digit row.
        tool("numberRowToggle"); sleep(1); shot("cap-2-numberrow-digits")
        tool("numberRowToggle"); sleep(1); shot("cap-2b-numberrow-full")
        tool("numberRowToggle"); sleep(1)
        // Emoji panel.
        pt(72, 766).tap(); sleep(2); shot("cap-3-emoji")
        pt(30, 770).tap(); sleep(1)
        // Writing Tools.
        tool("ai"); sleep(2); shot("cap-4-writing-tools"); close()
        // GIF search (consent first, then results).
        tool("gif"); sleep(2); shot("cap-5-gif-consent")
        let allow = app.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 3) { allow.tap(); sleep(6); shot("cap-5b-gif-trending") }
        close()
        // Settings and themes.
        tool("settings"); sleep(2); shot("cap-6-settings")
        pt(201, top + 150).press(forDuration: 0.3, thenDragTo: pt(201, top + 20)); sleep(1); shot("cap-6b-settings-scrolled")
        pt(201, top + 150).press(forDuration: 0.3, thenDragTo: pt(201, top + 40)); sleep(1); shot("cap-6c-settings-more")
        print("PROBE field: \(field.value as? String ?? "nil")")
    }
}
