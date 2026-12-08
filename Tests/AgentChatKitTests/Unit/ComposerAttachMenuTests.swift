@testable import AgentChatKit
import Testing

/// The paperclip attachment menu labels its photo/video picker clearly as "Photos & Videos".
struct ComposerAttachMenuTests {
    @Test func photoPickerMenuTitleIncludesVideos() {
        #expect(AttachRows.photosTitle == "Photos & Videos")
    }
}
