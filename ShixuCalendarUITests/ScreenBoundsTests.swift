import XCTest

@MainActor final class ScreenBoundsTests: XCTestCase {
    func testFourMainPagesStayInsideScreen() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-showLunar", "YES", "-showHolidays", "YES"]
        app.launch()
        let welcome = app.buttons["开启有序的一天"]
        if welcome.waitForExistence(timeout: 8) { tapCenter(welcome) }
        XCTAssertTrue(app.buttons["tab.calendar"].waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThan(screen.width, 0)
        for (tab, title) in [("calendar", "日历"), ("tasks", "日程"), ("views", "视图"), ("profile", "设置")] {
            tapCenter(app.buttons["tab." + tab])
            let heading = app.staticTexts["page.title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            let titled = XCTNSPredicateExpectation(
                predicate: NSPredicate { object, _ in (object as? XCUIElement)?.label == title },
                object: heading)
            XCTAssertEqual(XCTWaiter.wait(for: [titled], timeout: 10), .completed, "Page title did not become \(title)")
            assertInsideScreen(heading, screen: screen, inset: 16)
            for name in ["calendar", "tasks", "views", "profile"] {
                assertInsideScreen(app.buttons["tab." + name], screen: screen)
            }
            if tab == "calendar" {
                assertInsideScreen(app.buttons["page.add"], screen: screen, inset: 16)
                assertInsideScreen(app.buttons["calendar.previousMonth"], screen: screen, inset: 16)
                assertInsideScreen(app.buttons["calendar.nextMonth"], screen: screen, inset: 16)
                tapCenter(app.buttons["calendar.nextMonth"])
                tapCenter(app.buttons["calendar.previousMonth"])
                let lunarDay = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "calendar.day.", "农历")).firstMatch
                XCTAssertTrue(lunarDay.exists, "Lunar dates must appear with display defaults enabled")
                assertInsideScreen(lunarDay, screen: screen, inset: 16)
            }
            if tab == "views" { assertInsideScreen(app.buttons["page.add"], screen: screen, inset: 16) }
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "screen-" + tab
            attachment.lifetime = .keepAlways
            add(attachment)
            if tab == "profile" {
                assertSettingsRowOpens(app, symbol: "person.crop.square", horizontalPosition: 0.65, destinationTitle: "数据与同步")
                assertSettingsRowOpens(app, symbol: "paintpalette", horizontalPosition: 0.97, destinationTitle: "主题设置")
                assertSettingsRowOpens(app, symbol: "bell", horizontalPosition: 0.02, destinationTitle: "通知设置")
            }
        }
    }


    /// Coordinate taps avoid XCUIElement.tap()'s scroll-to-visible AX action,
    /// which fails with kAXErrorCannotComplete on slow Intel simulators.
    private func tapCenter(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing element: \(element.identifier)")
        let ready = XCTNSPredicateExpectation(
            predicate: NSPredicate { object, _ in
                guard let frame = (object as? XCUIElement)?.frame else { return false }
                return frame.width > 0 && frame.height > 0
            },
            object: element)
        _ = XCTWaiter.wait(for: [ready], timeout: 10)
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func assertSettingsRowOpens(_ app: XCUIApplication, symbol: String, horizontalPosition: CGFloat, destinationTitle: String, file: StaticString = #filePath, line: UInt = #line) {
        let identifier = "settings.row." + symbol
        let button = app.buttons[identifier].firstMatch
        let row = button.exists ? button : app.descendants(matching: .any).matching(identifier: identifier).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Missing settings row: \(identifier)", file: file, line: line)
        let isHittable = NSPredicate { element, _ in
            (element as? XCUIElement)?.isHittable == true
        }
        let hittable = XCTNSPredicateExpectation(predicate: isHittable, object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed, "Settings row is not tappable: \(identifier)", file: file, line: line)
        row.coordinate(withNormalizedOffset: CGVector(dx: horizontalPosition, dy: 0.5)).tap()
        let destination = app.navigationBars[destinationTitle]
        XCTAssertTrue(destination.waitForExistence(timeout: 5), "Tapping row whitespace did not open \(destinationTitle)", file: file, line: line)
        if symbol == "person.crop.square" {
            assertSharingPageOpens(app, dataNavigationBar: destination, file: file, line: line)
        }
        let back = destination.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Missing back button in \(destinationTitle)", file: file, line: line)
        tapCenter(back)
        XCTAssertTrue(row.waitForExistence(timeout: 5), "Settings row did not return: \(identifier)", file: file, line: line)
        let returnedHittable = XCTNSPredicateExpectation(predicate: isHittable, object: row)
        XCTAssertEqual(XCTWaiter.wait(for: [returnedHittable], timeout: 5), .completed, "Settings row is not tappable after returning: \(identifier)", file: file, line: line)
    }

    private func assertSharingPageOpens(_ app: XCUIApplication, dataNavigationBar: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let sharingLink = app.buttons["共享日历"].firstMatch
        for _ in 0..<6 {
            if sharingLink.exists && sharingLink.isHittable { break }
            app.swipeUp()
        }
        XCTAssertTrue(sharingLink.waitForExistence(timeout: 5), "Missing sharing link in 数据与同步", file: file, line: line)
        XCTAssertTrue(sharingLink.isHittable, "Sharing link is not tappable", file: file, line: line)
        tapCenter(sharingLink)
        let sharingNavigationBar = app.navigationBars["共享日历"]
        XCTAssertTrue(sharingNavigationBar.waitForExistence(timeout: 5), "Sharing page did not open", file: file, line: line)
        XCTAssertTrue(sharingNavigationBar.isHittable, "Sharing navigation title is not visible", file: file, line: line)
        XCTAssertEqual(app.state, .runningForeground, "Opening sharing must keep the app running", file: file, line: line)
        let back = sharingNavigationBar.buttons.element(boundBy: 0)
        XCTAssertTrue(back.waitForExistence(timeout: 5), "Missing back button in 共享日历", file: file, line: line)
        tapCenter(back)
        XCTAssertTrue(dataNavigationBar.waitForExistence(timeout: 5), "Did not return to 数据与同步", file: file, line: line)
        XCTAssertEqual(app.state, .runningForeground, "Returning from sharing must keep the app running", file: file, line: line)
    }

    private func assertInsideScreen(_ element: XCUIElement, screen: CGRect, inset: CGFloat = 0, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.exists, file: file, line: line)
        // Tab transitions on slow simulators can leave an element with a
        // transient frame; wait for it to settle inside the screen before
        // checking bounds. Querying isHittable on a static text whose frame
        // is still invalid records a failure, so only buttons need it.
        let settled = XCTNSPredicateExpectation(
            predicate: NSPredicate { object, _ in
                guard let frame = (object as? XCUIElement)?.frame else { return false }
                return frame.width > 0 && frame.height > 0
                    && frame.minX >= screen.minX - 1 && frame.maxX <= screen.maxX + 1
                    && frame.minY >= screen.minY - 1 && frame.maxY <= screen.maxY + 1
            },
            object: element)
        XCTAssertEqual(XCTWaiter.wait(for: [settled], timeout: 15), .completed,
                       "Off-screen control: \(element.identifier)", file: file, line: line)
        if element.elementType == .button {
            let hittable = XCTNSPredicateExpectation(
                predicate: NSPredicate { object, _ in (object as? XCUIElement)?.isHittable == true },
                object: element)
            XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 10), .completed,
                           "Control is not tappable: \(element.identifier)", file: file, line: line)
        }
        let frame = element.frame
        XCTAssertGreaterThan(frame.width, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minX, screen.minX + inset - 1, "Left edge clipped: \(element.identifier)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, screen.maxX - inset + 1, "Right edge clipped: \(element.identifier)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, screen.minY, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, screen.maxY, file: file, line: line)
    }
}
