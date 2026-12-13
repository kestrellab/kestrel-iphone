import SwiftUI

// MARK: - Content

/// The help articles shipped with the app (`Resources/kestrel_help.json`), grouped into sections. English only, and
/// read from the bundle: there is no server to fetch newer ones from.
struct HelpGuide: Decodable, Equatable {
    var version: Int
    var sections: [HelpGuideSection]

    static let bundled: HelpGuide = load(Bundle.main.url(forResource: "kestrel_help", withExtension: "json"))

    static func load(_ url: URL?) -> HelpGuide {
        guard let url, let data = try? Data(contentsOf: url) else { return HelpGuide(version: 1, sections: []) }
        return decode(data) ?? HelpGuide(version: 1, sections: [])
    }

    static func decode(_ data: Data) -> HelpGuide? {
        try? JSONDecoder().decode(HelpGuide.self, from: data)
    }

    var articles: [HelpGuideArticle] { sections.flatMap(\.articles) }

    func article(_ id: String) -> HelpGuideArticle? { articles.first { $0.id == id } }

    func section(of article: HelpGuideArticle) -> HelpGuideSection? {
        sections.first { $0.articles.contains { $0.id == article.id } }
    }
}

struct HelpGuideSection: Decodable, Identifiable, Equatable {
    let id: String
    let title: String
    let articles: [HelpGuideArticle]
}

struct HelpGuideArticle: Decodable, Identifiable, Hashable {
    let id: String
    let title: String
    var keywords: [String] = []
    let body: String

    private enum CodingKeys: String, CodingKey { case id, title, keywords, body }

    init(id: String, title: String, keywords: [String] = [], body: String) {
        (self.id, self.title, self.keywords, self.body) = (id, title, keywords, body)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        keywords = (try? c.decodeIfPresent([String].self, forKey: .keywords)) ?? []
        body = (try? c.decodeIfPresent(String.self, forKey: .body)) ?? ""
    }
}

/// An article body is plain text: blank lines separate paragraphs, and lines starting with "- " make a bulleted list.
enum HelpGuideText {
    enum Block: Equatable {
        case paragraph(String)
        case list([String])
    }

    static func blocks(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var paragraph: [String] = []
        var items: [String] = []
        func endParagraph() {
            if !paragraph.isEmpty { blocks.append(.paragraph(paragraph.joined(separator: " "))) }
            paragraph = []
        }
        func endList() {
            if !items.isEmpty { blocks.append(.list(items)) }
            items = []
        }
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                endParagraph()
                endList()
            } else if line.hasPrefix("- ") {
                endParagraph()
                items.append(String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces))
            } else {
                endList()
                paragraph.append(line)
            }
        }
        endParagraph()
        endList()
        return blocks
    }
}

/// The search field: every word typed has to appear in an article's title, keywords or body, ignoring case and
/// accents. Articles that match in the title come first, then keywords, then the body.
enum HelpGuideSearch {
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    static func results(_ query: String, in articles: [HelpGuideArticle]) -> [HelpGuideArticle] {
        let words = fold(query).split { $0.isWhitespace || $0 == "," }.map(String.init)
        guard !words.isEmpty else { return articles }
        var scored: [(score: Int, index: Int, article: HelpGuideArticle)] = []
        for (index, article) in articles.enumerated() {
            let title = fold(article.title)
            let keywords = fold(article.keywords.joined(separator: " | "))
            let body = fold(article.body)
            var score = 0
            var matchesAll = true
            for word in words {
                if title.contains(word) {
                    score += 4
                } else if keywords.contains(word) {
                    score += 3
                } else if body.contains(word) {
                    score += 1
                } else {
                    matchesAll = false
                    break
                }
            }
            if matchesAll { scored.append((score, index, article)) }
        }
        return scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }.map(\.article)
    }
}

// MARK: - Screens

/// Settings › About › Help: the articles by section, a search field and, at the end, Report a problem.
struct HelpGuideView: View {
    var guide: HelpGuide = .bundled
    @State private var query = ""

    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ForEach(guide.sections) { section in
                    Section(section.title) {
                        ForEach(section.articles) { article in row(article) }
                    }
                }
            } else {
                let found = HelpGuideSearch.results(query, in: guide.articles)
                Section {
                    if found.isEmpty {
                        Text(String(format: "No articles match “%@”.".localized, query)).foregroundStyle(.secondary)
                    } else {
                        ForEach(found) { article in row(article) }
                    }
                } header: {
                    Text("Results")
                }
            }
            Section {
                NavigationLink { ProblemReportForm() } label: {
                    Label("Report a problem", systemImage: "exclamationmark.bubble")
                }
                .accessibilityIdentifier("help.report")
            } header: {
                Text("Didn't find an answer?")
            } footer: {
                Text("Opens a short form, then an email to the developer. Nothing is sent until you press Send.")
            }
        }
        .labelStyle(.tealIcon)
        .tint(Theme.v)
        .searchable(text: $query, prompt: Text("Search help"))
        .navigationTitle("Help")
        .navigationBarTitleDisplayMode(.inline)
        .softScrollEdges()
        .accessibilityIdentifier("help.screen")
    }

    private func row(_ article: HelpGuideArticle) -> some View {
        NavigationLink { HelpGuideArticleView(article: article, sectionTitle: guide.section(of: article)?.title) } label: {
            Text(article.title)
                .multilineTextAlignment(.leading)
                .padding(.vertical, 2)
        }
        .accessibilityIdentifier("help.article.\(article.id)")
    }
}

/// One article, with a way to report a problem underneath.
struct HelpGuideArticleView: View {
    let article: HelpGuideArticle
    var sectionTitle: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let sectionTitle {
                    Text(sectionTitle.uppercased())
                        .font(.caption.weight(.bold))
                        .tracking(1.2)
                        .foregroundStyle(Theme.v)
                }
                Text(article.title)
                    .font(Theme.display(26))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                HelpGuideBody(text: article.body)
                NavigationLink { ProblemReportForm() } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "exclamationmark.bubble")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Theme.v)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Still stuck?").font(Theme.display(16, weight: .semibold))
                            Text("Report a problem to the developer").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(cornerRadius: 18)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 8)
                .accessibilityIdentifier("help.article.report")
            }
            .padding(20)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(article.title)
        .navigationBarTitleDisplayMode(.inline)
        .softScrollEdges()
        .accessibilityIdentifier("help.articleView")
    }
}

/// An article body as paragraphs and bulleted lists.
struct HelpGuideBody: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(HelpGuideText.blocks(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let paragraph):
                    Text(paragraph)
                        .fixedSize(horizontal: false, vertical: true)
                case .list(let items):
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                    .fill(Theme.v)
                                    .frame(width: 8, height: 3)
                                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 5 }
                                Text(item).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
        }
        .font(.body)
        .foregroundStyle(Color.primary.opacity(0.9))
        .textSelection(.enabled)
    }
}
