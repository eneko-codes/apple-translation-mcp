import Foundation
import Testing

@testable import TranslationMCPCore

@Suite("Tools")
struct TranslationToolsTests {

    private func batch(_ items: [Value]) -> Value { .array(items) }
    private func plain(_ id: String, _ text: String) -> Value {
        ["clientIdentifier": .string(id), "sourceText": .string(text)]
    }

    @Test("Languages are paged by maximalIdentifier and the second page starts where the first ended")
    func languagePaging() async throws {
        let first = await call(ToolCatalog.listLanguagesName, ["limit": 2])
        #expect(!first.isError)
        #expect(first.text.hasPrefix("Showing 1–2 of 3 languages. Pass offset=2 for the next page."))
        #expect(first.text.contains("en-Latn-US") && first.text.contains("es-Latn-ES"))
        #expect(!first.text.contains("fr-Latn-FR"))
        let second = await call(ToolCatalog.listLanguagesName, ["limit": 2, "offset": 2])
        #expect(second.text.hasPrefix("Showing 3–3 of 3 languages. That is all."))
        #expect(second.text.contains("fr-Latn-FR"))
    }

    @Test("A limit outside its range is moved and says so")
    func limitMoved() async {
        let output = await call(ToolCatalog.listLanguagesName, ["limit": 5000])
        #expect(output.text.contains("limit=5000 is outside 1–100; 100 was used."))
    }

    @Test("Status reports installed, supported and unsupported")
    func status() async {
        let installed = await call(ToolCatalog.getStatusName, ["source": "es", "target": "en"])
        #expect(installed.text.contains("\"status\":\"installed\""))
        #expect(installed.text.contains("\"source\":\"es\""))
        let sameLanguage = await call(ToolCatalog.getStatusName, ["source": "en-GB", "target": "en"])
        #expect(sameLanguage.text.contains("\"status\":\"unsupported\""))
        var store = FakeTranslationStore()
        store.installed = ["en"]
        let supported = await call(ToolCatalog.getStatusName, ["source": "fr"], store: store)
        #expect(supported.text.contains("\"status\":\"supported\""))
        #expect(supported.text.contains("\"target\":null"))
    }

    @Test("A language identifier that is not one is refused")
    func badLanguage() async {
        for bad in ["", "not a language", "12 34", "-", "_"] {
            let output = await call(ToolCatalog.getStatusName, ["source": .string(bad)])
            #expect(output.isError, "\(bad)")
        }
        let missing = await call(ToolCatalog.getStatusName)
        #expect(missing.text == "Missing required argument 'source'.")
        let unknownCode = await call(ToolCatalog.getStatusName, ["source": "123"])
        #expect(!unknownCode.isError)
        #expect(unknownCode.text.contains("\"status\":\"unsupported\""))
    }

    @Test("Status for a text refuses a text whose language cannot be identified")
    func statusForText() async {
        let good = await call(ToolCatalog.getStatusForTextName, ["text": "La reunión del jueves empieza a las nueve."])
        #expect(good.text.contains("\"status\":\"installed\""))
        let short = await call(ToolCatalog.getStatusForTextName, ["text": "ok"])
        #expect(short.isError)
        #expect(short.text.contains("could not identify the language"))
        let tooLong = await call(
            ToolCatalog.getStatusForTextName,
            ["text": .string(String(repeating: "a", count: Configuration.maximumStatusTextCharacters + 1))])
        #expect(tooLong.isError)
    }

    @Test("A batch is translated and returned in request order, whatever order it finished in")
    func batchOrder() async {
        var store = FakeTranslationStore()
        store.behavior = .translateReversed
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en", "preferredStrategy": "lowLatency",
             "batch": batch([plain("a", "Uno."), plain("b", "Dos."), plain("c", "Tres.")])], store: store)
        #expect(!output.isError)
        #expect(output.text.contains("\"preferredStrategy\":\"lowLatency\""))
        let a = output.text.range(of: "\"clientIdentifier\":\"a\"")
        let b = output.text.range(of: "\"clientIdentifier\":\"b\"")
        let c = output.text.range(of: "\"clientIdentifier\":\"c\"")
        #expect(a != nil && b != nil && c != nil)
        #expect(a!.lowerBound < b!.lowerBound && b!.lowerBound < c!.lowerBound)
        #expect(output.text.contains("[en] Dos."))
        #expect(!output.text.hasPrefix("Partial"))
    }

    @Test("An attributed item keeps its runs, links, skips and time ranges")
    func attributed() async {
        let runs: Value = .array([
            ["text": "El tren ", "audioTimeRange": ["start": 1.5, "duration": 0.5]],
            ["text": "ACME Ltd", "skipsTranslation": true, "link": "https://example.com/x"],
        ])
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([["clientIdentifier": "run", "attributedSourceText": runs]])])
        #expect(!output.isError)
        #expect(output.text.contains("\"attributedTargetText\""))
        #expect(output.text.contains("\"audioTimeRange\":{\"duration\":0.5,\"start\":1.5}"))
        #expect(output.text.contains("\"skipsTranslation\":true"))
        #expect(output.text.contains("\"link\":\"https://example.com/x\""))
    }

    @Test("At the time budget the finished items are returned and the others are named")
    func partial() async {
        var store = FakeTranslationStore()
        store.behavior = .finishThenHang(1)
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([plain("first", "Uno."), plain("second", "Dos."), plain("third", "Tres.")])],
            store: store, budget: .milliseconds(300))
        #expect(!output.isError)
        #expect(output.text.hasPrefix("Partial: the time limit was reached after 1 translations. Narrow by batch."))
        #expect(output.text.contains("clientIdentifiers not translated: 'second', 'third'."))
        #expect(output.text.contains("[en] Uno."))
        #expect(!output.text.contains("[en] Dos."))
    }

    @Test("Nothing finished at the budget is an error that says so")
    func nothingFinished() async {
        var store = FakeTranslationStore()
        store.behavior = .finishThenHang(0)
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en", "batch": batch([plain("a", "Uno.")])],
            store: store, budget: .milliseconds(200))
        #expect(output.isError)
        #expect(output.text.contains("did not finish within"))
    }

    @Test("A failure after some items keeps them and names the rest")
    func failureAfterSome() async {
        var store = FakeTranslationStore()
        store.behavior = .finishThenFail(1, .internalError)
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en", "batch": batch([plain("a", "Uno."), plain("b", "Dos.")])],
            store: store)
        #expect(!output.isError)
        #expect(output.text.hasPrefix("Stopped after 1 of 2 translations: Translation reported an internal error."))
        #expect(output.text.contains("clientIdentifiers not translated: 'b'."))
    }

    @Test("An unsupported pairing and a language that is not installed are errors with their own text")
    func pairings() async {
        let sameLanguage = await call(
            ToolCatalog.translateName,
            ["installedSource": "en-GB", "target": "en", "batch": batch([plain("a", "Colour.")])])
        #expect(sameLanguage.isError)
        #expect(sameLanguage.text.contains("does not support this pairing"))
        var store = FakeTranslationStore()
        store.installed = ["en"]
        let missing = await call(
            ToolCatalog.translateName,
            ["installedSource": "fr", "target": "en", "batch": batch([plain("a", "Bonjour.")])], store: store)
        #expect(missing.isError)
        #expect(missing.text.contains("is not installed"))
        #expect(missing.text.contains("Translation Languages"))
    }

    @Test("Bad batches are refused before anything is translated")
    func refusals() async {
        func run(_ arguments: [String: Value]) async -> ToolOutput {
            await call(ToolCatalog.translateName, arguments.merging(["installedSource": "es"]) { first, _ in first })
        }
        #expect((await run([:])).text == "Missing required argument 'batch'.")
        #expect((await run(["batch": batch([])])).isError)
        let tooMany = (0...Configuration.maximumItems).map { plain("i\($0)", "x") }
        #expect((await run(["batch": batch(tooMany)])).text.contains("1 to \(Configuration.maximumItems) are allowed"))
        #expect((await run(["batch": batch([plain("a", "x"), plain("a", "y")])])).text.contains("used twice"))
        #expect((await run(["batch": batch([["clientIdentifier": "a"]])])).text.contains("exactly one of"))
        let both: Value = ["clientIdentifier": "a", "sourceText": "x", "attributedSourceText": [["text": "x"]]]
        #expect((await run(["batch": batch([both])])).text.contains("exactly one of"))
        let unknown: Value = ["clientIdentifier": "a", "sourceText": "x", "source": "x"]
        #expect((await run(["batch": batch([unknown])])).text.contains("batch[0].source"))
        #expect((await run(["batch": batch([plain("a", "x")]), "extra": 1])).text.contains("Allowed:"))
        let long = String(repeating: "a", count: Configuration.maximumCharactersPerItem + 1)
        #expect((await run(["batch": batch([plain("a", .init(stringLiteral: long))])])).isError)
        let each = String(repeating: "a", count: Configuration.maximumCharactersPerItem)
        let wholeCall = (0..<4).map { plain("i\($0)", .init(stringLiteral: each)) }
        #expect((await run(["batch": batch(wholeCall)])).text.contains("in one call"))
        let badLink: Value = ["clientIdentifier": "a", "attributedSourceText": [["text": "x", "link": "no scheme"]]]
        #expect((await run(["batch": batch([badLink])])).text.contains("absolute URL"))
        let badTime: Value = ["clientIdentifier": "a", "attributedSourceText": [["text": "x", "audioTimeRange": ["start": -1, "duration": 1]]]]
        #expect((await run(["batch": batch([badTime])])).isError)
        #expect((await run(["batch": batch([plain("a", "x")]), "preferredStrategy": "fast"])).text.contains("highFidelity, lowLatency"))
    }

    @Test("The most runs and the most characters a call accepts are accepted")
    func limitsAreInclusive() async {
        let runs: [Value] = (0..<Configuration.maximumRunsPerCall).map { ["text": .string("w\($0) ")] }
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([["clientIdentifier": "a", "attributedSourceText": .array(runs)]])])
        #expect(!output.isError)
        let tooMany = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([["clientIdentifier": "a", "attributedSourceText": .array(runs + [["text": "x"]])]])])
        #expect(tooMany.text.contains("runs"))
    }

    @Test("Every result of a call that returns most of its allowance stays inside the longest result")
    func resultFits() async {
        let each = String(repeating: "é", count: Configuration.maximumCharactersPerItem)
        let items = (0..<3).map { plain("i\($0)", .init(stringLiteral: each)) }
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en", "batch": batch(items)])
        #expect(output.text.utf16.count <= ToolStandard.longestResult)
    }

    @Test("Exactly the most items, characters and identifier length a call accepts are accepted, one more is not")
    func edges() async {
        func run(_ items: [Value]) async -> ToolOutput {
            await call(ToolCatalog.translateName, ["installedSource": "es", "target": "en", "batch": batch(items)])
        }
        let maxItems = (0..<Configuration.maximumItems).map { plain("i\($0)", "x") }
        #expect(!(await run(maxItems)).isError)
        let each = Configuration.maximumCharactersPerCall / 3
        let atLimit = (0..<3).map { plain("i\($0)", .init(stringLiteral: String(repeating: "a", count: each))) }
        #expect(!(await run(atLimit)).isError)
        let oneMore = atLimit + [plain("extra", "a")]
        #expect((await run(oneMore)).text.contains("in one call"))
        let longestIdentifier = String(repeating: "i", count: Configuration.maximumClientIdentifierCharacters)
        #expect(!(await run([plain(longestIdentifier, "x")])).isError)
        #expect((await run([plain(longestIdentifier + "i", "x")])).isError)
    }

    @Test("Links count toward the characters of a call and are bounded themselves")
    func links() async {
        let longest = "https://example.com/" + String(repeating: "a", count: Configuration.maximumLinkCharacters - 20)
        let runs: [Value] = (0..<9).map { ["text": .string("w\($0)"), "link": .string(longest)] }
        let ok = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([["clientIdentifier": "a", "attributedSourceText": .array(runs)]])])
        #expect(!ok.isError)
        #expect(ok.text.utf16.count <= ToolStandard.longestResult)
        let tooLongLink: Value = [["text": "x", "link": .string(longest + "a")]]
        let refused = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([["clientIdentifier": "a", "attributedSourceText": tooLongLink]])])
        #expect(refused.isError)
        let many: [Value] = (0..<Configuration.maximumRunsPerCall).map { _ in ["text": "w", "link": .string(longest)] }
        let overCall = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en",
             "batch": batch([["clientIdentifier": "a", "attributedSourceText": .array(many)]])])
        #expect(overCall.isError)
        #expect(overCall.text.contains("characters"))
    }

    @Test("A result too large for one answer holds fewer items and names the ones left out")
    func shortened() async {
        var store = FakeTranslationStore()
        store.behavior = .inflate(15)
        let items = (0..<3).map { plain("i\($0)", .init(stringLiteral: String(repeating: "a", count: 1000))) }
        let output = await call(
            ToolCatalog.translateName,
            ["installedSource": "es", "target": "en", "batch": batch(items)], store: store)
        #expect(!output.isError)
        #expect(output.text.utf16.count <= ToolStandard.longestResult)
        #expect(!output.text.hasPrefix("Cut at"))
        #expect(output.text.contains("left out to keep the result short"))
    }

    @Test("Language paging at its edges")
    func pagingEdges() async {
        for (asked, used) in [(0, 1), (1, 1), (100, 100), (101, 100)] {
            let output = await call(ToolCatalog.listLanguagesName, ["limit": .int(asked)])
            #expect(output.text.contains("limit=\(asked) is outside 1–100; \(used) was used.") == (asked != used), "\(asked)")
        }
        let negative = await call(ToolCatalog.listLanguagesName, ["offset": -1])
        #expect(negative.text.contains("offset=-1 is outside 0–\(Configuration.offsetRange.upperBound); 0 was used."))
        let past = await call(ToolCatalog.listLanguagesName, ["offset": 10])
        #expect(past.text.hasPrefix("Showing 0 of 3 languages: offset=10 is past the end. That is all."))
        var empty = FakeTranslationStore()
        empty.languages = []
        let none = await call(ToolCatalog.listLanguagesName, store: empty)
        #expect(!none.isError)
        #expect(none.text.contains("\"languages\":[]"))
    }

    @Test("A run that is only whitespace is kept, an empty one is refused")
    func whitespaceRuns() async {
        func run(_ runs: [Value]) async -> ToolOutput {
            await call(
                ToolCatalog.translateName,
                ["installedSource": "es", "target": "en",
                 "batch": batch([["clientIdentifier": "a", "attributedSourceText": .array(runs)]])])
        }
        let spaced = await run([["text": "Mira "], ["text": "esto", "link": "https://example.com"], ["text": " "], ["text": "ahora"]])
        #expect(!spaced.isError)
        #expect(spaced.text.contains("[en]  "))
        #expect((await run([["text": ""]])).isError)
    }

    @Test("A status text of exactly the longest length is accepted")
    func statusTextEdge() async {
        let text = String(repeating: "a", count: Configuration.maximumStatusTextCharacters)
        let output = await call(ToolCatalog.getStatusForTextName, ["text": .string(text)])
        #expect(!output.isError)
    }

    @Test("Every tool refuses an argument its schema does not list, naming the ones it takes")
    func unlistedArguments() async {
        let required: [String: [String: Value]] = [
            ToolCatalog.getStatusName: ["source": "es"],
            ToolCatalog.getStatusForTextName: ["text": "La reunión del jueves empieza a las nueve."],
            ToolCatalog.translateName: ["installedSource": "es", "batch": batch([plain("a", "x")])],
        ]
        for tool in ToolCatalog.all() {
            var arguments = required[tool.name] ?? [:]
            arguments["sample_ms"] = 5
            let output = await call(tool.name, arguments)
            #expect(output.isError, "\(tool.name)")
            #expect(output.text.contains("'sample_ms'") && output.text.contains("Allowed:"), "\(tool.name)")
        }
    }

    @Test("The strategy asked for is echoed by every tool that takes one, and a wrong one is refused by each")
    func strategyIsEchoed() async {
        let list = await call(ToolCatalog.listLanguagesName, ["preferredStrategy": "lowLatency"])
        #expect(list.text.contains("\"preferredStrategy\":\"lowLatency\""))
        let status = await call(ToolCatalog.getStatusName, ["source": "es", "preferredStrategy": "highFidelity"])
        #expect(status.text.contains("\"preferredStrategy\":\"highFidelity\""))
        let forText = await call(
            ToolCatalog.getStatusForTextName,
            ["text": "La reunión del jueves empieza a las nueve.", "preferredStrategy": "lowLatency"])
        #expect(forText.text.contains("\"preferredStrategy\":\"lowLatency\""))
        for (tool, arguments) in [
            (ToolCatalog.listLanguagesName, [String: Value]()),
            (ToolCatalog.getStatusName, ["source": "es"]),
            (ToolCatalog.getStatusForTextName, ["text": "La reunión del jueves empieza a las nueve."]),
        ] {
            let wrong = await call(tool, arguments.merging(["preferredStrategy": "fast"]) { first, _ in first })
            #expect(wrong.isError && wrong.text.contains("highFidelity, lowLatency"), "\(tool)")
        }
    }

    @Test("The source language of a translation is required and must be a language")
    func installedSourceRequired() async {
        let missing = await call(ToolCatalog.translateName, ["batch": batch([plain("a", "x")])])
        #expect(missing.text == "Missing required argument 'installedSource'.")
        let bad = await call(ToolCatalog.translateName, ["installedSource": "not a language", "batch": batch([plain("a", "x")])])
        #expect(bad.isError && bad.text.contains("installedSource"))
        let badTarget = await call(ToolCatalog.translateName, ["installedSource": "es", "target": "12 34", "batch": batch([plain("a", "x")])])
        #expect(badTarget.isError && badTarget.text.contains("target"))
    }

    @Test("An unknown tool is refused")
    func unknownTool() async {
        let output = await call("translation_download")
        #expect(output.isError)
    }
}
