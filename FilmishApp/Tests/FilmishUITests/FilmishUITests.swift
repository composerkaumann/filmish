import XCTest
import XCUIAutomation

@MainActor
final class FilmishUITests: XCTestCase {
    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-ApplePersistenceIgnoreState", "YES", "-AppleLocale", "et_EE"]
        app.launch()
        app.activate()
        return app
    }

    func testKeyboardAndDecimalInput() {
        let app = launchApp()
        let duration = app.textFields["totalDuration"]
        guard duration.waitForExistence(timeout: 5) else {
            XCTFail("The duration field did not appear.")
            return
        }
        let folder = app.buttons["chooseFolder"]
        let addImages = app.buttons["addImages"]
        XCTAssertTrue(folder.isHittable)
        XCTAssertTrue(addImages.isHittable)
        XCTAssertEqual(folder.frame.midY, addImages.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(addImages.frame.minX, folder.frame.maxX)
        XCTAssertFalse(app.buttons["removeAll"].isEnabled)
        XCTAssertFalse(app.buttons["createMovie"].isEnabled)
        app.checkBoxes["fadeInToggle"].click()
        let fadeDuration = app.textFields["Fade-in duration in seconds"]
        duration.click()
        duration.typeKey("a", modifierFlags: .command)
        duration.typeText("2,5")
        fadeDuration.click()
        XCTAssertEqual(duration.value as? String, "2,5")
        XCTAssertTrue(app.windows.firstMatch.exists)
    }

    func testFadeToggleEnablesDuration() {
        let app = launchApp()
        let toggle = app.checkBoxes["fadeInToggle"]
        guard toggle.waitForExistence(timeout: 8) else {
            XCTFail("The fade-in checkbox did not appear.")
            return
        }
        let duration = app.textFields["Fade-in duration in seconds"]
        XCTAssertFalse(duration.isEnabled)
        toggle.click()
        XCTAssertTrue(duration.isEnabled)
        toggle.click()
        XCTAssertFalse(duration.isEnabled)
    }
}
