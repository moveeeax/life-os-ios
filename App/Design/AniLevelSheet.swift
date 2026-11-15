import SwiftUI

/// Ani's level as a pill on her screen: the level, her state and the four
/// scales as thin lines, the lowest first. A tap opens the sheet.
struct AniLevelPill: View {
    @Environment(Shell.self) private var shell
    let wire: AniLevelWire
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Circle().fill(Palette.honey).frame(width: 8, height: 8)
                    Text("\(wire.level) уровень").font(Typo.meta.weight(.semibold))
                    Text("· " + Words.aniState(shell.today.day.sleepMinutes))
                        .font(Typo.meta).foregroundStyle(Palette.ink2).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Palette.ink3)
                }
                HStack(spacing: 5) {
                    ForEach(shell.aniLevel.ordered) { s in
                        Progress(value: AniLevelModel.progress(s), tint: AniLevelSheet.tint(s.id), height: 4)
                    }
                }
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(minHeight: Radius.tap)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Уровень Ани \(wire.level)")
        .accessibilityHint("Показать шкалы")
    }
}

/// The scales behind the level: what holds it, how far each is from its next
/// level and what each earned this week.
struct AniLevelSheet: View {
    @Environment(Shell.self) private var shell

    private var model: AniLevelModel { shell.aniLevel }

    /// The scales' colors are their sections'; honey stays hers.
    static func tint(_ id: String) -> Color {
        switch id {
        case "body": Palette.body
        case "food": Palette.food
        case "money": Palette.money
        default: Palette.ink
        }
    }

    var body: some View {
        ScrollView {
            if let wire = model.wire {
                VStack(alignment: .leading, spacing: Space.l) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(wire.level) уровень").font(Typo.section)
                        Text("равен самой слабой шкале").font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                    if let weakest = model.ordered.first {
                        HStack(spacing: Space.m) {
                            Image(systemName: "lock.open").font(.system(size: 20)).foregroundStyle(Palette.honey)
                            Text("\(AniLevelModel.title(weakest.id)) держит уровень: до \(weakest.level + 1) уровня "
                                 + AniLevelModel.lacks(weakest) + ".")
                                .font(Typo.callout).foregroundStyle(Palette.ink)
                        }
                        .padding(Space.l)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Palette.honeySoft, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    }
                    BlockTitle(title: "Шкалы", trailing: "слабая первой")
                    Card {
                        ForEach(Array(model.ordered.enumerated()), id: \.element.id) { i, s in
                            scale(s, holding: wire.weakest == s.id, first: i == 0)
                        }
                    }
                    Text("Очки идут за попадание в твои цели, а не за количество записей. Ничего не отнимается.")
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                .padding(Space.edge)
            }
        }
        .background(Palette.paper)
    }

    private func scale(_ s: AniLevelWire.Scale, holding: Bool, first: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(AniLevelModel.title(s.id)).font(Typo.bodyStrong)
                if holding {
                    Text("держит уровень").font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.dress)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Palette.honey, in: Capsule())
                }
                Spacer()
                Text("ур. \(s.level)").font(Typo.number(20, .semibold)).foregroundStyle(Palette.ink)
            }
            Progress(value: AniLevelModel.progress(s), tint: Self.tint(s.id), height: 6)
            HStack {
                Text(s.debt ? "копится вдвое медленнее: что-то висит" : AniLevelModel.lacks(s))
                    .font(Typo.meta).foregroundStyle(s.debt ? Palette.alert : Palette.ink2)
                Spacer()
                Text("+\(s.week) за неделю").font(Typo.small).foregroundStyle(Palette.ink2)
            }
        }
        .padding(.vertical, Space.m)
        .overlay(alignment: .top) { if !first { Palette.hairline.frame(height: 1) } }
        .accessibilityElement(children: .combine)
    }
}
