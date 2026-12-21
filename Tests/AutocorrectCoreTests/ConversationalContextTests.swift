import Foundation
import Testing
@testable import AutocorrectCore

struct ConversationalContextTests {
    private func asset(_ pairs: [(String, UInt32)]) -> Data {
        var data = Data("BACTX001".utf8)
        func append(_ n: UInt32) {
            data.append(contentsOf: (0..<4).map { UInt8(truncatingIfNeeded: n >> ($0 * 8)) })
        }
        append(UInt32(pairs.count))
        for (key,count) in pairs {
            let bytes = Array(key.utf8)
            data.append(UInt8(bytes.count))
            data.append(contentsOf: bytes)
            append(count)
        }
        return data
    }

    @Test func exactLookupAndApostrophes() throws {
        let context = try ConversationalContext(data: asset([("i don't", 200),("i know", 90),("you are", 100)]))
        #expect(context.pairCount == 3)
        #expect(context.count(previous:"i",word:"don't") == 200)
        #expect(context.count(previous:"i",word:"dont") == 0)
        #expect(context.count(previous:"you",word:"are") == 100)
        #expect(context.count(previous:"I",word:"don't") == 0)
        #expect(context.count(previous:"i",word:"do not") == 0)
    }

    @Test func malformedAssetsFailClosed() {
        for data in [Data(), asset([]), asset([("i know",0)]), asset([("i know",1),("i don't",2)]),
                     asset([("i know",1),("i know",2)]),asset([("i 'know",2)]),
                     Data(asset([("i know",1)]).dropLast()), asset([("i know",1)]) + Data([0])] {
            #expect(throws: ConversationalContext.ValidationError.invalidAsset) {
                try ConversationalContext(data:data)
            }
        }
    }
}
