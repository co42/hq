import Foundation
import Testing
@testable import HQKit

struct HashWordTests {
    func word(_ text: String, caret: Int? = nil) -> String? {
        HashWord.at(caret ?? (text as NSString).length, in: text)?.text
    }

    @Test func theWordAfterAHash() {
        #expect(word("Retry budget #do") == "do")
        #expect(word("#reg") == "reg")
        #expect(HashWord.at(16, in: "Retry budget #do")?.range == NSRange(location: 14, length: 2))
    }

    @Test func wordCharactersIncludeDashSlashAndUnderscore() {
        #expect(word("Fix #hq-v2/core_x") == "hq-v2/core_x")
        #expect(word("Fix #équipe") == "équipe")
    }

    @Test func noWordWithoutAHashOrAfterOne() {
        #expect(word("Retry budget") == nil)
        #expect(word("Retry #") == nil)
        #expect(word("") == nil)
        #expect(word("#done next") == nil)
    }

    @Test func aHashInsideAWordIsNotATag() {
        #expect(word("issue#12") == nil)
        #expect(word("C##x") == nil)
    }

    @Test func theCaretSaysWhichWord() {
        #expect(word("#doing then more", caret: 3) == "do")
        #expect(word("#doing", caret: 0) == nil)
        #expect(word("#doing", caret: 99) == nil)
    }
}
