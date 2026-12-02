import XCTest
@testable import GufyPlayer

final class DownloadQueueTests: XCTestCase {
    func testTaskInfoRoundTrip() {
        let info = DownloadTaskInfo(trackKey: "123", variantTag: "t320", fileExtension: "mp3")
        XCTAssertEqual(DownloadTaskInfo.decode(info.encoded()), info)
    }

    func testTaskInfoDamagedText() {
        XCTAssertNil(DownloadTaskInfo.decode(nil))
        XCTAssertNil(DownloadTaskInfo.decode(""))
        XCTAssertNil(DownloadTaskInfo.decode("123"))
    }

    func testCandidatesSkipFailed() {
        XCTAssertEqual(DownloadQueue.candidates(missing: ["1", "2", "3"], failed: ["2"]), ["1", "3"])
        XCTAssertEqual(DownloadQueue.candidates(missing: [], failed: ["2"]), [])
    }

    func testStale() {
        XCTAssertTrue(DownloadQueue.isStale(running: "9", missing: ["1", "2"]))
        XCTAssertFalse(DownloadQueue.isStale(running: "2", missing: ["1", "2"]))
    }

    func testStatus() {
        XCTAssertTrue(DownloadQueue.isSuccess(status: 200))
        XCTAssertTrue(DownloadQueue.isSuccess(status: 206))
        XCTAssertFalse(DownloadQueue.isSuccess(status: 404))
        XCTAssertFalse(DownloadQueue.isSuccess(status: 199))
    }
}
