import XCTest

@MainActor final class ScreenBoundsTests: XCTestCase {
    func testFourMainPagesStayInsideScreen() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments += ["-showLunar", "YES", "-showHolidays", "YES"]
        app.launch()
        let welcome = app.buttons["开启有序的一天"]
        if welcome.waitForExistence(timeout: 8) { welcome.tap() }
        XCTAssertTrue(app.buttons["tab.calendar"].waitForExistence(timeout: 10))
        let screen = app.windows.firstMatch.frame
        XCTAssertGreaterThan(screen.width, 0)
        for (tab, title) in [("calendar", "日历"), ("tasks", "日程"), ("views", "视图"), ("profile", "设置")] {
            app.buttons["tab." + tab].tap()
            let heading = app.staticTexts["page.title"]
            XCTAssertTrue(heading.waitForExistence(timeout: 5))
            XCTAssertEqual(heading.label, title)
            assertInsideScreen(heading, screen: screen, inset: 16)
            for name in ["calendar", "tasks", "views", "profile"] {
                assertInsideScreen(app.buttons["tab." + name], screen: screen)
            }
            if tab == "calendar" {
                assertInsideScreen(app.buttons["page.add"], screen: screen, inset: 16)
                assertInsideScreen(app.buttons["calendar.previousMonth"], screen: screen, inset: 16)
                assertInsideScreen(app.buttons["calendar.nextMonth"], screen: screen, inset: 16)
                app.buttons["calendar.nextMonth"].tap()
                app.buttons["calendar.previousMonth"].tap()
                let lunarDay = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "calendar.day.", "农历")).firstMatch
                XCTAssertTrue(lunarDay.exists, "Lunar dates must appear with display defaults enabled")
                assertInsideScreen(lunarDay, screen: screen, inset: 16)
            }
            if tab == "views" { assertInsideScreen(app.buttons["page.add"], screen: screen, inset: 16) }
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "screen-" + tab
            attachment.lifetime = .keepAlways
            add(attachment)
        }
    }

    private func assertInsideScreen(_ element: XCUIElement, screen: CGRect, inset: CGFloat = 0, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.exists, file: file, line: line)
        XCTAssertTrue(element.isHittable, "Off-screen control: \(element.identifier)", file: file, line: line)
        let frame = element.frame
        XCTAssertGreaterThan(frame.width, 0, file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minX, screen.minX + inset - 1, "Left edge clipped: \(element.identifier)", file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxX, screen.maxX - inset + 1, "Right edge clipped: \(element.identifier)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(frame.minY, screen.minY, file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, screen.maxY, file: file, line: line)
    }
}
