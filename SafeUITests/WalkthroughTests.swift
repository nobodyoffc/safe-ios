import XCTest

/// Walks the app the way a new user would — make a vault, add keys, save a
/// secret, sign a transaction — and keeps a screenshot of each screen.
///
/// The pictures go to `$SHOTS_DIR` when it is set (`tools/walkthrough.sh`
/// sets it), and are attached to the test result either way.
final class WalkthroughTests: XCTestCase {

    private var app: XCUIApplication!
    private var step = 0

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
    }

    private func snap(_ name: String) {
        step += 1
        let label = String(format: "%02d-%@", step, name)
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
        guard let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty else { return }
        let base = URL(fileURLWithPath: dir)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        try? shot.pngRepresentation.write(to: base.appendingPathComponent(label + ".png"))
        try? app.debugDescription.write(to: base.appendingPathComponent(label + ".txt"), atomically: true, encoding: .utf8)
    }

    private static let password = "walkthrough-1"

    /// Unlock, creating the vault on a fresh install.
    private func reachHome() {
        let unlockField = app.secureTextFields["unlock.password"]
        let create = app.buttons["unlock.create"]
        XCTAssertTrue(create.waitForExistence(timeout: 30), "the password screen")
        if unlockField.exists {
            unlockField.tap()
            unlockField.typeText(Self.password)
            app.buttons["unlock.confirm"].tap()
            if app.buttons["tile.myKeys"].waitForExistence(timeout: 20) { return }
        }
        create.tap()
        let first = app.secureTextFields["secure.Password"]
        XCTAssertTrue(first.waitForExistence(timeout: 10), "the create-password sheet")
        first.tap()
        first.typeText(Self.password)
        let second = app.secureTextFields["secure.Confirm Password"]
        second.tap()
        second.typeText(Self.password)
        snap("create-password")
        app.buttons["create.confirm"].tap()
        XCTAssertTrue(app.buttons["tile.myKeys"].waitForExistence(timeout: 40), "the home screen")
    }

    private func back() {
        let button = app.buttons["Back"].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: 5), "a Back button")
        button.tap()
    }

    private func type(_ text: String, into id: String) {
        let field = app.descendants(matching: .any).matching(identifier: id).firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 8), id)
        field.tap()
        field.typeText(text)
    }

    private func passGate() {
        let gate = app.secureTextFields["gate.password"]
        XCTAssertTrue(gate.waitForExistence(timeout: 8), "the password gate")
        gate.tap()
        gate.typeText(Self.password)
        app.buttons["gate.confirm"].tap()
    }

    /// The round trips of `SelfCheck`: backups, signing, multisig, TOTP.
    func testSelfCheck() {
        app.launchArguments += ["-selfCheck", "-AppleLanguages", "(en)"]
        app.launch()
        let verdict = app.staticTexts["selfcheck.verdict"]
        XCTAssertTrue(verdict.waitForExistence(timeout: 120), "the self-check finished")
        snap("self-check")
        XCTAssertEqual(verdict.label, "SELF-CHECK PASSED", app.debugDescription)
    }

    /// Every tile and the header buttons, each opened and pictured.
    func testWalkthrough() {
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        snap("launch")
        reachHome()
        snap("home")

        for id in ["fidList", "tools", "convert", "multisig", "tx", "cash", "totp", "secrets", "myKeys"] {
            let tile = app.buttons["tile.\(id)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5), id)
            tile.tap()
            sleep(1)
            snap(id)
            back()
        }
        app.buttons["home.scan"].tap()
        sleep(1)
        snap("scan")
        back()

        // The same page opened from an input's scan button: Done in place of Copy.
        app.buttons["tile.tx"].tap()
        app.buttons["tx.create"].tap()
        let inputScan = app.buttons["Scan QR code"].firstMatch
        XCTAssertTrue(inputScan.waitForExistence(timeout: 5), "an input's scan button")
        inputScan.tap()
        XCTAssertTrue(app.buttons["qr.done"].waitForExistence(timeout: 5), "Done on the scan page")
        let content = app.textViews["qr.content"]
        content.tap()
        content.typeText("hello")
        sleep(3)
        snap("scan-from-input")
        app.buttons["qr.done"].tap()
        sleep(1)
        snap("scan-returned")
        back()
        back()

        app.buttons["home.settings"].tap()
        sleep(1)
        snap("settings-menu")
        app.buttons["Security Guidelines"].tap()
        sleep(1)
        snap("guidelines")
        back()
    }

    /// Keys, a secret, a TOTP code, a cash and a signed transaction.
    func testFlows() {
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        reachHome()

        // A known key, so the FID is the same every run.
        app.buttons["tile.myKeys"].tap()
        app.buttons["keys.add"].tap()
        app.buttons["Import keys"].tap()
        type("a048f6c843f92bfe036057f7fc2bf2c27353c624cf7ad97e98ed41432f700575", into: "input.Key, cipher or backup")
        XCTAssertTrue(app.staticTexts["A private key: it will be able to sign."].waitForExistence(timeout: 5))
        type("Walk", into: "field.Label (optional)")
        snap("import-key")
        app.buttons["import.run"].tap()
        XCTAssertTrue(app.staticTexts["Saved 1 keys"].waitForExistence(timeout: 10), "the key was saved")
        back()
        let keyRow = app.buttons["key.FEk41Kqjar45fLDriztUDTUkdki7mmcjWK"]
        XCTAssertTrue(keyRow.waitForExistence(timeout: 5), "the imported key, by its FID")
        snap("keys")
        keyRow.tap()
        app.buttons["key.reveal"].tap()
        passGate()
        XCTAssertTrue(app.staticTexts["L2bHRej6Fxxipvb4TiR5bu1rkT3tRp8yWEsUy4R1Zb8VMm2x7sd8"].waitForExistence(timeout: 8), "the WIF behind the gate")
        snap("key-detail")
        back()

        // Export with a random password: the password is shown apart.
        app.buttons["keys.export"].tap()
        app.buttons["export.run"].tap()
        passGate()
        XCTAssertTrue(app.descendants(matching: .any)["output.Random Password"].waitForExistence(timeout: 30), "the random password")
        snap("export-keys")
        // Item by item: each key on a code of its own, named under it.
        let showQr = app.buttons.matching(identifier: "qr.show")
        showQr.element(boundBy: showQr.count - 1).tap()
        XCTAssertTrue(app.staticTexts["qr.item"].waitForExistence(timeout: 8), "the item line under the code")
        snap("export-keys-qr")
        let next = app.buttons["qr.next"]
        while next.isEnabled { next.tap() }
        XCTAssertTrue(app.staticTexts["qr.item"].label.hasSuffix("FEk41Kqjar45fLDriztUDTUkdki7mmcjWK"), "the key's code, by its FID")
        snap("export-keys-qr-key")
        // The QR sheet's own Back: the last one, over the export sheet's.
        let backs = app.buttons.matching(identifier: "chevron.backward")
        backs.element(boundBy: backs.count - 1).tap()
        XCTAssertTrue(app.descendants(matching: .any)["output.Random Password"].waitForExistence(timeout: 5), "back on the export")
        back()
        back()

        // A secret.
        app.buttons["tile.secrets"].tap()
        app.buttons["secrets.add"].tap()
        type("Mail", into: "field.Title")
        // TOTP rolls 16 bytes in Base32 by default.
        app.buttons["TOTP"].tap()
        app.buttons["secret.random"].tap()
        let seed = app.descendants(matching: .any).matching(identifier: "input.Content").firstMatch.value as? String ?? ""
        XCTAssertEqual(seed.count, 26, "16 random bytes in Base32")
        snap("secret-random")
        app.buttons["Password"].tap()
        app.buttons["Clear"].firstMatch.tap()
        type("hunter2", into: "input.Content")
        snap("secret-editor")
        app.buttons["secret.save"].tap()
        let secretRow = app.buttons["secret.Mail"]
        XCTAssertTrue(secretRow.waitForExistence(timeout: 5), "the saved secret")
        secretRow.tap()
        app.buttons["secret.show"].tap()
        XCTAssertTrue(app.staticTexts["hunter2"].waitForExistence(timeout: 5), "the content, once shown")
        snap("secret-detail")
        back()
        back()

        // A TOTP code.
        app.buttons["tile.totp"].tap()
        app.buttons["totp.add"].tap()
        type("otpauth://totp/Example:alice?secret=JBSWY3DPEHPK3PXP&issuer=Example", into: "input.TOTP source")
        app.buttons["totp.save"].tap()
        XCTAssertTrue(app.buttons["totp.Example: alice"].waitForExistence(timeout: 5), "the code card")
        snap("totp")
        back()

        // A cash, then a transaction spending it.
        app.buttons["tile.cash"].tap()
        app.buttons["cash.add"].tap()
        app.buttons["Add cash (UTXO)"].tap()
        type(String(repeating: "ab", count: 32), into: "input.Tx ID (64 hex)")
        type("5", into: "field.Amount (FCH)")
        type("FEk41Kqjar45fLDriztUDTUkdki7mmcjWK", into: "input.Owner FID")
        app.buttons["cash.save"].tap()
        XCTAssertTrue(app.staticTexts["Saved 1 cashes"].waitForExistence(timeout: 5), "the cash was saved")
        snap("cash")
        back()

        app.buttons["tile.tx"].tap()
        app.buttons["tx.create"].tap()
        app.buttons["tx.addInput"].tap()
        app.buttons["From My Cash…"].tap()
        app.staticTexts["5 FCH"].firstMatch.tap()
        app.buttons["Add"].firstMatch.tap()
        app.buttons["tx.addOutput"].tap()
        type("FEk41Kqjar45fLDriztUDTUkdki7mmcjWK", into: "input.Recipient FID")
        type("1.5", into: "field.Amount (FCH)")
        app.buttons["output.save"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["tx.summary"].waitForExistence(timeout: 5), "the summary")
        snap("create-tx")
        app.buttons["tx.toSign"].tap()
        XCTAssertTrue(app.buttons["tx.signNow"].waitForExistence(timeout: 8), "the sign screen")
        sleep(1)
        snap("sign-tx")
        app.buttons["tx.signNow"].tap()
        passGate()
        XCTAssertTrue(app.descendants(matching: .any)["output.Signed tx (hex — broadcast this)"].waitForExistence(timeout: 10), "the signed hex")
        snap("signed-tx")
        app.buttons["tx.savePending"].tap()
        sleep(1)
        back()
        back()
        app.buttons["tx.pending"].tap()
        sleep(1)
        snap("pending")
        app.cells.firstMatch.tap()
        app.buttons["pending.apply"].tap()
        sleep(1)
        snap("apply")
        app.alerts.buttons["Apply"].tap()
        sleep(1)
        back()
        back()
        app.buttons["tile.cash"].tap()
        // 5 in, 1.5 paid to the same FID and the change back to it.
        XCTAssertTrue(app.staticTexts["1.5 FCH"].waitForExistence(timeout: 5), "the payment arrived as a cash")
        snap("cash-after")
        back()

        // Lock and unlock.
        app.buttons["home.lock"].tap()
        XCTAssertTrue(app.secureTextFields["unlock.password"].waitForExistence(timeout: 5), "locked")
        snap("locked")
    }

    /// Requests for other chains, as MyCoins sends them, signed by the key
    /// 0x11…11 to exactly the bytes Safe for Android and MyCoins give.
    func testOtherChains() {
        app.launchArguments += ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        reachHome()

        app.buttons["tile.myKeys"].tap()
        app.buttons["keys.add"].tap()
        app.buttons["Import keys"].tap()
        type(String(repeating: "11", count: 32), into: "input.Key, cipher or backup")
        app.buttons["import.run"].tap()
        XCTAssertTrue(app.staticTexts["Saved 1 keys"].waitForExistence(timeout: 10), "the key was saved")
        back()
        back()

        let requests: [(name: String, json: String, signed: String)] = [
            ("bch", "{\"ver\":\"2\",\"chain\":\"BCH\",\"sender\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"inputs\":[{\"birthTxId\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"birthIndex\":1,\"value\":100000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"},{\"birthTxId\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"birthIndex\":0,\"value\":50000,\"owner\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\"}],\"outputs\":[{\"value\":120000,\"owner\":\"bitcoincash:qpm2qsznhks23z7629mms6s4cwef74vcwvy22gdx6a\"}],\"changeTo\":\"bitcoincash:qr78y59zz80dm3cwuk388r097pupwdguauvqmahfks\",\"feeRate\":1.0E-5}",
             "0200000002aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa0100000064417a733253a5463df6d7c9f63b2d61c7952ed6239e8cbe3fbe0c00a3884bbf51d124b34c24981acaf4acd31c4e63e1fa791f7499bf5a2c635b26940da0bb65f3bc4121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffffefcdab8967452301efcdab8967452301efcdab8967452301efcdab8967452301000000006441cba53e89cfab442187a24eecb5931f6d6b26afec056de0f9540b23f10d7354f327b1deac65c67a7e620022a5b8c8e9067136bb4f2e6b7faad8a46fb68a0a82404121034f355bdcb7cc0af728ef3cceb9615d90684bb5b2ca5f859ab0f0b704075871aaffffffff02c0d40100000000001976a91476a04053bda0a88bda5177b86a15c3b29f55987388acc8730000000000001976a914fc7250a211deddc70ee5a2738de5f07817351cef88ac00000000"),
            ("usdt", "{\"ver\":\"2\",\"chain\":\"ETH\",\"sender\":\"0x19E7E376E7C213B7E7e7e46cc70A5dD086DAff2A\",\"unsignedTx\":\"02f86d01088459682f008509502f900082fde894dac17f958d2ee523a2206206994597c13d831ec780b844a9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed0000000000000000000000000000000000000000000000000000000000bc4b20c0\"}",
             "02f8b001088459682f008509502f900082fde894dac17f958d2ee523a2206206994597c13d831ec780b844a9059cbb0000000000000000000000005aaeb6053f3e94c9b9a09f33669435e7ef1beaed0000000000000000000000000000000000000000000000000000000000bc4b20c001a09f59f2ff84da8ee24a823295de7c4ff86b553f0ee62129d29b87847eba1f5b49a028736b0747934c21100caa5fa5c43e637842362a9746c399f216eca8fb4c990d"),
        ]
        app.buttons["tile.tx"].tap()
        app.buttons["tx.sign"].tap()
        for request in requests {
            let box = app.descendants(matching: .any).matching(identifier: "input.Unsigned tx JSON").firstMatch
            XCTAssertTrue(box.waitForExistence(timeout: 8), "the request box")
            if app.buttons["Clear"].firstMatch.exists { app.buttons["Clear"].firstMatch.tap() }
            box.tap()
            box.typeText(request.json)
            XCTAssertTrue(app.descendants(matching: .any)["chain.banner"].waitForExistence(timeout: 8), "the review of \(request.name)")
            XCTAssertTrue(app.descendants(matching: .any)["chain.payment"].exists, "the payment card")
            app.swipeUp()
            snap("chain-\(request.name)-review")
            app.buttons["tx.signNow"].tap()
            passGate()
            let signedText = app.staticTexts.matching(NSPredicate(format: "label == %@", request.signed)).firstMatch
            XCTAssertTrue(signedText.waitForExistence(timeout: 10), "the signed \(request.name) TX")
            snap("chain-\(request.name)-signed")
            app.swipeDown()
        }

        // Create TX's Import: an FCH TX fills the form, another chain's
        // request opens Sign TX on its review.
        back()
        let fchTx = #"{"ver":"2","sender":"FUqvgtMU7YT2TbVXH3G39heb4C7QvpgJag","feeRate":0.00001,"inputs":[{"owner":"FUqvgtMU7YT2TbVXH3G39heb4C7QvpgJag","value":100000000,"birthTxId":"\#(String(repeating: "ab", count: 32))","birthIndex":0}],"outputs":[{"owner":"FEk41Kqjar45fLDriztUDTUkdki7mmcjWK","value":50000000}]}"#
        for (name, json, expected) in [("fch", fchTx, "tx.summary"), ("usdt", requests[1].json, "chain.banner")] {
            app.buttons["tx.create"].tap()
            app.buttons["tx.import"].tap()
            type(json, into: "input.Unsigned tx JSON")
            app.buttons["import.tx.run"].tap()
            XCTAssertTrue(app.descendants(matching: .any)[expected].waitForExistence(timeout: 8), "the imported \(name) TX")
            snap("import-\(name)")
            back()
            if name == "usdt" { back() }
        }
    }

    /// A shorter pass in Chinese.
    func testChineseScreens() {
        app.launchArguments += ["-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launch()
        snap("zh-launch")
        reachHome()
        snap("zh-home")
        for id in ["tools", "tx", "myKeys", "secrets"] {
            app.buttons["tile.\(id)"].tap()
            sleep(1)
            snap("zh-\(id)")
            app.buttons["返回"].firstMatch.tap()
        }
        app.buttons["home.settings"].tap()
        sleep(1)
        snap("zh-settings")
    }
}
