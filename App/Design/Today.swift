import SwiftUI

/// A tab's page: the header, an optional row of pills, then the content, with
/// room at the bottom for the bar.
struct Page<Content: View>: View {
    @Environment(Shell.self) private var shell
    let title: String
    var note: String?
    var mood: AniMood = .fine
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                ScreenHeader(title: title, note: note, mood: mood) { shell.menu = true }
                if shell.load == .offline { OfflineStrip(queued: 2) }
                content
            }
            .padding(.horizontal, Space.edge)
            .padding(.top, Space.s)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .background(Palette.fog)
    }
}

struct TodayScreen: View {
    @Environment(Shell.self) private var shell
    @State private var day = 1

    var body: some View {
        Page(title: "Сегодня", note: "−2°, ясно", mood: .bright) {
            Pills(items: ["Вчера", "Пн, 9 нояб.", "Завтра", "Неделя"], selected: $day)
                .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                    withAnimation(.snappy) {
                        day = min(3, max(0, day + (v.translation.width < 0 ? 1 : -1)))
                    }
                })

            switch shell.load {
            case .loading: loading
            case .empty: empty
            case .ready, .offline: ready
            }
        }
    }

    // MARK: Ready

    @ViewBuilder private var ready: some View {
        Ledger {
            Figure(value: Num.int(1240), unit: "/ 2 000", caption: "ккал", progress: 0.62, tint: Palette.food)
            Figure(value: "58", unit: "/ 120 г", caption: "белок", progress: 0.48, tint: Palette.food)
            Figure(value: Num.int(8400), unit: "₸", caption: "потрачено сегодня", progress: 0.3, tint: Palette.money)
            Figure(value: "7 ч 12", caption: "сон · пульс 58", progress: 0.9, tint: Palette.body)
        }

        DayRibbon(spans: [
            .init(from: 7.5, to: 8.5, tint: Palette.body),
            .init(from: 8.6, to: 8.9, tint: Palette.food),
            .init(from: 10, to: 12.5, tint: Palette.ink),
            .init(from: 13.2, to: 13.6, tint: Palette.food),
            .init(from: 15, to: 15.75, tint: Palette.honey),
            .init(from: 18.5, to: 19.7, tint: Palette.body),
        ], now: 14.3)
        .padding(.top, Space.xs)

        if shell.aniWants {
            AniLine(text: "Через 40 минут созвон. Пообедаем до него?", action: "Обед") { shell.open(.food) }
        }

        BlockTitle(title: "Дальше", trailing: "все задачи")
        Card {
            ForEach(Array(Sample.next.enumerated()), id: \.element.id) { i, n in
                Row(leading: n.time, title: n.title, first: i == 0) {
                    if n.ani {
                        Circle().fill(Palette.honey).frame(width: 8, height: 8)
                    } else {
                        Text(n.kind).font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                }
            }
        }

        BlockTitle(title: "Привычки", trailing: "2 из 4")
        habits

        BlockTitle(title: "Еще")
        HStack(spacing: Space.s) {
            ForEach(["Цели", "Поездки", "Заметки"], id: \.self) { s in
                Text(s).font(Typo.callout).foregroundStyle(Palette.ink)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(Palette.paper, in: Capsule())
            }
        }
    }

    /// One tap marks a habit; a counted one (water) adds one.
    private var habits: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible())], spacing: Space.s) {
            ForEach(Sample.habits) { h in
                HStack(spacing: Space.s) {
                    Image(systemName: h.done ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 22))
                        .foregroundStyle(h.done ? Palette.ink : Palette.ink3)
                    Text(h.title).font(Typo.callout).foregroundStyle(h.done ? Palette.ink2 : Palette.ink)
                        .strikethrough(h.done, color: Palette.ink3)
                    Spacer(minLength: 0)
                    if let c = h.count { Text(c).font(Typo.small).foregroundStyle(Palette.ink2) }
                }
                .padding(.horizontal, 14).frame(height: 52)
                .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
            }
        }
    }

    // MARK: Empty and loading

    @ViewBuilder private var empty: some View {
        Ledger {
            Figure(value: "0", unit: "/ 2 000", caption: "ккал", progress: 0, tint: Palette.food)
            Figure(value: "0", unit: "₸", caption: "потрачено сегодня", progress: 0, tint: Palette.money)
        }
        AniLine(text: "Утро чистое. Начнем с завтрака или с воды?", action: "Записать", mood: .bright) { shell.open(.auto) }
        BlockTitle(title: "Дальше")
        EmptyBlock(text: "На сегодня ничего не запланировано. Задачи и встречи с сайта появятся здесь.",
                   action: "Задача") { shell.open(.task) }
    }

    @ViewBuilder private var loading: some View {
        Ledger {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    Placeholder(width: 110, height: 26); Placeholder(width: 70, height: 11); Placeholder(height: 3)
                }
            }
        }
        Placeholder(height: 22)
        Card {
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: Space.m) { Placeholder(width: 40); Placeholder(width: 160); Spacer() }
                    .frame(height: 52)
            }
        }
    }
}
