import Testing
@testable import quern

struct NotePresentationTests {
    @Test func readerOmitsMatchingTitleWithoutChangingSavedMarkdown() {
        let saved = "\n# Project ideas\n\nA useful idea.\n\n## Next steps\n\nKeep exploring."
        #expect(NotePresentation.readingBody(saved, title: "Project ideas") == "A useful idea.\n\n## Next steps\n\nKeep exploring.")
        #expect(saved.contains("# Project ideas"))
    }

    @Test func distinctHeadingsAndParagraphsArePreserved() {
        let markdown = "# A different heading\n\nKeep this heading."
        #expect(NotePresentation.readingBody(markdown, title: "Project ideas") == markdown)
        #expect(NotePresentation.readingBody("Project ideas\n\nDetails", title: "Project ideas") == "Project ideas\n\nDetails")
        #expect(NotePresentation.readingBody("", title: "Note") == "")
    }
}
