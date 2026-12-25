import Foundation

/// Walks through an XML file by the plain name of each tag, whatever prefix the file gives it.
class Tags: NSObject, XMLParserDelegate {
    /// Why it was stopped, if this side stopped it.
    var stopped: Import.Problem?
    private var text = ""

    func open(_ tag: String, _ about: [String: String]) {}
    func close(_ tag: String, _ text: String) {}

    /// Reads to the end, or as far as it can.
    /// - Returns: false if the file broke off or broke down on the way.
    func walk(_ data: Data) throws -> Bool {
        // Some exports put spaces before the first tag, which XML doesn't allow.
        let lead = data.prefix(1024), from = lead.first == 0xFF || lead.first == 0xFE ? data.startIndex : lead.firstIndex(of: UInt8(ascii: "<")) ?? data.startIndex
        let parser = XMLParser(data: from == data.startIndex ? data : Data(data[from...]))
        parser.delegate = self
        let whole = parser.parse()
        if let stopped { throw stopped }
        return whole
    }

    // These two run for every tag, so they do nothing unless there's something to do.
    private static func plain(_ name: String) -> String { name.utf8.lastIndex(of: UInt8(ascii: ":")).map { String(name[name.utf8.index(after: $0)...]) } ?? name }
    private static func trimmed(_ text: String) -> String { text.utf8.first ?? 33 <= 32 || text.utf8.last ?? 33 <= 32 ? text.trimmingCharacters(in: .whitespacesAndNewlines) : text }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String]) {
        text = ""
        open(Self.plain(name), attributes)
        if stopped != nil { parser.abortParsing() }
    }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        close(Self.plain(name), Self.trimmed(text))
        text = ""
    }
    // Nothing worth keeping is longer than a long note.
    func parser(_ parser: XMLParser, foundCharacters more: String) { if text.utf8.count < 20_000 { text += more } }
    func parser(_ parser: XMLParser, foundCDATA block: Data) { if text.utf8.count < 20_000 { text += String(decoding: block, as: UTF8.self) } }

    // No recording makes up its own shorthand. It's an old trick to make a small file unfold into an endless one.
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) { stopped = .damaged; parser.abortParsing() }
}
