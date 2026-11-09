import SwiftUI

/// The workout in the moment: readiness on top, the exercise at hand big, its
/// sets as rows; "as last time" logs the next set in one tap, and the rest
/// timer starts by itself after each set.
struct WorkoutScreen: View {
    @Environment(Shell.self) private var shell
    @State private var exercises = Sample.session
    @State private var rest = 74
    @State private var current = 0

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(spacing: Space.m) {
                    Button { withAnimation(.snappy) { shell.workout = false } } label: {
                        Image(systemName: "chevron.down").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(width: Radius.tap, height: Radius.tap)
                            .background(Palette.paper, in: Circle())
                    }
                    .buttonStyle(.plain)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Ноги").font(Typo.title).foregroundStyle(Palette.ink)
                        Text("18:34 · 23 мин").font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                    Spacer()
                    Text("Закончить").font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                        .padding(.horizontal, 14).frame(height: 40)
                        .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1.5))
                }

                readiness

                if rest > 0 { restBar }

                ForEach(exercises.indices, id: \.self) { i in
                    exercise(i)
                }
            }
            .padding(.horizontal, Space.edge)
            .padding(.top, Space.s)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
        .background(Palette.fog)
    }

    private var readiness: some View {
        HStack(alignment: .center, spacing: Space.m) {
            Text("72").font(Typo.number(34)).foregroundStyle(Palette.ink)
            VStack(alignment: .leading, spacing: 4) {
                Text("Готовность: можно по плану").font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                Text("сон 7 ч 12 · пульс 58, обычный").font(Typo.meta).foregroundStyle(Palette.ink2)
                Progress(value: 0.72, tint: Palette.body)
            }
        }
    }

    /// The rest counts down by itself; a tap skips it.
    private var restBar: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "timer").font(.system(size: 18, weight: .semibold))
            Text("Отдых").font(Typo.callout)
            Text(String(format: "%d:%02d", rest / 60, rest % 60)).font(Typo.number(22))
            Spacer()
            Text("из 2:00").font(Typo.meta).foregroundStyle(Palette.onInk.opacity(0.7))
            Button("Пропустить") { withAnimation { rest = 0 } }.font(Typo.meta.weight(.semibold))
        }
        .foregroundStyle(Palette.onInk)
        .padding(.horizontal, Space.l).frame(height: 56)
        .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            GeometryReader { g in
                Capsule().fill(Palette.body).frame(width: g.size.width * CGFloat(rest) / 120, height: 3)
                    .frame(maxHeight: .infinity, alignment: .bottom)
            }
            .padding(.horizontal, Space.l).padding(.bottom, 6)
        }
    }

    private func exercise(_ i: Int) -> some View {
        let e = exercises[i]
        let next = e.sets.firstIndex { !$0.2 }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(e.title).font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                Spacer()
                Text("\(e.sets.filter(\.2).count)/\(e.sets.count)").font(Typo.small).foregroundStyle(Palette.ink2)
            }
            .padding(.top, Space.m)
            Text(e.last).font(Typo.meta).foregroundStyle(Palette.ink2).padding(.bottom, Space.s)

            ForEach(e.sets.indices, id: \.self) { s in
                let set = e.sets[s]
                HStack(spacing: Space.m) {
                    Text("\(s + 1)").font(Typo.small).foregroundStyle(Palette.ink3).frame(width: 18)
                    Text("\(Num.int(Int(set.0))) кг").font(Typo.row).frame(width: 70, alignment: .leading)
                    Text("× \(set.1)").font(Typo.row)
                    Spacer()
                    if set.2 {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(Palette.body)
                    } else if s == next {
                        Image(systemName: "circle").font(.system(size: 24)).foregroundStyle(Palette.ink3)
                    }
                }
                .foregroundStyle(set.2 ? Palette.ink2 : Palette.ink)
                .frame(height: 44)
                .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
            }

            if let next, i == current {
                HStack(spacing: Space.s) {
                    Button {
                        withAnimation(.snappy) { exercises[i].sets[next].2 = true; rest = 120 }
                    } label: {
                        Text("Сделал как прошлый · \(Num.int(Int(e.sets[next].0))) × \(e.sets[next].1)")
                            .font(Typo.callout.weight(.semibold))
                            .foregroundStyle(Palette.onInk)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Palette.ink, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Text("Иначе").font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                        .frame(width: 84, height: 54)
                        .overlay(RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                            .strokeBorder(Palette.ink, lineWidth: 1.5))
                }
                .padding(.vertical, Space.m)
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.xs)
        .background(Palette.paper, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .opacity(i == current || next == nil ? 1 : 0.75)
    }
}
