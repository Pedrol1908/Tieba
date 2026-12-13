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
    func testComposerPhotosEmotesAndGuestGuard() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "composer"
        app.launch()
        let send = element(app,"composer.send")
        let quality = element(app,"composer.original")
        let second = element(app,"composer.remove.1")
        XCTAssertTrue(second.waitForExistence(timeout:35))
        XCTAssertTrue(send.exists)
        XCTAssertFalse(send.isEnabled)
        // SwiftUI exposes both the full settings row and its inset UISwitch as switches.
        XCTAssertTrue(quality.waitForExistence(timeout:10))
        let control = quality.switches.firstMatch
        if control.exists { tap(control) }
        else { quality.coordinate(withNormalizedOffset:CGVector(dx:0.87,dy:0.5)).tap() }
        XCTAssertTrue(element(app,"composer.reencoded").waitForExistence(timeout:10))
        XCTAssertEqual(String(describing:quality.value ?? ""),"1")
        tap(second)
        XCTAssertTrue(second.waitForNonExistence(timeout:10))
        tap(element(app,"composer.remove.0"))
        XCTAssertTrue(quality.waitForNonExistence(timeout:10))
        tap(element(app,"composer.emotes"))
        tap(element(app,"emote.image_emoticon1"))
        let typed = app.textViews.matching(NSPredicate(format:"value CONTAINS %@", "#(呵呵)")).firstMatch
        XCTAssertTrue(typed.waitForExistence(timeout:12))
        XCTAssertFalse(send.isEnabled)
        tap(element(app,"composer.close"))
        XCTAssertTrue(send.waitForNonExistence(timeout:10))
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
    func testNightPalettePersists() {
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "theme"
        app.launch()
        let blue = app.segmentedControls.buttons["静谧蓝"]
        let grey = app.segmentedControls.buttons["深邃灰"]
        let black = app.segmentedControls.buttons["纯黑"]
        tap(grey)
        XCTAssertTrue(grey.isSelected)
        tap(blue)
        XCTAssertTrue(blue.isSelected)
        app.terminate()
        app.launch()
        XCTAssertTrue(blue.waitForExistence(timeout:25))
        XCTAssertTrue(blue.isSelected)
        tap(black)
        XCTAssertTrue(black.isSelected)
    }
    func testSharePreviewOpensForumAndReturns() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "preview"
        app.launch()
        let card = element(app,"link.open")
        tap(card)
        XCTAssertTrue(app.navigationBars["苹果吧"].waitForExistence(timeout:25))
        let row = app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@", "story.open.")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout:40))
        back(app)
        XCTAssertTrue(card.waitForExistence(timeout:20))
    }
    func testSettingsSubpagesAndReturnToAccount() {
        let app = launch()
        tap(app.tabBars.buttons["我的"])
        tap(element(app,"account.settings"))
        tap(element(app,"settings.filters"))
        XCTAssertTrue(element(app,"filters.hide").waitForExistence(timeout:20))
        back(app)
        let theme = element(app,"settings.theme")
        XCTAssertTrue(theme.waitForExistence(timeout:20))
        if !theme.isHittable { app.swipeUp() }
        tap(theme)
        tap(element(app,"theme.palette"))
        XCTAssertTrue(app.staticTexts["primary100"].waitForExistence(timeout:20))
        back(app)
        XCTAssertTrue(element(app,"theme.palette").waitForExistence(timeout:20))
        back(app)
        XCTAssertTrue(theme.waitForExistence(timeout:20))
        back(app)
        XCTAssertTrue(element(app,"account.settings").waitForExistence(timeout:20))
        XCTAssertTrue(app.tabBars.buttons["我的"].isSelected)
    }
}
