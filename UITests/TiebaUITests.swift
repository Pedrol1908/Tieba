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
    func testGuestCanEditLocalSignExclusionsWithoutEnablingWrites() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "settings"
        app.launch()
        let open = element(app,"settings.signNames")
        tap(open)
        let input = element(app,"signNames.input")
        let add = element(app,"signNames.add")
        let remove = element(app,"signNames.remove.10502")
        XCTAssertTrue(input.waitForExistence(timeout:12))
        if remove.exists { tap(remove) }
        XCTAssertFalse(add.isEnabled)
        tap(input)
        input.typeText("10502")
        tap(add)
        XCTAssertTrue(remove.waitForExistence(timeout:12))
        app.terminate()
        app.launch()
        tap(open)
        tap(remove)
        XCTAssertTrue(remove.waitForNonExistence(timeout:10))
        XCTAssertTrue(app.staticTexts["还没有添加任何吧"].waitForExistence(timeout:10))
    }
    func testFollowingSkipsUnsupportedPageAndOpensNextBatch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "following-fixture"
        app.launch()
        let next = element(app,"feed.continue")
        tap(next)
        let story = element(app,"story.open.172")
        XCTAssertTrue(story.waitForExistence(timeout:15))
        XCTAssertTrue(story.label.contains("关注动态测试帖"))
        XCTAssertFalse(element(app,"story.open.171").exists)
        XCTAssertFalse(next.exists)
        XCTAssertTrue(app.staticTexts["已显示全部"].waitForExistence(timeout:10))
    }
    func testThreadLikeUndoAndFailedWriteRequiresReload() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "like-fixture"
        app.launch()
        let button = element(app,"story.like.10")
        XCTAssertTrue(button.waitForExistence(timeout:35))
        XCTAssertEqual(button.label,"点赞")
        XCTAssertEqual(button.value as? String,"12 个赞")
        tap(button)
        XCTAssertEqual(button.label,"取消点赞")
        XCTAssertEqual(button.value as? String,"13 个赞")
        tap(button)
        XCTAssertEqual(button.label,"点赞")
        XCTAssertEqual(button.value as? String,"12 个赞")
        tap(button)
        XCTAssertFalse(button.isEnabled)
        XCTAssertEqual(button.label,"请刷新核对点赞状态")
        tap(element(app,"like.fixture.reload"))
        XCTAssertTrue(button.isEnabled)
        XCTAssertEqual(button.value as? String,"12 个赞")
    }
    func testForumSignedAndUnfollowConfirmation() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "forum-fixture"
        app.launch()
        let signed = element(app,"forum.sign")
        let remove = element(app,"forum.unfollow")
        let follow = element(app,"forum.follow")
        XCTAssertTrue(signed.waitForExistence(timeout:35))
        XCTAssertFalse(signed.isEnabled)
        XCTAssertTrue(element(app,"forum.experience").label.contains("42 / 100"))
        XCTAssertTrue(element(app,"forum.streak").label.contains("7 天"))
        tap(remove)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout:10))
        XCTAssertTrue(app.buttons["确认取消关注"].exists)
        tap(app.buttons["保留关注"])
        XCTAssertTrue(app.alerts.firstMatch.waitForNonExistence(timeout:10))
        XCTAssertTrue(remove.waitForExistence(timeout:10))
        XCTAssertFalse(follow.exists)
        tap(remove)
        tap(app.buttons["确认取消关注"])
        XCTAssertTrue(follow.waitForExistence(timeout:10))
        XCTAssertFalse(signed.exists)
    }
    func testCollapsedGalleryOpensAndReturns() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "collapsed-gallery"
        app.launch()
        let open = element(app,"photos.openCollapsed")
        tap(open)
        let counter = element(app,"gallery.position")
        XCTAssertTrue(counter.waitForExistence(timeout:15))
        XCTAssertTrue(counter.label.contains("1 / 2"))
        tap(element(app,"gallery.close"))
        XCTAssertTrue(counter.waitForNonExistence(timeout:10))
        XCTAssertTrue(open.waitForExistence(timeout:10))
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
        XCTAssertTrue(row.waitForExistence(timeout:35))
        XCTAssertFalse(app.buttons.matching(NSPredicate(format:"identifier BEGINSWITH %@", "story.like.")).firstMatch.exists)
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
    func testWallpaperCropCancelSaveAndRelaunch() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-AppleLanguages","(zh-Hans)","-AppleLocale","zh_CN"]
        app.launchEnvironment["TIEBA_PREVIEW"] = "wallpaper"
        app.launch()
        let pick = element(app,"wallpaper.fixture")
        let saved = element(app,"wallpaper.saved")
        let crop = element(app,"wallpaper.crop")
        let slider = app.sliders["wallpaper.zoom"]
        let remove = element(app,"wallpaper.remove")
        tap(pick)
        XCTAssertTrue(crop.waitForExistence(timeout:15))
        XCTAssertTrue(slider.waitForExistence(timeout:10))
        let first = crop.value as? String
        XCTAssertNotNil(first)
        slider.adjust(toNormalizedSliderPosition:0.45)
        let enlarged = crop.value as? String
        XCTAssertNotEqual(first,enlarged)
        let start = crop.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.5))
        start.press(forDuration:0.2,thenDragTo:crop.coordinate(withNormalizedOffset:CGVector(dx:0.7,dy:0.7)))
        XCTAssertNotEqual(enlarged,crop.value as? String)
        tap(element(app,"wallpaper.reset"))
        XCTAssertEqual(first,crop.value as? String)
        slider.adjust(toNormalizedSliderPosition:0.25)
        tap(element(app,"wallpaper.apply"))
        XCTAssertTrue(saved.waitForExistence(timeout:20))
        let size = saved.label
        XCTAssertTrue(size.contains("×"))
        tap(pick)
        tap(element(app,"wallpaper.cancel"))
        XCTAssertTrue(saved.waitForExistence(timeout:15))
        XCTAssertEqual(size,saved.label)
        app.terminate()
        app.launch()
        XCTAssertTrue(saved.waitForExistence(timeout:25))
        XCTAssertEqual(size,saved.label)
        for _ in 0..<4 {
            if remove.exists && remove.isHittable { break }
            app.swipeUp()
        }
        tap(remove)
        XCTAssertTrue(remove.waitForNonExistence(timeout:10))
        app.terminate()
        app.launch()
        XCTAssertTrue(pick.waitForExistence(timeout:25))
        XCTAssertFalse(saved.exists)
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
