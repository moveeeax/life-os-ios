import SwiftUI

/// How the input sheet opens (for the design: each of its states).
enum SheetMode: String, Identifiable {
    case empty, parsed, error, saved
    var id: String { rawValue }
}

/// One line and a microphone for everything. "Сам пойму" by default: the
/// phrase is parsed and what will be written is shown before saving; one
/// phrase can give two records, confirmed by one button.
struct InputSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    @State var mode: SheetMode
    @State var kind: Kind
    @State private var text = ""
    @State private var listening = false
    @FocusState private var focus: Bool

    init(mode: SheetMode, kind: Kind) {
        _mode = State(initialValue: mode)
        _kind = State(initialValue: kind)
        let start: String = switch mode {
        case .empty: ""
        case .parsed, .saved: "кофе с сырником 2400"
        case .error: "вчера 3 подхода по"
        }
        _text = State(initialValue: start)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            field
            chips
            switch mode {
            case .empty: hints
            case .parsed: parsed
            case .error: failure
            case .saved: saved
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.edge)
        .padding(.top, Space.block)
        .onAppear { if mode == .empty { focus = true } }
    }

    private var field: some View {
        HStack(spacing: Space.s) {
            TextField(placeholder, text: $text, axis: .vertical)
                .font(.system(size: 18))
                .foregroundStyle(Palette.ink)
                .lineLimit(1...3)
                .focused($focus)
                .submitLabel(.done)
                .onSubmit { if !text.isEmpty { withAnimation(.snappy) { mode = .parsed } } }
            Button { withAnimation { listening.toggle() } } label: {
                Image(systemName: listening ? "waveform" : "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: listening)
                    .foregroundStyle(Palette.onInk)
                    .frame(width: 44, height: 44)
                    .background(Palette.ink, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Сказать голосом")
        }
        .padding(.leading, Space.l).padding(.trailing, 6).padding(.vertical, 6)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }

    private var placeholder: String {
        switch kind {
        case .auto: "Что записать?"
        case .food: "Что съел? «творог 200 г»"
        case .spend: "Сколько и на что? «такси 1600»"
        case .set: "«присед 80 на 8»"
        case .task: "Что сделать и когда?"
        case .water: "Сколько выпил? «стакан»"
        case .measure: "«талия 84»"
        }
    }

    private var chips: some View {
        FlowRow(spacing: Space.s) {
            ForEach(Kind.allCases) { k in
                Button { withAnimation(.snappy) { kind = k } } label: {
                    Chip(title: k.title, icon: k == .auto ? "sparkles" : nil, on: k == kind)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Например").font(Typo.meta).foregroundStyle(Palette.ink2)
            ForEach(["кофе с сырником 2400", "присед 80 на 8", "талия 84", "позвонить в банк завтра в 10"], id: \.self) { h in
                Button { text = h; withAnimation(.snappy) { mode = .parsed } } label: {
                    Text(h).font(Typo.callout).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// What will be written, before writing.
    @ViewBuilder private var parsed: some View {
        VStack(spacing: 0) {
            parsedRow(Palette.money, "Трата · Кафе · Kaspi", "сегодня, 13:20", "2 400 ₸", first: true)
            parsedRow(Palette.food, "Перекус · капучино, сырник", "≈ 22 г белка", "≈ 420 ккал")
        }
        Text("Коснись строки, чтобы поправить счет, категорию или граммы.").font(Typo.meta).foregroundStyle(Palette.ink2)
        InkButton(title: "Записать обе") { withAnimation(.snappy) { mode = .saved } }
    }

    private func parsedRow(_ tint: Color, _ title: String, _ sub: String, _ value: String, first: Bool = false) -> some View {
        HStack(spacing: Space.m) {
            Circle().fill(tint).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.body).foregroundStyle(Palette.ink)
                Text(sub).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            Spacer()
            Text(value).font(Typo.row).foregroundStyle(Palette.ink)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(tint)
        }
        .padding(.vertical, Space.m)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.hairline).frame(height: 1) } }
    }

    /// The phrase was not understood: say what is missing and offer the kind.
    @ViewBuilder private var failure: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: "questionmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.alert)
            VStack(alignment: .leading, spacing: 4) {
                Text("Не понял, что записать").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Text("Похоже на подходы, но нет упражнения и веса. Допиши «присед 80 на 8» или выбери тип выше.")
                    .font(Typo.callout).foregroundStyle(Palette.ink2)
            }
        }
        HStack(spacing: Space.s) {
            ForEach(["Подход", "Задача", "Заметка"], id: \.self) { s in
                Text(s).font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16).frame(height: 44)
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
            }
        }
        Text("Сохранить как заметку можно всегда: разберешь потом на сайте.").font(Typo.meta).foregroundStyle(Palette.ink2)
    }

    @ViewBuilder private var saved: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 28)).foregroundStyle(Palette.ink)
            VStack(alignment: .leading, spacing: 2) {
                Text("Записано: 2 записи").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Text("Кафе 2\u{202F}400 ₸ · еда 1\u{202F}660 ккал").font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            Spacer()
            Button("Отменить") {}.font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
        }
        .padding(Space.l)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// Chips that wrap to the next line.
struct FlowRow: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.w).max() ?? 0,
                      height: rows.map(\.h).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: .unspecified)
                x += s.width + spacing
            }
            y += row.h + spacing
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> [(items: [Int], w: CGFloat, h: CGFloat)] {
        var rows: [(items: [Int], w: CGFloat, h: CGFloat)] = [([], 0, 0)]
        for i in subviews.indices {
            let s = subviews[i].sizeThatFits(.unspecified)
            let add = rows[rows.count - 1].items.isEmpty ? s.width : rows[rows.count - 1].w + spacing + s.width
            if add > width && !rows[rows.count - 1].items.isEmpty {
                rows.append(([i], s.width, s.height))
            } else {
                rows[rows.count - 1].items.append(i)
                rows[rows.count - 1].w = add
                rows[rows.count - 1].h = max(rows[rows.count - 1].h, s.height)
            }
        }
        return rows
    }
}
