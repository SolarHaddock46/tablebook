import XCTest

@MainActor
final class AccountFlowTests: XCTestCase {
    func testRegistrationExposesBothAccountRoles() {
        let app = launchSignedOut()
        app.buttons["Создать аккаунт"].tap()

        let roles = app.segmentedControls["registration-role"]
        XCTAssertTrue(roles.waitForExistence(timeout: 5))
        XCTAssertTrue(roles.buttons["Гость"].isSelected)
        roles.buttons["Владелец"].tap()
        XCTAssertTrue(roles.buttons["Владелец"].isSelected)
        XCTAssertFalse(roles.buttons["Гость"].isSelected)
        XCTAssertTrue(app.textFields["Email"].exists)
        XCTAssertTrue(app.secureTextFields["Пароль"].exists)
    }

    func testPasswordRecoveryKeepsEmailAndReturnsToSignIn() {
        let app = launchSignedOut()
        let email = app.textFields["Email"]
        email.tap()
        email.typeText("guest@example.test")
        let recovery = app.buttons["Забыли пароль?"]
        if !recovery.isHittable { app.swipeUp() }
        recovery.tap()

        XCTAssertTrue(app.staticTexts["Сброс пароля"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Email"].value as? String, "guest@example.test")
        XCTAssertFalse(app.secureTextFields["Пароль"].exists)
        XCTAssertTrue(app.buttons["Отправить ссылку"].exists)

        app.buttons["Ко входу"].tap()
        XCTAssertTrue(app.secureTextFields["Пароль"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.textFields["Email"].value as? String, "guest@example.test")
    }

    func testSwitchingLanguageUpdatesSignInAndRecovery() {
        let app = launchSignedOut()
        app.buttons["Switch to English"].tap()

        XCTAssertTrue(app.secureTextFields["Password"].waitForExistence(timeout: 5))
        app.buttons["Forgot password?"].tap()
        XCTAssertTrue(app.staticTexts["Reset password"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Send link"].exists)

        app.buttons["Переключить на русский"].tap()
        XCTAssertTrue(app.buttons["Отправить ссылку"].waitForExistence(timeout: 5))
    }

    private func launchSignedOut() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["TABLEBOOK_UI_TEST_SESSION"] = UUID().uuidString
        app.launch()
        XCTAssertTrue(app.buttons["Создать аккаунт"].waitForExistence(timeout: 10))
        return app
    }
}
