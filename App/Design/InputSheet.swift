import SwiftUI

/// How the input sheet stands: empty, parsing, what will be written, not
/// understood, written. -sheet opens it in one of them (with -demo 1, as the
/// design draws it).
enum SheetMode: String, Identifiable {
    case empty, parsing, parsed, error, saved
    var id: String { rawValue }
}

/// One line and a microphone for everything. "Сам пойму" by default: the
/// phrase is parsed and what will be written is shown before saving; one
/// phrase can give two records, confirmed by one button. The phrase, the
/// rows and the writes are the model's (`SheetModel`).
struct InputSheet: View {
    @Environment(Shell.self) private var shell
    @Bindable var model: SheetModel
    @State private var dictation = Dictation()
    /// The food row whose grams are being changed.
    @State private var editing: Proposal.ID?
    @FocusState private var focus: Bool
    @State private var scanning = false

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            field
            chips
            if model.kind == .food { meals }
            switch model.mode {
            case .empty: hints
            case .parsing: parsing
            case .parsed: parsed
            case .error: failure
            case .saved: saved
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.edge)
        .padding(.top, Space.block)
        .onAppear { if model.mode == .empty { focus = true } }
        .onDisappear {
            dictation.stop()
            model.stop()
        }
        .onChange(of: dictation.text) { _, heard in
            if !heard.isEmpty { model.text = heard }
        }
        .sheet(isPresented: $scanning) {
            ScannerSheet { code in
                scanning = false
                Task { await model.scan(code: code) }
            }
        }
    }

    private func submit() {
        focus = false
        model.start()
    }

    private var field: some View {
        HStack(spacing: Space.s) {
            TextField(placeholder, text: $model.text, axis: .vertical)
                .font(.system(size: 18))
                .foregroundStyle(Palette.ink)
                .lineLimit(1...3)
                .focused($focus)
                .submitLabel(.done)
                .onSubmit { if !model.text.isEmpty { submit() } }
                .onChange(of: model.text) { _, typed in
                    let r = ReturnKey.read(typed)
                    guard r.text != typed || r.send else { return }
                    model.text = r.text
                    if r.send && !r.text.isEmpty { submit() }
                }
            if model.kind == .food {
                Button { focus = false; scanning = true } label: {
                    Image(systemName: "barcode.viewfinder")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44)
                        .background(Palette.paper, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Сканер штрихкода")
            }
            Button { mic() } label: {
                Image(systemName: dictation.listening ? "waveform" : "mic.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .symbolEffect(.variableColor.iterative, isActive: dictation.listening)
                    .foregroundStyle(Palette.onInk)
                    .frame(width: 44, height: 44)
                    .background(Palette.ink, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(dictation.listening ? "Хватит слушать" : "Сказать голосом")
        }
        .padding(.leading, Space.l).padding(.trailing, 6).padding(.vertical, 6)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }

    /// The microphone: listens until tapped again; what it hears goes into
    /// the field, and the phrase is parsed when it stops.
    private func mic() {
        if dictation.listening {
            Task {
                // The last words come after the microphone stops.
                let heard = await dictation.finish()
                if !heard.isEmpty { model.text = heard }
                if !model.text.isEmpty { submit() }
            }
            return
        }
        focus = false
        Task {
            do { try await dictation.start() } catch { withAnimation(.snappy) { model.micFailed(error) } }
        }
    }

    private var placeholder: String {
        switch model.kind {
        case .auto: "Что записать?"
        case .food: "Что в тарелке? «творог 200 г»"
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
                Button { withAnimation(.snappy) { model.choose(k) } } label: {
                    Chip(title: k.title, icon: k == .auto ? "sparkles" : nil, on: k == model.kind)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Any of the four meals, not only the one the clock proposes.
    private var meals: some View {
        FlowRow(spacing: Space.s) {
            ForEach(FoodModel.order, id: \.key) { m in
                Button { withAnimation(.snappy) { model.choose(meal: m.key) } } label: {
                    Chip(title: m.title, on: m.key == model.meal.key)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(m.key == model.meal.key ? .isSelected : [])
            }
        }
    }

    private var hints: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Например").font(Typo.meta).foregroundStyle(Palette.ink2)
            ForEach(["кофе с сырником 2400", "присед 80 на 8", "талия 84", "позвонить в банк завтра в 10"], id: \.self) { h in
                Button { model.text = h; submit() } label: {
                    Text(h).font(Typo.callout).foregroundStyle(Palette.ink)
                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// The parse is running: three rows to come.
    private var parsing: some View {
        VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: Space.m) {
                    Circle().fill(Palette.line).frame(width: 10, height: 10)
                    VStack(alignment: .leading, spacing: 6) {
                        Placeholder(width: [190, 150, 170][i], height: 14)
                        Placeholder(width: [110, 90, 120][i], height: 10)
                    }
                    Spacer()
                    Placeholder(width: 64, height: 14)
                }
                .padding(.vertical, Space.m)
            }
        }
        .accessibilityLabel("Разбираю фразу")
    }

    /// What will be written, before writing.
    @ViewBuilder private var parsed: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.rows.enumerated()), id: \.element.id) { i, row in
                parsedRow(row, first: i == 0)
            }
        }
        Text(model.problem?.hint ?? "Коснись строки, чтобы поправить счет, категорию или граммы.")
            .font(Typo.meta).foregroundStyle(model.problem == nil ? Palette.ink2 : Palette.alert)
        InkButton(title: model.saveTitle, busy: model.saving) {
            Task { await model.save() }
        }
    }

    private func parsedRow(_ row: Proposal, first: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.m) {
                switch row.kind {
                case .spend:
                    Menu { moneyMenu(row) } label: { rowFace(row) }
                        .buttonStyle(.plain)
                case .food:
                    Button { withAnimation(.snappy) { editing = editing == row.id ? nil : row.id } } label: { rowFace(row) }
                        .buttonStyle(.plain)
                default:
                    rowFace(row)
                }
                Button { withAnimation(.snappy) { model.toggle(row.id) } } label: {
                    Image(systemName: row.on ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22)).foregroundStyle(row.on ? row.tint : Palette.ink3)
                        .hitArea()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(row.on ? "Не записывать" : "Записать")
            }
            .padding(.vertical, Space.m)
            if editing == row.id, let grams = row.grams { gramsStepper(row, grams) }
        }
        .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.hairline).frame(height: 1) } }
    }

    private func rowFace(_ row: Proposal) -> some View {
        HStack(spacing: Space.m) {
            Circle().fill(row.tint).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).font(Typo.body).foregroundStyle(Palette.ink)
                Text(row.sub).font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            Spacer()
            Text(row.value).font(Typo.row).foregroundStyle(Palette.ink)
        }
        .contentShape(Rectangle())
    }

    /// The account and the category of a money row.
    @ViewBuilder private func moneyMenu(_ row: Proposal) -> some View {
        Section("Счет") {
            ForEach(model.accounts(for: row.id)) { a in
                Button { model.setAccount(a.id, for: row.id) } label: {
                    if a.id == row.accountId { Label(a.name, systemImage: "checkmark") } else { Text(a.name) }
                }
            }
        }
        Section("Категория") {
            ForEach(model.categories(for: row.id)) { c in
                Button { model.setCategory(c.id, for: row.id) } label: {
                    if c.id == row.categoryId { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
        }
    }

    /// The grams of a food row, by 10.
    private func gramsStepper(_ row: Proposal, _ grams: Double) -> some View {
        HStack(spacing: Space.m) {
            Text("Граммы").font(Typo.meta).foregroundStyle(Palette.ink2)
            Spacer()
            stepButton("minus", "Меньше на 10 г") { model.setGrams(max(10, grams - 10), for: row.id) }
            Text("\(Num.trim(grams)) г").font(Typo.row).foregroundStyle(Palette.ink).frame(minWidth: 64)
            stepButton("plus", "Больше на 10 г") { model.setGrams(grams + 10, for: row.id) }
        }
        .padding(.bottom, Space.m)
    }

    private func stepButton(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundStyle(Palette.ink)
                .frame(width: 44, height: 44)
                .background(Palette.fog, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// The phrase was not understood: say what is missing and offer the kind.
    @ViewBuilder private var failure: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: "questionmark.circle.fill").font(.system(size: 22)).foregroundStyle(Palette.alert)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.problem?.title ?? "").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Text(model.problem?.hint ?? "")
                    .font(Typo.callout).foregroundStyle(Palette.ink2)
            }
        }
        if !model.suggest.isEmpty {
            HStack(spacing: Space.s) {
                ForEach(model.suggest) { k in
                    Button { withAnimation(.snappy) { model.choose(k) } } label: { pill(k.title) }
                        .buttonStyle(.plain)
                }
                // Notes are written on the site for now: the pill only says so.
                pill("Заметка")
            }
        }
        Text("Сохранить как заметку можно всегда: разберешь потом на сайте.").font(Typo.meta).foregroundStyle(Palette.ink2)
    }

    private func pill(_ title: String) -> some View {
        Text(title).font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
            .padding(.horizontal, 16).frame(height: 44)
            .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
    }

    @ViewBuilder private var saved: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 28)).foregroundStyle(Palette.ink)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.saved?.title ?? "").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Text(model.saved?.sub ?? "").font(Typo.meta).foregroundStyle(Palette.ink2)
            }
            Spacer()
            if model.canUndo {
                Button { Task { await model.undo() } } label: {
                    Text("Отменить").hitArea()
                }
                .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
            }
        }
        .padding(Space.l)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

extension View {
    /// Taps land within a 44 × 44 pt square around a smaller mark, while the
    /// mark keeps its own size in the layout (the padding is given back).
    func hitArea(_ side: CGFloat = Radius.tap) -> some View {
        modifier(HitArea(side: side))
    }
}

private struct HitArea: ViewModifier {
    let side: CGFloat
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        let dx = max(0, (side - size.width) / 2), dy = max(0, (side - size.height) / 2)
        content
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
            .padding(.horizontal, dx).padding(.vertical, dy)
            .contentShape(Rectangle())
            .padding(.horizontal, -dx).padding(.vertical, -dy)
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
