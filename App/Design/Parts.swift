import SwiftUI

// The pieces every screen is made of. Summaries are set as text on the fog;
// a card appears only around a list of things to tap.

/// A screen's head: the title with a quiet note under it, and Ani's avatar
/// on the right, which opens her and nothing else.
struct ScreenHeader: View {
    let title: String
    var note: String?
    var mood: AniMood = .fine
    /// Ani has something to say: a honey dot on her avatar.
    var wants = false
    /// A section over a tab: a back chevron instead of her avatar.
    var back: (() -> Void)?
    var onAvatar: () -> Void = {}

    var body: some View {
        HStack(spacing: Space.m) {
            if let back {
                Button(action: back) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Palette.ink)
                        .frame(width: 44, height: 44)
                        .background(Palette.paper, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Назад")
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(Typo.title).foregroundStyle(Palette.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let note { Text(note).font(Typo.meta).foregroundStyle(Palette.ink2).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if back == nil {
                Button(action: onAvatar) {
                    AniAvatar(size: 44, mood: mood, ring: true)
                        .overlay(alignment: .topTrailing) {
                            if wants {
                                Circle().fill(Palette.honey).frame(width: 13, height: 13)
                                    .overlay(Circle().strokeBorder(Palette.fog, lineWidth: 2.5))
                                    .offset(x: 3, y: -3)
                                    .transition(.scale.combined(with: .opacity))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(wants ? "Ани. Она хочет что-то сказать" : "Ани")
            }
        }
    }
}

/// How Ani looks in a circle: her honey hair over the dress. Her state shows
/// in the ring and the face (sleepy closes the eyes to lines).
enum AniMood {
    case fine, bright, sleepy, asking

    /// Her mood from the night: seven hours and more bright, under six
    /// sleepy, no night known fine.
    nonisolated static func from(sleepMinutes: Int?) -> AniMood {
        guard let m = sleepMinutes else { return .fine }
        if m >= 420 { return .bright }
        if m < 360 { return .sleepy }
        return .fine
    }
}

struct AniAvatar: View {
    var size: CGFloat = 44
    var mood: AniMood = .fine
    var ring = false

    var body: some View {
        ZStack {
            Circle().fill(Palette.dress)
            Circle().fill(Palette.honey).frame(width: size * 0.62).offset(y: -size * 0.06)
            // The face: two eyes, open or shut.
            HStack(spacing: size * 0.13) {
                eye; eye
            }
            .offset(y: size * 0.0)
        }
        .frame(width: size, height: size)
        .padding(ring ? 3 : 0)
        .background {
            if ring {
                Circle().strokeBorder(Palette.honey, lineWidth: mood == .asking ? 2.5 : 1.5)
                    .opacity(mood == .sleepy ? 0.45 : 1)
            }
        }
    }

    @ViewBuilder private var eye: some View {
        if mood == .sleepy {
            Capsule().fill(Palette.dress).frame(width: size * 0.09, height: size * 0.025)
        } else {
            Capsule().fill(Palette.dress).frame(width: size * 0.05, height: size * (mood == .bright ? 0.09 : 0.075))
        }
    }
}

/// A thin line under a number instead of a ring.
struct Progress: View {
    let value: Double
    var tint: Color = Palette.ink
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.line)
                Capsule().fill(tint).frame(width: g.size.width * min(max(value, 0), 1))
                if value > 1 {
                    // Over the goal: the rest of the line goes alert.
                    Capsule().fill(Palette.alert)
                        .frame(width: g.size.width * min(value - 1, 1) / value)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .frame(height: height)
    }
}

/// One number of a ledger: value, a quiet goal or unit, a caption and its line.
struct Figure: View {
    let value: String
    var unit: String?
    let caption: String
    var progress: Double?
    var tint: Color = Palette.ink
    var font: Font = Typo.ledger

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            // One line always: a long number (0,0057635 BTC) shrinks to fit
            // its column instead of wrapping.
            (Text(value).font(font).foregroundStyle(Palette.ink)
                + Text(unit.map { " " + $0 } ?? "").font(Typo.number(15, .medium)).foregroundStyle(Palette.ink3))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(caption).font(Typo.meta).foregroundStyle(Palette.ink2)
            if let progress {
                Progress(value: progress, tint: tint).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The ledger: numbers in two columns, set straight on the fog.
struct Ledger<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        // A narrow gutter between the columns: long numbers get the width.
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible())],
                  alignment: .leading, spacing: Space.l) { content }
    }
}

/// White ground around rows to tap.
struct Card<Content: View>: View {
    var padding: CGFloat = Space.l
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(.horizontal, padding)
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// A row in a card; rows after the first get a hairline above.
struct Row<Trailing: View>: View {
    var leading: String?
    let title: String
    var subtitle: String?
    var dot: Color?
    var first = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: Space.m) {
            if let leading {
                Text(leading).font(Typo.small).foregroundStyle(Palette.ink2).frame(width: 44, alignment: .leading)
            }
            if let dot { Circle().fill(dot).frame(width: 8, height: 8) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Typo.body).foregroundStyle(Palette.ink)
                if let subtitle { Text(subtitle).font(Typo.meta).foregroundStyle(Palette.ink2) }
            }
            Spacer(minLength: Space.s)
            trailing
        }
        .padding(.vertical, Space.m)
        .frame(minHeight: 52)
        .overlay(alignment: .top) {
            if !first { Rectangle().fill(Palette.hairline).frame(height: 1) }
        }
        .contentShape(Rectangle())
    }
}

/// The square "+" at the end of a row: 32 drawn, 44 to hit.
struct PlusButton: View {
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.ink)
                .frame(width: 32, height: 32)
                .overlay(RoundedRectangle(cornerRadius: Radius.plus, style: .continuous)
                    .strokeBorder(Palette.ink, lineWidth: 1.5))
                .frame(width: Radius.tap, height: Radius.tap)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Добавить")
    }
}

/// A row of pills: days on Today, kinds in a section. A swipe sideways moves
/// to the next one.
struct Pills: View {
    let items: [String]
    @Binding var selected: Int

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Space.s) {
                    ForEach(items.indices, id: \.self) { i in
                        Button { withAnimation(.snappy) { selected = i } } label: {
                            Text(items[i])
                                .font(Typo.callout.weight(i == selected ? .semibold : .regular))
                                .foregroundStyle(i == selected ? Palette.onInk : Palette.ink2)
                                .padding(.horizontal, 16)
                                .frame(height: 38)
                                .background(i == selected ? Palette.ink : Palette.paper, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .id(i)
                    }
                }
                .padding(.horizontal, Space.edge)
            }
            .padding(.horizontal, -Space.edge)
            .onChange(of: selected) { _, i in withAnimation { proxy.scrollTo(i, anchor: .center) } }
        }
    }
}

/// A chip of the input sheet: a kind chosen by hand.
struct Chip: View {
    let title: String
    var icon: String?
    var on = false
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).font(.system(size: 12, weight: .semibold)) }
            Text(title).font(Typo.meta.weight(on ? .semibold : .regular))
        }
        .foregroundStyle(on ? Palette.ink : Palette.ink2)
        .padding(.horizontal, 12)
        .frame(height: 34)
        .overlay(Capsule().strokeBorder(on ? Palette.ink : Palette.line, lineWidth: on ? 1.5 : 1))
    }
}

/// The main button of a sheet: full width, ink.
struct InkButton: View {
    let title: String
    var busy = false
    var action: () -> Void = {}
    var body: some View {
        Button(action: action) {
            ZStack {
                if busy { ProgressView().tint(Palette.onInk) } else { Text(title) }
            }
            .font(Typo.bodyStrong)
            .foregroundStyle(Palette.onInk)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Ani's line inside a section: a honey card with one action.
struct AniLine: View {
    let text: String
    var action: String?
    var mood: AniMood = .asking
    var onAction: () -> Void = {}

    var body: some View {
        HStack(alignment: .center, spacing: Space.m) {
            AniAvatar(size: 34, mood: mood)
            Text(text).font(Typo.callout).foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let action {
                Button(action: onAction) {
                    Text(action).font(Typo.meta.weight(.semibold))
                        .foregroundStyle(Palette.onInk)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Palette.ink, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(Space.m)
        .background(Palette.honeySoft, in: RoundedRectangle(cornerRadius: Radius.card - 4, style: .continuous))
    }
}

/// A cue as Ani's line: its action opens the sheet for its kind.
struct AniCueLine: View {
    @Environment(Shell.self) private var shell
    let cue: Cue

    var body: some View {
        AniLine(text: cue.text, action: cue.action) {
            if let kind = cue.kind { shell.open(kind) }
        }
        .contextMenu {
            Button("Скрыть до завтра", systemImage: "eye.slash") {
                withAnimation(.snappy) { shell.dismiss(cue) }
            }
        }
    }
}

/// A block's small heading over the fog, in sentence case.
struct BlockTitle: View {
    let title: String
    var trailing: String?
    /// Makes the trailing text a link.
    var action: (() -> Void)?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
            Spacer()
            if let trailing {
                let text = Text(trailing).font(Typo.meta).foregroundStyle(Palette.ink2)
                if let action {
                    // 44 pt to hit, the line's height kept: the padding is taken back outside.
                    Button(action: action) {
                        text.padding(.vertical, 14).padding(.leading, 16).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, -14).padding(.leading, -16)
                } else {
                    text
                }
            }
        }
        .padding(.top, Space.s)
    }
}

/// A small line chart for a week or a month: no axes, the last point marked.
struct Spark: View {
    let values: [Double]
    var tint: Color = Palette.body
    var bars = false

    var body: some View {
        GeometryReader { g in
            let lo = (values.min() ?? 0), hi = (values.max() ?? 1)
            let span = max(hi - lo, 0.0001)
            let step = values.count > 1 ? g.size.width / CGFloat(values.count - 1) : 0
            let point = { (i: Int) -> CGPoint in
                CGPoint(x: CGFloat(i) * step, y: g.size.height * (1 - CGFloat((values[i] - lo) / span)) * 0.85 + 2)
            }
            if bars {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(values.indices, id: \.self) { i in
                        RoundedRectangle(cornerRadius: 2)
                            .fill(i == values.count - 1 ? tint : tint.opacity(0.35))
                            .frame(height: max(3, g.size.height * CGFloat(values[i] / max(hi, 1))))
                    }
                }
            } else if !values.isEmpty {
                Path { p in
                    p.move(to: point(0))
                    for i in values.indices.dropFirst() { p.addLine(to: point(i)) }
                }
                .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                Circle().fill(tint).frame(width: 7, height: 7).position(point(values.count - 1))
            }
        }
    }
}

/// The day in one strip from 6:00 to 23:00: what was and what is planned,
/// coloured by kind; the hour now is a thin ink mark.
struct DayRibbon: View {
    struct Span: Identifiable {
        let id = UUID()
        let from: Double, to: Double
        let tint: Color
    }
    let spans: [Span]
    var now: Double = 15
    var start = 6.0, end = 23.0

    var body: some View {
        VStack(spacing: 6) {
            GeometryReader { g in
                let x = { (h: Double) in g.size.width * CGFloat((h - start) / (end - start)) }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6).fill(Palette.line)
                    // The past is shaded deeper than the future.
                    RoundedRectangle(cornerRadius: 6).fill(Palette.ink3.opacity(0.45))
                        .frame(width: x(now))
                    ForEach(spans) { s in
                        Rectangle().fill(s.tint).frame(width: max(3, x(s.to) - x(s.from))).offset(x: x(s.from))
                    }
                    Capsule().fill(Palette.ink).frame(width: 2, height: 28).offset(x: x(now) - 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
            .frame(height: 22)
            GeometryReader { g in
                let x = { (h: Double) in g.size.width * CGFloat((h - start) / (end - start)) }
                ZStack(alignment: .topLeading) {
                    Text("6:00").position(x: 14, y: 6)
                    Text("12:00").position(x: x(12), y: 6)
                    Text("18:00").position(x: x(18), y: 6)
                    Text("23:00").position(x: g.size.width - 16, y: 6)
                }
            }
            .frame(height: 12)
            .font(Typo.caption)
            .foregroundStyle(Palette.ink3)
        }
    }
}

// MARK: States

/// No data yet: a sentence and the one action that fills it.
struct EmptyBlock: View {
    let text: String
    var action: String?
    var onAction: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(text).font(Typo.callout).foregroundStyle(Palette.ink2)
            if let action {
                Button(action: onAction) {
                    Label(action, systemImage: "plus").font(Typo.callout.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 16).frame(height: 44)
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Loading: the shapes of what comes, breathing.
struct Placeholder: View {
    var width: CGFloat? = nil
    var height: CGFloat = 14
    @State private var on = false
    var body: some View {
        RoundedRectangle(cornerRadius: height / 2.5)
            .fill(Palette.line)
            .frame(width: width, height: height)
            .opacity(on ? 0.45 : 1)
            .animation(.easeInOut(duration: 0.9).repeatForever(), value: on)
            .onAppear { on = true }
    }
}

/// The network is down: one line under the header; what is on screen stays,
/// and what is written waits in the queue.
struct OfflineStrip: View {
    var queued = 0
    var onRetry: () -> Void = {}
    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "wifi.slash").font(.system(size: 13, weight: .semibold))
            Text(queued > 0 ? "Нет сети · \(Self.waiting(queued))" : "Нет сети · показано прежнее")
                .font(Typo.meta)
            Spacer()
            Button("Повторить", action: onRetry).font(Typo.meta.weight(.semibold))
        }
        .foregroundStyle(Palette.ink)
        .padding(.horizontal, 14).frame(height: 40)
        .background(Palette.paper, in: Capsule())
        .overlay(Capsule().strokeBorder(Palette.line))
    }

    /// "1 запись ждет", "2 записи ждут", "5 записей ждут".
    static func waiting(_ n: Int) -> String {
        Words.plural(n, "запись ждет", "записи ждут", "записей ждут")
    }
}

/// The server refused a write: one line in the OfflineStrip's place, in the
/// alert tint, until the next write goes through or it is tapped away.
struct RefusedStrip: View {
    let reason: String
    var onDismiss: () -> Void = {}
    var body: some View {
        Button(action: onDismiss) {
            HStack(spacing: Space.s) {
                Image(systemName: "exclamationmark.circle").font(.system(size: 13, weight: .semibold))
                Text("Не записалось: " + reason).font(Typo.meta).lineLimit(2)
                Spacer()
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(Palette.alert)
            .padding(.horizontal, 14).frame(minHeight: 40)
            .background(Palette.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.alert.opacity(0.5)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Скрыть")
    }
}

/// The return key in a field that wraps (`axis: .vertical`): such a field
/// takes return as a new line and never calls `onSubmit`. A return at the
/// end of the text means "send"; a line break elsewhere (pasted text)
/// becomes a space.
enum ReturnKey {
    static func read(_ text: String) -> (text: String, send: Bool) {
        guard text.contains(where: \.isNewline) else { return (text, false) }
        let send = text.last?.isNewline == true
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        return (send ? flat.trimmingCharacters(in: .whitespaces) : flat, send)
    }
}
