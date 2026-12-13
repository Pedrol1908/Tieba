import XCTest

@MainActor
final class TiebaUITests:XCTestCase {
    private func launch() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launch()
        return app
    }
    private func element(_ app:XCUIApplication,_ id:String) -> XCUIElement {
        app.descendants(matching:.any).matching(identifier:id).firstMatch
    }
    private func tap(_ item:XCUIElement,file:StaticString = #filePath,line:UInt = #line) {
        XCTAssertTrue(item.waitForExistence(timeout:35),"Missing \(item)",file:file,line:line)
        item.tap()
    }
    private func back(_ app:XCUIApplication) {
        tap(app.navigationBars.firstMatch.buttons.firstMatch)
    }
    func testThreadReturnsToForumTab() {
        let app = launch()
        tap(app.tabBars.buttons["进吧"])
        let forum = element(app,"forum.open.苹果")
        XCTAssertTrue(forum.waitForExistence(timeout:25))
        if !forum.isHittable { app.swipeUp() }
        forum.tap()
        let row = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@", "story.open.")).firstMatch
        tap(row)
        XCTAssertTrue(element(app,"thread.title").waitForExistence(timeout:45))
        back(app)
        XCTAssertTrue(row.waitForExistence(timeout:20))
        back(app)
        let tab = app.tabBars.buttons["进吧"]
        XCTAssertTrue(tab.waitForExistence(timeout:25))
        XCTAssertTrue(tab.isSelected)
        XCTAssertTrue(forum.waitForExistence(timeout:10))
    }
    func testHomeSectionSurvivesSearch() {
        let app = launch()
        tap(element(app,"strip.查人"))
        let lookup = element(app,"lookup.nickname")
        tap(lookup)
        XCTAssertTrue(app.textFields.firstMatch.waitForExistence(timeout:15))
        back(app)
        XCTAssertTrue(lookup.waitForExistence(timeout:15))
        XCTAssertTrue(element(app,"strip.查人").isSelected)
        tap(element(app,"strip.推荐"))
        XCTAssertTrue(element(app,"strip.推荐").isSelected)
    }
}
