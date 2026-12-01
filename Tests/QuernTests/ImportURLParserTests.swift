import Testing
@testable import quern

struct ImportURLParserTests {
    @Test func acceptsPastedLinksAndKeepsTheirOrderWithoutDuplicates() {
        #expect(ImportURLParser.parse("Read https://example.com/a, then https://example.com/b. https://example.com/a") == ["https://example.com/a", "https://example.com/b"])
        #expect(ImportURLParser.parse("example.com/path") == ["https://example.com/path"])
        #expect(ImportURLParser.parse("http://localhost:3000/test") == ["http://localhost:3000/test"])
    }

    @Test func rejectsPlainWordsAndNonWebSchemes() {
        #expect(ImportURLParser.parse("just some words").isEmpty)
        #expect(ImportURLParser.parse("file:///private/data").isEmpty)
        #expect(ImportURLParser.parse("javascript:alert(1)").isEmpty)
        #expect(ImportURLParser.parse("   ").isEmpty)
    }

    @Test func preservesBalancedURLParenthesesAndDecodesPastedAmpersands() {
        #expect(ImportURLParser.parse("(https://en.wikipedia.org/wiki/Function_(mathematics)).") == ["https://en.wikipedia.org/wiki/Function_(mathematics)"])
        #expect(ImportURLParser.parse("https://example.com/?a=1&amp;b=2") == ["https://example.com/?a=1&b=2"])
    }
}
