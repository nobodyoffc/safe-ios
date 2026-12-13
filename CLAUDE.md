# Safe for iOS

The iPhone/iPad port of Safe, the offline key manager and signer. Safe for
Android (`~/AndroidStudioProjects/Safe`) is the app being ported; Safe for
Mac (`~/MacApp/SafeForMac`, Kotlin) is the other port and the reference for
formats; Freer for iOS (`../freerforios`) is the reference for how a phone
app is built on the shared Swift code.

## Where the code lives

- **Crypto, backups' reading, transactions and multisig are not in this
  folder.** `FCCore`, `FCStorage`, `FCDomain` and `FCUI` are the Freer Mac
  repo's packages, referenced by path
  (`../../MacApp/FreerForMac/Packages/*`). That repo must sit beside this
  one's parent folder (`~/iosapp`) for the project to build. `FCDomain`
  links `FCTransport`; Safe never constructs anything from it. **Safe makes
  no network call: do not add one.**
- **`Safe/Core/`** is the app's own logic:
  - `Vault.swift` — which vaults exist. A password picks its vault: a
    random data key wrapped under Argon2id(password), as Android 2.4 and
    Mac 1.1 do. Kept out of device backups.
  - `SafeSession.swift` — the open vault: keys, FID list, secrets,
    multisigs, cashes, pending transactions, each a namespace of one
    `EncryptedKVStore` keyed by the data key.
  - `AppState.swift` — unlock, the idle auto-lock, and Android's lock after
    15 seconds in the background.
  - `Backup.swift` — writes key and secret backups (FTSP31, the format
    Android and Mac exchange), reads secret backups, multisig groups and
    TOTP seeds. Reading key backups is `FCDomain.KeyBackup`.
  - `OfflineTx.swift` — the `RawTxInfo` document in and out, signing,
    co-signing, assembling, and a transaction parser.
  - `Chains/` — signing for BCH, BTC, DOGE, ETH, USDT and USDC, a port
    of Safe for Android's (`FC-AJDK` `TxHandler`, `SegwitTx`, `EthTx`):
    MyCoins sends a request whose `chain` is not FCH. `ChainRequest`
    checks it and builds the unsigned TX exactly as Android does (same
    sizes, fee, dust and limits, outputs then change then OP_RETURN);
    BCH signs as FCH does, BTC and DOGE with ECDSA (BIP143 for bc1q, the
    legacy digest for 1… and D… coins, whose previous TXs must come with
    the request), ETH as EIP-1559 on chain 1 (ETH, or USDT/USDC
    `transfer`). `ChainSigning` finds the sender's key and lays out the
    review. `FCCore.Secp256k1.signRecoverable` is the one package
    addition. Keep it byte-identical to Android: `SelfCheckChainVectors`
    holds Android's own outputs for 31 requests.
  - `SelfCheck.swift` — DEBUG only; see Build and check.
- **`Safe/Views/`** — one file per home tile, `Common.swift` for the pieces
  they share (`InputBox`, `OutputBox`, the key and FID pickers, the password
  gate), `Routes.swift` for every pushed screen.
- **`Safe/Views/Tools/`** and **`Safe/Platform/`** are copies from Freer for
  iOS (`ToolsView`, `ConvertView`, `ToolFormControls`, the bottom bar, sheet
  sizing, chips). Where Freer uses its live identity, Safe asks which key
  (`MyKeyChooser`, the pickers). A fix to those files usually belongs in
  both apps.

## Layout rules (Freer for iOS's)

- A screen's actions go in `.bottomBar { … }`: secondary, primary, then
  Back, which the bar adds at the right end. A More menu goes in
  `.bottomBar(more: { … }) { … }`, which puts it first, left of the rest. A `Label` there shows its icon only; an
  unusual or irreversible action keeps its words (`Text` with
  `.frame(minHeight: 30)`). Tools and Convert forms name their buttons with
  `.toolBarActions([...])`.
- A sheet uses `sheetFrame(width:)` (scrolls) or `sheetFrame(width:height:)`
  (manages its own scroller).
- Home tiles are `HomeTile.all`, in Android's order. The gear is Android's
  settings popup plus Auto-lock and Language.
- Anything that shows or exports a private key goes through
  `PasswordGateSheet` first.
- The locked screen is the same with or without a vault on the device, and
  a wrong password answers the same after the same wait: never show
  anything there that depends on whether a vault exists.

## Different from Android, on purpose

- Tools and Convert are one pane each with chips, not a popup of activities.
- Sign TX signs both kinds: a multisig document gets this member's
  signatures and, once enough are in, a Build button. Build multisig TX
  remains for documents signed separately.
- Requests split over several QR codes: Sign TX's box keeps appending
  scans while it holds an unfinished JSON object; Android pages them with
  a header instead.
- Not ported: App Messages (the toast history) and the legacy
  password-named vault migration (there are no old iOS vaults).

## Languages

English is the source; Simplified Chinese follows the system or the gear's
Language choice (`AppLanguage`, applied at next launch).
`Safe/Localization/zh-Hans.lproj/Localizable.strings` has Safe's own entries
at the top, in Android's terms (密库, 密钥, 秘密, 钞票, 名单, 验证码), and
Freer for iOS's table below the marker line — regenerate that part with
`tools/sync-localization.sh`. Strings that are not SwiftUI literals go
through `String(localized:)`, numbers interpolated as `String(...)` so every
placeholder is `%@`.

## Build and check

    tools/build.sh                 # simulator build; prints errors and the verdict
    tools/walkthrough.sh <simulator-udid> <shots-dir> [derived-data] [only-testing]

The UI tests (`SafeUITests/WalkthroughTests`) are the only tests:
`testSelfCheck` launches with `-selfCheck`, which runs `SelfCheck` — round
trips of key and secret backups in all three modes, single-sig signing, a
2-of-3 multisig, TOTP against RFC 6238, and every other-chain vector from
Android, byte for byte — run it after touching `Core/`.
`testFlows` imports a key, saves a secret, signs a transaction and applies
it; `testOtherChains` signs a BCH and a USDT request as MyCoins sends them; `testWalkthrough` and `testChineseScreens` open every tile and save
screenshots. Run the walkthrough after touching a view.

Bundle id `com.fc.safe.ios`. Simulator builds need no signing.
