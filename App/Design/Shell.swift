import SwiftUI

/// The four tabs; tasks, goals, trips, notes and habits open from Today and
/// from the avatar's menu instead of a fifth "More".
enum Tab: String, CaseIterable, Identifiable {
    case today, food, body, money
    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Сегодня"
        case .food: "Еда"
        case .body: "Тело"
        case .money: "Деньги"
        }
    }

    var icon: String {
        switch self {
        case .today: "sun.horizon"
        case .food: "fork.knife"
        case .body: "figure.strengthtraining.traditional"
        case .money: "tengesign"
        }
    }
}

/// What a screen shows besides its data.
enum Load: String { case ready, empty, loading, offline }

/// The kinds of a record the sheet and the fan know.
enum Kind: String, CaseIterable, Identifiable {
    case auto, food, spend, set, task, water, measure
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: "Сам пойму"
        case .food: "Еда"
        case .spend: "Трата"
        case .set: "Подход"
        case .task: "Задача"
        case .water: "Вода"
        case .measure: "Замер"
        }
    }

    var icon: String {
        switch self {
        case .auto: "sparkles"
        case .food: "fork.knife"
        case .spend: "tengesign"
        case .set: "dumbbell"
        case .task: "checkmark.circle"
        case .water: "drop"
        case .measure: "ruler"
        }
    }

    var tint: Color {
        switch self {
        case .food, .water: Palette.food
        case .spend: Palette.money
        case .set, .measure: Palette.body
        case .auto, .task: Palette.ink
        }
    }
}

/// The app's frame: who is shown, what the knob is, what lies over it.
///
/// `load` and `signedIn` come from the requests: the session is checked at
/// start, and each screen's model says whether it has data. Launch arguments
/// override any of it for debugging and for tools/shots.sh (-tab food -sheet
/// parsed -load empty ...); -demo 1 shows the design's example day with no
/// network at all.
@MainActor
@Observable
final class Shell {
    var tab: Tab
    /// The -load launch argument: the state every screen shows.
    let forcedLoad: Load?
    var signedIn: Bool
    /// The input sheet and what it opened with.
    var sheet: SheetMode?
    var sheetKind: Kind = .auto
    /// The sheet's phrase, rows and writes while it is open.
    private(set) var input: SheetModel?
    /// The fan of kinds over the knob (on a long press).
    var fan: Bool
    /// The menu of the other sections (from the avatar).
    var menu: Bool
    /// Ani on the whole screen.
    var ani: Bool
    /// The talk with her: one for the session, so a turn and its proposals
    /// outlive her screen being closed.
    private(set) var chat = Chat()
    /// What her screen asked to open in the input sheet once it is down.
    var afterAni: Kind?
    /// The -wants launch argument: the knob is Ani's (1) or not (0)
    /// whatever the cues say.
    let forcedWants: Bool?
    /// What Ani has to say now (AniCues), without the ones swiped away today.
    private(set) var cues: [Cue] = []
    /// Today's snapshot as last seen with the pills on today.
    @ObservationIgnored private var lastToday: TodayModel.Snapshot?
    var workout: Bool
    var hour: Int
    /// Example data, no network (-demo 1).
    let demo: Bool

    private(set) var today: TodayModel
    private(set) var food: FoodModel
    private(set) var body: BodyModel
    private(set) var money: MoneyModel
    private(set) var training: WorkoutModel
    /// The data layer: `Link.shared` in the app, a test's own in tests.
    let link: Link

    init(link: Link = .shared) {
        self.link = link
        let d = UserDefaults.standard
        demo = d.bool(forKey: "demo")
        tab = Tab(rawValue: d.string(forKey: "tab") ?? "") ?? .today
        forcedLoad = Load(rawValue: d.string(forKey: "load") ?? "")
        if d.object(forKey: "signedout") != nil {
            signedIn = !d.bool(forKey: "signedout")
        } else {
            // Optimistic until auth/me answers: a saved login or a live
            // session cookie brings the user in even without network.
            signedIn = demo || Keychain.load() != nil || LifeOS.shared.hasSession
        }
        sheet = SheetMode(rawValue: d.string(forKey: "sheet") ?? "")
        sheetKind = Kind(rawValue: d.string(forKey: "kind") ?? "") ?? .auto
        fan = d.bool(forKey: "fan")
        menu = d.bool(forKey: "menu")
        ani = d.bool(forKey: "ani")
        forcedWants = d.object(forKey: "wants") != nil ? d.bool(forKey: "wants") : nil
        workout = d.bool(forKey: "workout")
        hour = d.string(forKey: "hour").flatMap(Int.init) ?? Calendar.current.component(.hour, from: .now)
        today = TodayModel(demo: demo)
        food = FoodModel(demo: demo)
        body = BodyModel(demo: demo)
        money = MoneyModel(demo: demo)
        training = WorkoutModel(demo: demo)
        if demo { cues = AniCues.demo(wants: forcedWants == true) }
        if let sheet {
            input = demo ? SheetModel.demo(sheet, kind: sheetKind, shell: self)
                         : SheetModel(kind: sheetKind, mode: .empty, shell: self)
        }
    }

    /// What the screen in front shows besides its data.
    var load: Load {
        if let forcedLoad { return forcedLoad }
        let offline = self.offline
        if !workout && tab == .today {
            if today.phase == .loading { return .loading }
            if offline { return .offline }
            return today.day.empty ? .empty : .ready
        }
        if !workout && tab == .food {
            if food.phase == .loading { return .loading }
            if offline { return .offline }
            return food.day.empty ? .empty : .ready
        }
        if !workout && tab == .body {
            if body.phase == .loading { return .loading }
            if offline { return .offline }
            return body.week.empty ? .empty : .ready
        }
        if !workout && tab == .money {
            if money.phase == .loading { return .loading }
            if offline { return .offline }
            return money.month.empty ? .empty : .ready
        }
        if training.phase == .loading { return .loading }
        if offline { return .offline }
        return training.running ? .ready : .empty
    }

    /// The network is down (the last call failed for it).
    var offline: Bool { !demo && link.offline }

    /// Writes waiting in the outbox, for the OfflineStrip.
    var queued: Int { demo ? 2 : link.outbox.pending.count }

    /// Why the server refused the last write, for the line under the header.
    var refused: String? { demo ? nil : link.outbox.refused }

    /// The tap on that line.
    func dismissRefused() { link.outbox.dismissRefused() }

    // MARK: Session

    /// At launch: wire the data layer, check the session, load the screens.
    func start() async {
        guard !demo else { return }
        // A lost session may come back as the same person: the queue waits
        // for the sign-in, which drops it if someone else signs in.
        link.onSignedOut = { [weak self] in
            self?.reset(forgetData: false)
        }
        link.outbox.onDrained = { [weak self] in
            Task { await self?.refresh() }
        }
        guard signedIn else { return }
        do {
            try await LifeOS.shared.check()
            link.reached()
        } catch LifeOS.Failure.signedOut {
            reset(forgetData: false)
            return
        } catch {
            link.lost()
        }
        // Installed before the owner was kept: the session's user owns
        // what is on disk.
        if link.owner == nil, let me = try? await LifeOS.shared.me() { link.owner = Link.normalized(me.user.email) }
        await refresh()
    }

    /// Loads the screens again and sends what waits.
    func refresh() async {
        guard !demo, signedIn else { return }
        link.outbox.flush()
        async let a: Void = self.today.reload()
        async let b: Void = self.food.reload()
        async let c: Void = self.body.reload()
        async let d: Void = self.money.reload()
        async let e: Void = self.reloadTraining()
        _ = await (a, b, c, d, e)
        updateCues()
    }

    /// The session on screen again; opened with -workout 1, the one running.
    private func reloadTraining() async {
        if training.session != nil {
            await training.reload()
        } else if workout && training.phase != .loading {
            await training.resumeActive()
        }
    }

    // MARK: Workout

    /// "Начать": a session from the routine (or empty), or the one already
    /// running when the server has one.
    func startWorkout(routineId: String?) {
        withAnimation(.snappy) { workout = true }
        Task { try? await training.start(routineId: routineId) }
    }

    /// "Продолжить": the session that runs.
    func resumeWorkout(id: String) {
        withAnimation(.snappy) { workout = true }
        Task { await training.resume(sessionId: id) }
    }

    /// "Закончить": the session finished on the server, the workout closed and
    /// the body's week loaded again. Throws without network; the workout
    /// stays open then.
    func finishWorkout() async throws {
        try await training.finish()
        withAnimation(.snappy) { workout = false }
        await body.reload()
        updateCues()
    }

    /// The OfflineStrip's "Повторить".
    func retry() {
        Task { await refresh() }
    }

    /// SignIn has signed in as `email` (nil on the example day): another
    /// person's cache and queue are dropped before anything is sent (in the
    /// same step as the login's answer, so no drain runs in between).
    func signedInNow(email: String?) {
        if !demo, let email { link.adopt(email) }
        withAnimation { signedIn = true }
        Task { await refresh() }
    }

    /// "Выйти": everything of this person goes, on screen and on disk.
    func signOut() {
        guard !demo else {
            withAnimation { signedIn = false }
            return
        }
        reset(forgetData: true)
        Task { await LifeOS.shared.logout() }
    }

    /// Back to SignIn with nothing of the last session on screen: the
    /// models, her talk and cues, the sheet and what it parsed, her screen,
    /// the menu and the workout. `forgetData` also drops the cache and the
    /// queued writes (signing out); a lost session keeps them for the same
    /// person (`Link.adopt` drops them for another).
    func reset(forgetData: Bool) {
        withAnimation { signedIn = false }
        guard !demo else { return }
        if forgetData { link.forget() }
        today = TodayModel(demo: false)
        food = FoodModel(demo: false)
        body = BodyModel(demo: false)
        money = MoneyModel(demo: false)
        training = WorkoutModel(demo: false)
        cues = []
        lastToday = nil
        chat.voice.stop()
        chat = Chat()
        sheet = nil
        input = nil
        sheetKind = .auto
        fan = false
        menu = false
        ani = false
        afterAni = nil
        workout = false
    }

    // MARK: Ani

    /// Ani has something to say: she takes the knob until swiped away.
    /// On the example day only -wants 1 gives her the knob, as in the shots.
    var aniWants: Bool { forcedWants ?? (demo ? false : !cues.isEmpty) }

    /// Her line in a section; none with -wants 0.
    func cue(for tab: Tab) -> Cue? {
        guard forcedWants != false else { return nil }
        return cues.first { $0.tab == tab }
    }

    /// Her mood in the headers, from last night: today's digest, or the
    /// band's night while the pills show another day.
    var mood: AniMood {
        AniMood.from(sleepMinutes: today.offset == 0 ? today.day.sleepMinutes : body.week.sleepMinutes)
    }

    /// The swipe on the knob: the cue of the tab in front (else the first)
    /// is gone until tomorrow; on the example day only from the list.
    func dismissCue() {
        guard let cue = AniCues.dismissTarget(cues, tab: tab) else { return }
        if !demo { UserDefaults.standard.set(true, forKey: Self.dismissedKey(cue.id)) }
        cues.removeAll { $0.id == cue.id }
    }

    /// The cues again from what the screens have loaded, at this minute; a
    /// model still loading gives none of its own. Called after a refresh,
    /// once a minute while the app is in front, on a tab change and when
    /// the Today pills come back to today.
    func updateCues() {
        guard !demo else { return }
        if today.offset == 0 { lastToday = today.day }
        let all = AniCues.cues(
            today: AniCues.today(offset: today.offset, shown: today.day, last: lastToday),
            food: food.phase == .shown ? food.day : nil,
            body: body.phase == .shown ? body.week : nil,
            money: money.phase == .shown ? money.month : nil,
            now: .now)
        cues = all.filter { !UserDefaults.standard.bool(forKey: Self.dismissedKey($0.id)) }
    }

    private static func dismissedKey(_ id: String) -> String { "dismissed-\(Day.string())-\(id)" }

    /// The knob for the place the user is in.
    var knob: Knob.State {
        if aniWants && !workout { return .ani }
        if workout { return .context("Подход") }
        switch tab {
        case .today: return .plus
        case .food: return .context(FoodModel.meal(at: hour).title)
        case .body: return .context("Замер")
        case .money: return .context("₸")
        }
    }

    /// What a tap on the knob does here.
    func tapKnob() {
        switch knob {
        case .ani: ani = true
        case .plus: open(.auto)
        case .context:
            if workout {
                // The next set of the exercise at hand, as offered.
                if let current = training.current { training.logNext(exercise: current) }
                return
            }
            switch tab {
            case .food: open(.food)
            case .money: open(.spend)
            case .body: open(.measure)
            case .today: open(.auto)
            }
        }
    }

    func open(_ kind: Kind) {
        fan = false
        sheetKind = kind
        input = SheetModel(kind: kind, mode: .empty, shell: self)
        sheet = .empty
    }
}

/// Everything under one roof: the tab's screen, the bar, and what opens over.
struct Root: View {
    @State private var shell = Shell()
    @Environment(\.scenePhase) private var scene

    var body: some View {
        Group {
            if shell.signedIn {
                main
            } else {
                SignIn(demo: shell.demo) { shell.signedInNow(email: $0) }
            }
        }
        .environment(shell)
        .task { await shell.start() }
        .onChange(of: scene) { _, now in
            if now == .active { Task { await shell.refresh() } }
        }
        .onChange(of: shell.tab) { shell.updateCues() }
        // The rules hang on the clock: once a minute while the app is in
        // front; the task is cancelled when it goes to the background.
        .task(id: scene == .active) {
            guard scene == .active else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                shell.updateCues()
            }
        }
    }

    private var main: some View {
        ZStack(alignment: .bottom) {
            Palette.fog.ignoresSafeArea()

            Group {
                if shell.workout {
                    WorkoutScreen()
                } else {
                    switch shell.tab {
                    case .today: TodayScreen()
                    case .food: FoodScreen()
                    case .body: BodyScreen()
                    case .money: MoneyScreen()
                    }
                }
            }
            .transition(.opacity)

            if shell.fan {
                Palette.scrim.ignoresSafeArea()
                    .onTapGesture { withAnimation(.snappy) { shell.fan = false } }
                    .transition(.opacity)
            }

            BottomBar()
        }
        .sheet(item: $shell.sheet) { _ in
            Group { if let input = shell.input { InputSheet(model: input) } }
                .presentationDetents([.medium, .large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .sheet(isPresented: $shell.menu) {
            SectionsMenu()
                .presentationDetents([.medium])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .fullScreenCover(isPresented: $shell.ani, onDismiss: {
            if let kind = shell.afterAni {
                shell.afterAni = nil
                shell.open(kind)
            }
        }) { AniScreen() }
    }
}

/// The floating capsule of four tabs and the knob apart from it, under the thumb.
struct BottomBar: View {
    @Environment(Shell.self) private var shell
    @Namespace private var tabs

    var body: some View {
        HStack(alignment: .bottom, spacing: Space.m) {
            HStack(spacing: 0) {
                ForEach(Tab.allCases) { tab in
                    let on = tab == shell.tab && !shell.workout
                    Button {
                        withAnimation(.snappy) { shell.workout = false; shell.tab = tab }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon).font(.system(size: 17, weight: .medium))
                                .frame(height: 20)
                            Text(tab.title).font(.system(size: 10, weight: on ? .semibold : .medium))
                        }
                        .foregroundStyle(on ? Palette.onInk : Palette.ink2)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background {
                            if on { Capsule().fill(Palette.ink).matchedGeometryEffect(id: "on", in: tabs) }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(5)
            .background(Palette.paper, in: Capsule())
            .overlay(Capsule().strokeBorder(Palette.line.opacity(0.6), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
            .opacity(shell.fan ? 0.3 : 1)

            Knob()
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, 4)
        .padding(.top, 36)
        .background {
            // Content scrolling under the bar fades into the fog above it
            // instead of showing through the capsule.
            LinearGradient(stops: [.init(color: Palette.fog.opacity(0), location: 0),
                                   .init(color: Palette.fog.opacity(0.9), location: 0.3),
                                   .init(color: Palette.fog, location: 0.48)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
                .opacity(shell.fan ? 0 : 1)
        }
    }
}

/// The round button: "+" on Today (tap: the sheet; hold: the fan of kinds), the
/// section's own "+" inside a section, and Ani in honey when she has something
/// to say (tap opens her, a swipe sends her away until next time).
struct Knob: View {
    enum State: Equatable { case plus, context(String), ani }

    @Environment(Shell.self) private var shell
    @SwiftUI.State private var drag: CGSize = .zero
    @SwiftUI.State private var pressing = false

    var body: some View {
        face
                .frame(width: Radius.knob, height: Radius.knob)
                .scaleEffect(pressing ? 0.92 : 1)
                .offset(drag)
                .opacity(1 - min(abs(drag.width) + abs(drag.height), 80) / 160)
                .shadow(color: .black.opacity(0.22), radius: 14, y: 8)
                .contentShape(Circle())
                .onTapGesture {
                    if shell.fan { withAnimation(.snappy) { shell.fan = false }; return }
                    shell.tapKnob()
                }
                .onLongPressGesture(minimumDuration: 0.35, perform: {
                    guard shell.knob != .ani else { return }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    withAnimation(.spring(duration: 0.35, bounce: 0.3)) { shell.fan = true }
                }, onPressingChanged: { p in withAnimation(.snappy) { pressing = p } })
                .simultaneousGesture(shell.knob == .ani ? swipeAway : nil)
                .animation(.spring(duration: 0.4, bounce: 0.25), value: shell.knob)
                .accessibilityLabel(label)
                .overlay(alignment: .bottomTrailing) {
                    if shell.fan { Fan().fixedSize().offset(y: -Radius.knob - Space.m) }
                }
    }

    @ViewBuilder private var face: some View {
        switch shell.knob {
        case .plus:
            Circle().fill(Palette.ink)
                .overlay(Image(systemName: shell.fan ? "xmark" : "plus")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Palette.onInk)
                    .contentTransition(.symbolEffect(.replace)))
                .transition(.scale.combined(with: .opacity))
        case .context(let what):
            Circle().fill(Palette.ink)
                .overlay(
                    Text(what + "+")
                        .font(.system(size: what.count > 2 ? 14 : 20, weight: .semibold, design: .rounded))
                        .minimumScaleFactor(0.55).lineLimit(1)
                        .foregroundStyle(Palette.onInk)
                        .padding(.horizontal, 7))
                .transition(.scale.combined(with: .opacity))
        case .ani:
            AniAvatar(size: Radius.knob - 6, mood: .asking)
                .padding(3)
                .background(Circle().fill(Palette.honey))
                .overlay(alignment: .topTrailing) {
                    Circle().fill(Palette.honey).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(Palette.fog, lineWidth: 2.5))
                        .offset(x: 2, y: -2)
                }
                .transition(.scale(scale: 0.6).combined(with: .opacity))
        }
    }

    private var swipeAway: some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { drag = $0.translation }
            .onEnded { v in
                if abs(v.translation.width) + abs(v.translation.height) > 50 {
                    withAnimation(.spring(duration: 0.35)) { shell.dismissCue(); drag = .zero }
                } else {
                    withAnimation(.spring) { drag = .zero }
                }
            }
    }

    private var label: String {
        switch shell.knob {
        case .plus: "Добавить запись"
        case .context(let what): "Добавить: \(what)"
        case .ani: "Ани хочет что-то сказать"
        }
    }
}

/// The fan of kinds over the knob: one press of the thumb away each.
struct Fan: View {
    @Environment(Shell.self) private var shell
    private let kinds: [Kind] = [.food, .spend, .water, .set, .task, .measure]

    var body: some View {
        VStack(alignment: .trailing, spacing: 10) {
            ForEach(Array(kinds.enumerated()), id: \.element) { i, kind in
                Button { shell.open(kind) } label: {
                    HStack(spacing: 10) {
                        Text(kind.title).font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                            .padding(.horizontal, 14).frame(height: 40)
                            .background(Palette.paper, in: Capsule())
                        Image(systemName: kind.icon).font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(kind.tint == Palette.ink ? Palette.onInk : .white)
                            .frame(width: 48, height: 48)
                            .background(kind.tint, in: Circle())
                    }
                    .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
                }
                .buttonStyle(.plain)
                .transition(.scale(scale: 0.3, anchor: .bottomTrailing).combined(with: .opacity)
                    .animation(.spring(duration: 0.3).delay(Double(kinds.count - i) * 0.025)))
            }
        }
        .padding(.trailing, 6)
    }
}

/// From the avatar: Ani first, then the sections without a tab.
struct SectionsMenu: View {
    @Environment(Shell.self) private var shell
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Button { shell.menu = false; shell.ani = true } label: {
                HStack(spacing: Space.m) {
                    AniAvatar(size: 48, mood: shell.mood, ring: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ани").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                        Text(state + ". Поговорить")
                            .font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
                }
            }
            .buttonStyle(.plain)

            Card {
                ForEach(Array(shell.today.day.sections.enumerated()), id: \.element.id) { i, s in
                    Button { openURL(s.url) } label: {
                        Row(title: s.title, subtitle: s.note.isEmpty ? nil : s.note, first: i == 0) {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink3)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card))

            HStack {
                Text(verbatim: shell.today.email ?? "").font(Typo.meta).foregroundStyle(Palette.ink2)
                Spacer()
                Button("Выйти") { shell.menu = false; shell.signOut() }
                    .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
            }
        }
        .padding(Space.edge)
        .padding(.top, Space.s)
    }

    /// "Бодрая: спал 7 ч 12", her screen's "Бодрая · спал 7 ч 12" in a sentence.
    private var state: String {
        let sleep = shell.today.offset == 0 ? shell.today.day.sleepMinutes : shell.body.week.sleepMinutes
        return Words.aniState(sleep).replacingOccurrences(of: " · ", with: ": ")
    }
}
