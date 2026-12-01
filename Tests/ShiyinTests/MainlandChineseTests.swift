import Foundation
import XCTest
@testable import Shiyin

final class MainlandChineseTests: ShiyinTestCase {
    func testTraditionalAndSimplifiedTaiwanTermsWithProtectedNames() {
        let normalize = ChineseScript.Mainland(preserving: ["陳庭瑋", "軟體協會"])
        let original = "陳庭瑋與軟體協會用 Zoom 查閱影片、網路軟體和网路资料。證據保全。"
        let expected = "陳庭瑋与軟體協會用 Zoom 查阅视频、网络软件和网络资料。证据保全。"
        XCTAssertEqual(normalize(original), expected)
        XCTAssertEqual(normalize(expected), expected)
        XCTAssertEqual(normalize("軟體動物"), "软体动物")
    }

    func testGeneratedNotesKeepStructureTimesAndLinkDestinations() {
        var notes = MeetingNotes(title: "軟體會議", summary: [], decisions: [], actionItems: [],
                                 openQuestions: [], topics: [], custom: [], reviewItems: [], people: [])
        notes.summary = [.init(text: "**網路**、[影片](https://example.test/軟體)和 `軟體`", time: "01:02")]
        let normalize = ChineseScript.Mainland(preserving: [], markdown: true)
        let result = notes.normalizingGeneratedText(normalize.callAsFunction)
        XCTAssertEqual(result.title, "软件会议")
        XCTAssertEqual(result.summary[0].text, "**网络**、[视频](https://example.test/軟體)和 `軟體`")
        XCTAssertEqual(result.summary[0].time, "01:02")
    }

    func testSimplifiedExportLeavesAuthoredContentUntouched() {
        let originalInterface = MeetingLanguage.testInterface
        MeetingLanguage.testInterface = "zh-Hans"
        defer { MeetingLanguage.testInterface = originalInterface }
        let meeting = Meeting(title: "手寫標題", meetingDate: "2026-01-01", sourceFilename: "sample", templateId: "general", source: "import")
        let segment = Segment(meetingId: 1, seq: 0, start: 0, end: 2, text: "软件交接與手改字", lowConfidence: false, speaker: 1)
        let bundle = ExportBundle(meeting: meeting, segments: [segment], speakers: [1: "陳庭瑋"], bookmarks: [], notes: nil)
        let html = TranscriptExporter.html(bundle, times: true, speakers: true)
        XCTAssertTrue(html.contains("lang=\"zh-Hans\""))
        XCTAssertTrue(html.contains("手寫標題"))
        XCTAssertTrue(html.contains("软件交接與手改字"))
        let srt = TranscriptExporter.text(bundle, format: "srt", times: true, speakers: true)
        XCTAssertTrue(srt.contains("00:00:00,000 --> 00:00:02,000"))
        XCTAssertTrue(srt.contains("陳庭瑋"))
    }

    func testOnlyChineseMeetingLanguagesGetScriptConversion() {
        let originalInterface = MeetingLanguage.testInterface
        MeetingLanguage.testInterface = "zh-Hans"
        defer { MeetingLanguage.testInterface = originalInterface }
        XCTAssertEqual(AppSettings.normalizeGenerated(.zh)("軟體"), "软件")
        XCTAssertEqual(AppSettings.normalizeGenerated(.en)("Zoom 軟體"), "Zoom 軟體")
        XCTAssertEqual(AppSettings.normalizeGenerated(.ja)("会議の議事録"), "会議の議事録")
        XCTAssertTrue(NotesPrompt.system(.zh).contains("中国大陆简体中文"))
        XCTAssertTrue(NotesPrompt.system(.zh).contains("中国大陆通行的法律术语"))
    }
}
