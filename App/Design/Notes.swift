import SwiftUI

/// Notes over the tab: a search, the topics as pills, the notes newest first
/// by day. A tap opens a note in its editor; the knob ("Заметка+") starts a
/// new one.
struct NotesScreen: View {
    @Environment(Shell.self) private var shell
    @State private var query = ""
    @State private var topic = 0

    private var model: NotesModel { shell.notes }
    private var topics: [String] { ["Все"] + model.topics }

    private var shown: [NoteItem] {
        let t = topic > 0 && topics.indices.contains(topic) ? topics[topic] : nil
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return model.notes.filter { n in
            (t == nil || n.topic == t)
                && (q.isEmpty || n.title.lowercased().contains(q) || n.summary.lowercased().contains(q)
                    || (n.body?.lowercased().contains(q) ?? false))
        }
    }

    var body: some View {
        Page(title: "Заметки", note: model.notes.isEmpty ? nil : "\(model.notes.count)",
             back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                Placeholder(height: 44)
                Card { ForEach(0..<4, id: \.self) { _ in Placeholder(width: 200).frame(height: 64) } }
            default:
                content
            }
        }
        .task { await model.reload() }
        .onAppear {
            if let t = shell.notesTopic, let i = topics.firstIndex(of: t) { topic = i }
            shell.notesTopic = nil
        }
    }

    @ViewBuilder private var content: some View {
        if model.notes.isEmpty {
            EmptyBlock(text: "Заметок пока нет. Запиши первую: конспект, идею, режим дня.",
                       action: "Заметка") { shell.noteEditor = NoteEditor(note: nil) }
        } else {
            HStack(spacing: Space.s) {
                Image(systemName: "magnifyingglass").foregroundStyle(Palette.ink3)
                TextField("Поиск по заметкам", text: $query)
                    .font(Typo.body).foregroundStyle(Palette.ink)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.ink3)
                            .frame(width: Radius.tap, height: Radius.tap)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Очистить")
                }
            }
            .padding(.horizontal, Space.l)
            .frame(minHeight: 48)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))

            if topics.count > 2 { Pills(items: topics.map(NotesScreen.topicTitle), selected: $topic) }

            if shown.isEmpty {
                EmptyBlock(text: "Ничего не нашлось.")
            } else {
                Card {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, n in
                        Button { shell.noteEditor = NoteEditor(note: n) } label: {
                            NoteRow(note: n, first: i == 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    /// The site's topics in words; others as they are.
    nonisolated static func topicTitle(_ t: String) -> String {
        switch t {
        case "journal": "Дневник"
        case "idea": "Идеи"
        case "leetcode": "LeetCode"
        case "books", "book": "Книги"
        case "goals": "Цели"
        case "work": "Работа"
        case "knowledge": "Знания"
        case "spiritual-growth": "Рост"
        case "media": "Медиа"
        default: t.prefix(1).uppercased() + t.dropFirst()
        }
    }
}

/// A note in the list: the title, a line of it, the day and the topic.
struct NoteRow: View {
    let note: NoteItem
    var first = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(note.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                .lineLimit(2).multilineTextAlignment(.leading)
            if let p = NotesModel.preview(note) {
                Text(p).font(Typo.meta).foregroundStyle(Palette.ink2).lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Text(meta).font(Typo.caption).foregroundStyle(Palette.ink3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Space.m)
        .frame(minHeight: 52)
        .overlay(alignment: .top) {
            if !first { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .contentShape(Rectangle())
    }

    private var meta: String {
        var parts = [Words.dayLabel(note.day)]
        if !note.topic.isEmpty { parts.append(NotesScreen.topicTitle(note.topic)) }
        if note.waiting { parts.append("ждет отправки") }
        return parts.joined(separator: " · ")
    }
}

/// A note open: read as Markdown, written in place. A new note opens in
/// writing.
struct NoteEditorSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let note: NoteItem?

    @State private var title = ""
    @State private var text = ""
    @State private var writing = false
    @State private var loaded = false
    @State private var sure = false
    @FocusState private var focus: Bool

    private var model: NotesModel { shell.notes }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button("Закрыть") { dismiss() }
                    .font(Typo.callout).foregroundStyle(Palette.ink2)
                    .frame(minHeight: 44)
                Spacer()
                if writing {
                    Button("Готово", action: save)
                        .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                        .frame(minHeight: 44)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty
                                  && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } else if note?.waiting == false {
                    Button("Изменить") { withAnimation(.snappy) { writing = true } }
                        .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                        .frame(minHeight: 44)
                }
            }
            .padding(.horizontal, Space.edge).padding(.top, Space.m)

            if writing { editor } else { reader }
        }
        .task {
            if let note {
                title = note.title
                text = model.bodies[note.id] ?? note.body ?? ""
                await model.open(note)
                if !writing { text = model.bodies[note.id] ?? text }
            } else {
                writing = true
                focus = true
            }
            loaded = true
        }
    }

    private var reader: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(title).font(Typo.title).foregroundStyle(Palette.ink)
                if let note {
                    Text([Words.dayLabel(note.day), note.topic.isEmpty ? nil : NotesScreen.topicTitle(note.topic)]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                if !loaded && text.isEmpty {
                    Placeholder(width: 260); Placeholder(width: 220); Placeholder(width: 240)
                } else {
                    MarkdownText(text)
                }
                if let note, !note.waiting {
                    Button(sure ? "Удалить насовсем" : "Удалить") {
                        if sure { model.delete(note); dismiss() } else { withAnimation(.snappy) { sure = true } }
                    }
                    .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.alert)
                    .frame(minHeight: 44)
                    .padding(.top, Space.l)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.edge)
        }
        .onTapGesture(count: 2) { if note?.waiting == false { withAnimation(.snappy) { writing = true } } }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            TextField("Заголовок", text: $title, axis: .vertical)
                .font(Typo.section).foregroundStyle(Palette.ink)
            TextEditor(text: $text)
                .font(Typo.body).foregroundStyle(Palette.ink)
                .scrollContentBackground(.hidden)
                .focused($focus)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Текст. Markdown: # заголовок, - список, **жирный**")
                            .font(Typo.body).foregroundStyle(Palette.ink3)
                            .padding(.top, 8).padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
        }
        .padding(.horizontal, Space.edge).padding(.top, Space.s)
    }

    private func save() {
        model.save(note, title: title, body: text)
        dismiss()
    }
}

/// Markdown by blocks: headings, list items and paragraphs, with inline marks
/// (bold, italic, code, links) inside each.
struct MarkdownText: View {
    let source: String
    init(_ source: String) { self.source = source }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(MarkdownText.blocks(source).enumerated()), id: \.offset) { _, b in
                switch b {
                case let .heading(level, t):
                    inline(t).font(level == 1 ? Typo.section : Typo.bodyStrong).foregroundStyle(Palette.ink)
                        .padding(.top, Space.xs)
                case let .item(mark, t):
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        Text(mark).font(Typo.body).foregroundStyle(Palette.ink2)
                        inline(t).font(Typo.body).foregroundStyle(Palette.ink)
                    }
                case let .quote(t):
                    inline(t).font(Typo.body).foregroundStyle(Palette.ink2)
                        .padding(.leading, Space.m)
                        .overlay(alignment: .leading) { Rectangle().fill(Palette.line).frame(width: 3) }
                case let .code(t):
                    Text(t).font(.system(size: 14, design: .monospaced)).foregroundStyle(Palette.ink)
                        .padding(Space.m)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                case let .text(t):
                    inline(t).font(Typo.body).foregroundStyle(Palette.ink)
                }
            }
        }
        .textSelection(.enabled)
    }

    private func inline(_ s: String) -> Text {
        let a = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
        return Text(a)
    }

    enum Block: Equatable {
        case heading(Int, String), item(String, String), quote(String), code(String), text(String)
    }

    nonisolated static func blocks(_ s: String) -> [Block] {
        var out: [Block] = []
        var para: [String] = []
        var code: [String]?
        func flush() {
            if !para.isEmpty { out.append(.text(para.joined(separator: " "))); para = [] }
        }
        for raw in s.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }
            if line.isEmpty { flush(); continue }
            if let m = line.firstMatch(of: /^(#{1,6})\s+(.*)$/) {
                flush(); out.append(.heading(m.1.count, String(m.2))); continue
            }
            if let m = line.firstMatch(of: /^[-*+]\s+\[( |x|X)\]\s+(.*)$/) {
                flush(); out.append(.item(m.1 == " " ? "☐" : "☑", String(m.2))); continue
            }
            if let m = line.firstMatch(of: /^[-*+]\s+(.*)$/) {
                flush(); out.append(.item("•", String(m.1))); continue
            }
            if let m = line.firstMatch(of: /^(\d+)[.)]\s+(.*)$/) {
                flush(); out.append(.item(String(m.1) + ".", String(m.2))); continue
            }
            if let m = line.firstMatch(of: /^>\s?(.*)$/) {
                flush(); out.append(.quote(String(m.1))); continue
            }
            para.append(line)
        }
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        flush()
        return out
    }
}
