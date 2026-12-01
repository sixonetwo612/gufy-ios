import XCTest
@testable import GufyPlayer

// The AutoEQ index, search, profile URL and profile parser (no network).
final class AutoEQTests: XCTestCase {
    private let sampleIndex = """
    # Index
    This is a list of all equalization profiles.

    - [Sennheiser HD 650](./oratory1990/over-ear/Sennheiser%20HD%20650) by oratory1990
    - [Sennheiser HD 650](./crinacle/GRAS%2043AG-7%20over-ear/Sennheiser%20HD%20650) by crinacle on GRAS 43AG-7
    - [1MORE Aero (ANC Off)](./HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20(ANC%20Off)) by HypetheSonics on GRAS RA0045
    - [Sony WH-1000XM4](./rtings/over-ear/Sony%20WH-1000XM4) by rtings
    """

    func testIndexLinesAreParsed() {
        let list = AutoEQ.parseIndex(sampleIndex)
        XCTAssertEqual(list.count, 4)
        XCTAssertEqual(list[0].name, "Sennheiser HD 650")
        XCTAssertEqual(list[0].source, "by oratory1990")
        XCTAssertEqual(list[0].folder, "oratory1990/over-ear/Sennheiser HD 650")
        XCTAssertEqual(list[1].source, "by crinacle on GRAS 43AG-7")
        XCTAssertEqual(list[1].folder, "crinacle/GRAS 43AG-7 over-ear/Sennheiser HD 650")
        // A folder that holds brackets stays whole.
        XCTAssertEqual(list[2].name, "1MORE Aero (ANC Off)")
        XCTAssertEqual(list[2].folder, "HypetheSonics/GRAS RA0045 in-ear/1MORE Aero (ANC Off)")
    }

    func testSearchNeedsEveryWordAndIgnoresCase() {
        let list = AutoEQ.parseIndex(sampleIndex)
        XCTAssertEqual(AutoEQ.search(list, query: "hd 650").count, 2)
        XCTAssertEqual(AutoEQ.search(list, query: "SENNHEISER crinacle").count, 1)
        XCTAssertEqual(AutoEQ.search(list, query: "sennheiser sony").count, 0)
        XCTAssertEqual(AutoEQ.search(list, query: "   ").count, 0)
    }

    func testSearchStopsAtTwentyFiveResults() {
        let many = (0..<60).map { AutoEQEntry(name: "Phone \($0)", source: "by test", folder: "t/over-ear/Phone \($0)") }
        XCTAssertEqual(AutoEQ.search(many, query: "phone").count, 25)
        XCTAssertEqual(AutoEQ.search(many, query: "phone 5").count, 15)   // 5, 15, 25, 35, 45 and 50...59
    }

    func testProfileURLEncodesEverySegment() {
        let url = AutoEQ.profileURL(folder: "oratory1990/over-ear/Sennheiser HD 650")
        XCTAssertEqual(url?.absoluteString,
                       "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/oratory1990/over-ear/Sennheiser%20HD%20650/Sennheiser%20HD%20650%20ParametricEQ.txt")
        let brackets = AutoEQ.profileURL(folder: "HypetheSonics/GRAS RA0045 in-ear/1MORE Aero (ANC Off)")
        XCTAssertEqual(brackets?.absoluteString,
                       "https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/HypetheSonics/GRAS%20RA0045%20in-ear/1MORE%20Aero%20%28ANC%20Off%29/1MORE%20Aero%20%28ANC%20Off%29%20ParametricEQ.txt")
        XCTAssertEqual(AutoEQ.encodeSegment("a b/c-d_e.f~g"), "a%20b%2Fc-d_e.f~g")
    }

    func testProfileParsing() throws {
        let text = """
        Preamp: -6.2 dB
        Filter 1: ON LSC Fc 105 Hz Gain 5.5 dB Q 0.70
        Filter 2: ON PK Fc 180 Hz Gain -3.3 dB Q 0.57
        Filter 3: OFF PK Fc 500 Hz Gain 2.0 dB Q 1.00
        Filter 4: ON HSC Fc 10000 Hz Gain -1.1 dB Q 0.70
        """
        let profile = try AutoEQ.parseProfile(text)
        XCTAssertEqual(profile.preamp, -6.2, accuracy: 1e-9)
        XCTAssertEqual(profile.filters.count, 3)
        XCTAssertEqual(profile.filters[0], EQFilter(kind: .lowShelf, frequency: 105, q: 0.7, gain: 5.5))
        XCTAssertEqual(profile.filters[1], EQFilter(kind: .peak, frequency: 180, q: 0.57, gain: -3.3))
        XCTAssertEqual(profile.filters[2], EQFilter(kind: .highShelf, frequency: 10000, q: 0.7, gain: -1.1))
    }

    func testMissingPreampIsZero() throws {
        let profile = try AutoEQ.parseProfile("Filter 1: ON PK Fc 1000 Hz Gain 1.0 dB Q 1.00")
        XCTAssertEqual(profile.preamp, 0)
    }

    func testTooManyFiltersIsAnError() {
        let lines = (1...11).map { "Filter \($0): ON PK Fc \(100 * $0) Hz Gain 1.0 dB Q 1.00" }.joined(separator: "\n")
        XCTAssertThrowsError(try AutoEQ.parseProfile(lines)) { error in
            XCTAssertEqual(error as? AutoEQError, .tooManyFilters)
            XCTAssertEqual(error.localizedDescription, "This profile has too many filters.")
        }
        // Ten active filters plus an OFF line is fine.
        let ten = (1...10).map { "Filter \($0): ON PK Fc \(100 * $0) Hz Gain 1.0 dB Q 1.00" }.joined(separator: "\n")
        XCTAssertNoThrow(try AutoEQ.parseProfile(ten + "\nFilter 11: OFF PK Fc 5000 Hz Gain 1.0 dB Q 1.00"))
    }

    func testFakeProfileParses() throws {
        let profile = try AutoEQ.parseProfile(AutoEQ.fakeProfileText)
        XCTAssertEqual(profile.filters.count, 3)
        XCTAssertEqual(AutoEQ.fakeEntries.count, 3)
    }
}
