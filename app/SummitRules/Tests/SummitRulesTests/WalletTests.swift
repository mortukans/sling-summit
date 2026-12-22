// WalletTests.swift - gems and boosters on two devices. Runs on Linux with `swift test`.
import XCTest
@testable import SummitRules

final class WalletTests: XCTestCase {
    private let eco = MapEconomy(level: 1, targetMinutes: 15, plannedRides: 13, coinUnit: 5, prices: [:])

    private func start(_ owner: String) -> SaveData {
        var s = SaveData(); s.ridesEver = 5; s.gems = 100; s.boosters = ["rocket": 3, "magnet": 2]; s.wallet.owner = owner
        return s
    }
    private func sync(_ a: inout SaveData, _ b: inout SaveData) {
        a = a.merged(with: b) { _ in eco }; b = b.merged(with: a) { _ in eco }
        XCTAssertEqual(a.gems, b.gems); XCTAssertEqual(a.boosters, b.boosters); XCTAssertEqual(a.wallet, b.wallet)
        XCTAssertEqual(a.gems, a.wallet.balance("gems"))
        XCTAssertEqual(a.merged(with: b) { _ in eco }, a, "merging again changes nothing")
    }

    func testBothPurchasesCount() {
        var phone = start("phone"), pad = start("pad")
        phone.gems += 450; pad.gems += 1200
        sync(&phone, &pad)
        XCTAssertEqual(phone.gems, 1750)
        phone.gems -= 200; pad.gems += 10
        sync(&phone, &pad)
        XCTAssertEqual(phone.gems, 1560)
        XCTAssertEqual(phone.wallet.owner, "phone"); XCTAssertEqual(pad.wallet.owner, "pad")
    }

    func testUsedBoostersStayUsed() {
        var phone = start("phone"), pad = start("pad")
        phone.boosters["rocket"] = 0; phone.boosters["magnet", default: 0] -= 1; pad.boosters["magnet", default: 0] += 4
        sync(&phone, &pad)
        XCTAssertEqual(phone.boosters, ["rocket": 0, "magnet": 5])
    }

    func testSameGemsSpentTwiceAreForgivenOnce() {
        var phone = start("phone"), pad = start("pad")
        phone.gems = 0; pad.gems = 0
        sync(&phone, &pad)
        XCTAssertEqual(phone.gems, 0)
        pad.gems += 450
        sync(&phone, &pad)
        XCTAssertEqual(phone.gems, 450, "a purchase is never eaten by an old debt")
    }

    func testAReceiptCountsOnce() throws {
        var phone = start("phone"), pad = start("pad")
        XCTAssertTrue(phone.credit("gems", 450, receipt: "77"))
        XCTAssertFalse(phone.credit("gems", 450, receipt: "77"), "the write failed and the App Store sent it again")
        XCTAssertEqual(phone.gems, 550)
        XCTAssertTrue(pad.credit("gems", 450, receipt: "77")); XCTAssertTrue(pad.credit("rocket", 3, receipt: "78"))
        sync(&phone, &pad)
        XCTAssertEqual(phone.gems, 550); XCTAssertEqual(phone.boosters["rocket"], 6)
        var again = try XCTUnwrap(SaveFile.decode(try XCTUnwrap(SaveFile.encode(phone))))
        XCTAssertEqual(again, phone)
        XCTAssertFalse(again.credit("gems", 450, receipt: "77"), "also after a restart")
    }

    func testSpendGems() {
        var s = start("phone")
        XCTAssertFalse(s.spendGems(101)); XCTAssertEqual(s.gems, 100)
        XCTAssertTrue(s.spendGems(100)); XCTAssertEqual(s.gems, 0)
    }

    /// The same build 14 save on two devices is one save, not two.
    func testOldSaveOnTwoDevices() throws {
        var phone = try XCTUnwrap(SaveFile.decode(Data(SaveTests.build14.utf8))), pad = phone
        phone.migrate { _ in nil }; pad.migrate { _ in nil }
        phone.wallet.owner = "phone"; pad.wallet.owner = "pad"
        phone.boosters["rocket", default: 0] -= 1; pad.gems += 30
        sync(&phone, &pad)
        XCTAssertEqual(phone.gems, 100_092); XCTAssertEqual(phone.boosters, ["rocket": 97, "magnet": 99])
    }

    /// 300 random histories with syncs in between: everything added minus everything used, on both devices.
    func testRandomHistories() {
        for _ in 0..<300 {
            var phone = start("phone"), pad = start("pad"), gems = 100
            for _ in 0..<30 {
                let n = Int.random(in: 1...60)
                switch Int.random(in: 0..<5) {
                case 0: phone.gems += n; gems += n
                case 1: pad.gems += n; gems += n
                case 2: if phone.spendGems(n) { gems -= n; sync(&phone, &pad) }
                case 3: sync(&phone, &pad); if pad.spendGems(n) { gems -= n; sync(&phone, &pad) }
                default: sync(&phone, &pad); XCTAssertEqual(phone.gems, gems)
                }
            }
        }
    }
}
