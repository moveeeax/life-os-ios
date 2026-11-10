import SwiftUI

/// The four tabs; tasks, goals, trips and notes open from the avatar's menu
/// (and tasks from Today's "Дальше") over the tab instead of a fifth "More".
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

/// A section without a tab, opened over the tab in front with its own back.
enum Place: String, Identifiable {
    case tasks, goals, projects, learning, github, travel, freelance, medical, notes, settings
    var id: String { rawValue }

    var title: String {
        switch self {
        case .tasks: "Задачи"
        case .goals: "Цели"
        case .projects: "Проекты"
        case .learning: "Учеба"
        case .github: "GitHub"
        case .travel: "Поездки"
        case .freelance: "Freelance"
        case .medical: "Медархив"
        case .notes: "Заметки"
        case .settings: "Настройки"
        }
    }
}

/// A note open in its editor; `note` nil is a new one.
struct NoteEditor: Identifiable {
    let id = UUID()
    let note: NoteItem?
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
    /// Tasks or notes over the tab; a tap on a tab closes it.
    var place: Place?
    /// The note being written.
    var noteEditor: NoteEditor?
    /// The practice's entry or new deal sheet.
    var freelanceSheet: FreelanceSheet?
    /// The medical archive's sheet for a new visit, document or medication.
    var medicalNew = false
    /// The topic Notes opens on, once (a learning topic from Learning).
    var notesTopic: String?
    /// The new goal sheet, and the travel sheets (a trip, a document, a crossing).
    var goalNew = false
    var travelSheet: TravelSheet?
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
    /// The -wants launch argument: Ani has something to say (1) or not (0)
    /// whatever the cues say (the dot on her avatar, her lines).
    let forcedWants: Bool?
    /// What Ani has to say now (AniCues), without the ones swiped away today.
    private(set) var cues: [Cue] = []
    /// Today's snapshot as last seen with the pills on today.
    @ObservationIgnored private var lastToday: TodayModel.Snapshot?
    /// GET ani/cues of `serverCuesDay`; nil while the server has not given
    /// them (an older server answers 404), and the rules run here.
    @ObservationIgnored private var serverCues: [Cue]?
    @ObservationIgnored private var serverCuesDay: String?
    @ObservationIgnored private var cuesAsked: Date?
    var workout: Bool
    var hour: Int
    /// Example data, no network (-demo 1).
    let demo: Bool

    private(set) var today: TodayModel
    private(set) var food: FoodModel
    private(set) var body: BodyModel
    private(set) var money: MoneyModel
    private(set) var training: WorkoutModel
    private(set) var tasks: TasksModel
    private(set) var notes: NotesModel
    private(set) var goals: GoalsModel
    private(set) var travel: TravelModel
    private(set) var freelance: FreelanceModel
    private(set) var medical: MedicalModel
    private(set) var projects: ProjectsModel
    private(set) var github: GithubModel
    private(set) var focus: FocusModel
    private(set) var library: ExerciseLibrary
    private(set) var foodSetup: FoodSetup
    private(set) var moneySetup: MoneySetup
    private(set) var habitsSetup: HabitsSetup
    /// The habits' setup sheet (from Today).
    var habitsOpen = false
    private(set) var settings: SettingsModel
    /// The data layer: `Link.shared` in the app, a test's own in tests.
    let link: Link

    init(link: Link = .shared) {
        self.link = link
        let d = UserDefaults.standard
        demo = d.bool(forKey: "demo")
        tab = Tab(rawValue: d.string(forKey: "tab") ?? "") ?? .today
        place = Place(rawValue: d.string(forKey: "place") ?? "")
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
        tasks = TasksModel(demo: demo)
        notes = NotesModel(demo: demo)
        goals = GoalsModel(demo: demo)
        travel = TravelModel(demo: demo)
        freelance = FreelanceModel(demo: demo)
        medical = MedicalModel(demo: demo)
        projects = ProjectsModel(demo: demo)
        github = GithubModel(demo: demo)
        focus = FocusModel(demo: demo)
        library = ExerciseLibrary(demo: demo)
        foodSetup = FoodSetup(demo: demo)
        moneySetup = MoneySetup(demo: demo)
        habitsSetup = HabitsSetup(demo: demo)
        habitsOpen = d.bool(forKey: "habits")
        medicalNew = d.bool(forKey: "medicalnew")
        goalNew = d.bool(forKey: "goalnew")
        if d.bool(forKey: "tripnew") { travelSheet = .trip }
        if d.bool(forKey: "entry") { freelanceSheet = .entry(deal: nil) }
        settings = SettingsModel(demo: demo)
        if d.bool(forKey: "note") { noteEditor = NoteEditor(note: d.bool(forKey: "new") ? nil : notes.notes.first) }
        if demo { cues = AniCues.demo(wants: forcedWants == true) }
        hookChat()
        if let sheet {
            input = demo ? SheetModel.demo(sheet, kind: sheetKind, shell: self)
                         : SheetModel(kind: sheetKind, mode: .empty, shell: self)
        }
    }

    /// What the screen in front shows besides its data.
    var load: Load {
        if let forcedLoad { return forcedLoad }
        let offline = self.offline
        if !workout, let place {
            let (phase, empty): (Phase, Bool) = switch place {
            case .tasks: (tasks.phase, tasks.day.empty)
            case .notes: (notes.phase, notes.notes.isEmpty)
            case .goals: (goals.phase, goals.goals.isEmpty)
            case .travel: (travel.phase, travel.day.empty)
            case .freelance: (freelance.phase, freelance.day.empty)
            case .medical: (medical.phase, medical.day.empty)
            case .projects: (projects.phase, projects.projects.isEmpty)
            case .learning: (projects.phase, false)
            case .github: (github.phase, false)
            case .settings: (settings.phase, false)
            }
            if phase == .loading { return .loading }
            if offline { return .offline }
            return empty ? .empty : .ready
        }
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
        async let f: Void = self.tasks.reload()
        async let g: Void = self.notes.reload()
        async let h: Void = self.goals.reload()
        async let i: Void = self.travel.reload()
        async let j: Void = self.freelance.reload()
        async let k: Void = self.medical.reload()
        async let l: Void = self.projects.reload()
        async let m: Void = self.github.reload()
        async let n: Void = self.focus.reload()
        _ = await (a, b, c, d, e, f, g, h, i, j, k, l, m, n)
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

    /// The OfflineStrip's "Повторить": every screen asked from the server,
    /// not from the answers kept on the phone.
    func retry() {
        link.staleAll()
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
        tasks = TasksModel(demo: false)
        notes = NotesModel(demo: false)
        goals = GoalsModel(demo: false)
        travel = TravelModel(demo: false)
        freelance = FreelanceModel(demo: false)
        medical = MedicalModel(demo: false)
        projects = ProjectsModel(demo: false)
        github = GithubModel(demo: false)
        focus = FocusModel(demo: false)
        library = ExerciseLibrary(demo: false)
        foodSetup = FoodSetup(demo: false)
        moneySetup = MoneySetup(demo: false)
        habitsSetup = HabitsSetup(demo: false)
        notesTopic = nil
        medicalNew = false
        settings = SettingsModel(demo: false)
        place = nil
        freelanceSheet = nil
        noteEditor = nil
        cues = []
        lastToday = nil
        serverCues = nil
        serverCuesDay = nil
        cuesAsked = nil
        chat.voice.stop()
        chat = Chat()
        hookChat()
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

    /// Ani has something to say: a honey dot on her avatar in the header.
    /// On the example day only -wants 1 gives her one, as in the shots.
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

    /// "Скрыть" on her line: the cue is gone until tomorrow; on the example
    /// day only from the list.
    func dismiss(_ cue: Cue) {
        if !demo { UserDefaults.standard.set(true, forKey: Self.dismissedKey(cue.id)) }
        cues.removeAll { $0.id == cue.id }
        guard !demo, cue.server else { return }
        let id = cue.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cue.id
        link.outbox.send(Write("POST", "ani/cues/\(id)/dismiss", query: ["date": Day.string(), "tz": Day.zone]))
    }

    /// A meal or expenses her agent made: the screens they change load again.
    private func hookChat() {
        chat.onMade = { [weak self] kind in
            guard let self else { return }
            Task {
                switch kind {
                case "add_food": await self.food.reload()
                case "add_spend": await self.money.reload()
                case "create_task", "complete_task": await self.tasks.reload()
                default: return
                }
                await self.today.reload()
                self.updateCues()
            }
        }
    }

    /// Her cues from the server, asked at most every five minutes and on a
    /// new day; a failure keeps what came last.
    private func askCues() {
        let day = Day.string()
        if let at = cuesAsked, serverCuesDay == day, Date.now.timeIntervalSince(at) < 300 { return }
        cuesAsked = .now
        Task {
            do {
                let list: [AniCueWire] = try await link.get("ani/cues", ["date": day, "tz": Day.zone], fresh: true)
                serverCues = AniCues.server(list)
                serverCuesDay = day
            } catch LifeOS.Failure.api(404, _, _) {
                serverCues = nil
            } catch {
                return
            }
            showCues()
        }
    }

    /// The cues again from what the screens have loaded, at this minute; a
    /// model still loading gives none of its own. Called after a refresh,
    /// once a minute while the app is in front, on a tab change and when
    /// the Today pills come back to today.
    func updateCues() {
        guard !demo else { return }
        if today.offset == 0 { lastToday = today.day }
        askCues()
        showCues()
    }

    /// The server's cues of today when it gave them, else the rules here.
    private func showCues() {
        if let serverCues, serverCuesDay == Day.string() {
            cues = serverCues.filter { !UserDefaults.standard.bool(forKey: Self.dismissedKey($0.id)) }
            return
        }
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
        if workout { return .context("Подход") }
        switch place {
        case .tasks: return .context("Задача")
        case .notes: return .context("Заметка")
        case .freelance: return .context("Запись")
        case .medical: return .context("Запись")
        case .goals: return .context("Цель")
        case .travel: return .context("Поездка")
        case .projects, .learning, .github, .settings: return .plus
        case nil: break
        }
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
        case .plus: open(.auto)
        case .context:
            if workout {
                // The next set of the exercise at hand, as offered.
                if let current = training.current { training.logNext(exercise: current) }
                return
            }
            switch place {
            case .tasks: open(.task); return
            case .notes: noteEditor = NoteEditor(note: nil); return
            case .freelance: freelanceSheet = .entry(deal: nil); return
            case .medical: medicalNew = true; return
            case .goals: goalNew = true; return
            case .travel: travelSheet = .trip; return
            case .projects, .learning, .github, .settings, nil: break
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
                } else if let place = shell.place {
                    switch place {
                    case .tasks: TasksScreen()
                    case .goals: GoalsScreen()
                    case .projects: ProjectsScreen()
                    case .learning: LearningScreen()
                    case .github: GithubScreen()
                    case .travel: TravelScreen()
                    case .freelance: FreelanceScreen()
                    case .medical: MedicalScreen()
                    case .notes: NotesScreen()
                    case .settings: SettingsScreen()
                    }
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
            .animation(.snappy, value: shell.place)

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
        .sheet(item: $shell.freelanceSheet) { p in
            FreelanceSheetView(sheet: p)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .sheet(isPresented: $shell.habitsOpen) { HabitsSheet().setupSheet() }
        .sheet(isPresented: $shell.goalNew) {
            NewGoalSheet()
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .sheet(item: $shell.travelSheet) { t in
            TravelSheetView(sheet: t)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .sheet(isPresented: $shell.medicalNew) {
            MedicalNewSheet()
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .sheet(item: $shell.noteEditor) { e in
            NoteEditorSheet(note: e.note)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationDragIndicator(.visible)
                .presentationBackground(Palette.paper)
        }
        .sheet(isPresented: $shell.menu) {
            SectionsMenu()
                .presentationDetents([.medium, .large])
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
                    let on = tab == shell.tab && !shell.workout && shell.place == nil
                    Button {
                        withAnimation(.snappy) { shell.workout = false; shell.place = nil; shell.tab = tab }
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

/// The round button, always an action: "+" on Today (tap: the sheet; hold:
/// the fan of kinds) and the section's own "+" inside a section. Ani says she
/// has something by a dot on her avatar in the header, not here.
struct Knob: View {
    enum State: Equatable { case plus, context(String) }

    @Environment(Shell.self) private var shell
    @SwiftUI.State private var pressing = false

    var body: some View {
        face
                .frame(width: Radius.knob, height: Radius.knob)
                .scaleEffect(pressing ? 0.92 : 1)
                .shadow(color: .black.opacity(0.22), radius: 14, y: 8)
                .contentShape(Circle())
                .onTapGesture {
                    if shell.fan { withAnimation(.snappy) { shell.fan = false }; return }
                    shell.tapKnob()
                }
                .onLongPressGesture(minimumDuration: 0.35, perform: {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    withAnimation(.spring(duration: 0.35, bounce: 0.3)) { shell.fan = true }
                }, onPressingChanged: { p in withAnimation(.snappy) { pressing = p } })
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
        }
    }

    private var label: String {
        switch shell.knob {
        case .plus: "Добавить запись"
        case .context(let what): "Добавить: \(what)"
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

    var body: some View {
        // Nine sections and Ani outgrow the half sheet: it scrolls from the top.
        ScrollView {
        VStack(alignment: .leading, spacing: Space.l) {
            Button { shell.menu = false; shell.ani = true } label: {
                HStack(spacing: Space.m) {
                    AniAvatar(size: 48, mood: shell.mood, ring: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Ани").font(Typo.bodyStrong).foregroundStyle(Palette.ink)
                        Text(state + ". Поговорить")
                            .font(Typo.meta).foregroundStyle(Palette.ink2)
                        if shell.aniWants, let cue = shell.cues.first {
                            Text(cue.text).font(Typo.meta).foregroundStyle(Palette.ink)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Palette.honeySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .padding(.top, 4)
                        }
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(Palette.ink3)
                }
            }
            .buttonStyle(.plain)

            Card {
                ForEach(Array(shell.today.day.sections.enumerated()), id: \.element.id) { i, s in
                    Button {
                        shell.menu = false
                        withAnimation(.snappy) { shell.workout = false; shell.place = s.place }
                    } label: {
                        let note = s.place == .freelance ? shell.freelance.menuNote
                            : s.place == .medical ? shell.medical.menuNote
                            : s.place == .projects ? shell.projects.projectsNote
                            : s.place == .learning ? shell.projects.learningNote
                            : s.place == .github ? shell.github.menuNote : s.note
                        Row(title: s.title, subtitle: note.isEmpty ? nil : note, first: i == 0) {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Palette.ink3)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    shell.menu = false
                    withAnimation(.snappy) { shell.workout = false; shell.place = .settings }
                } label: {
                    Row(title: "Настройки", subtitle: "Mi Fitness, календарь, GitHub, ключи") {
                        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Palette.ink3)
                    }
                }
                .buttonStyle(.plain)
            }
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card))

            HStack {
                Text(verbatim: shell.today.email ?? "").font(Typo.meta).foregroundStyle(Palette.ink2)
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                Button("Выйти") { shell.menu = false; shell.signOut() }
                    .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
            }
        }
        .padding(Space.edge)
        .padding(.top, Space.s)
        }
        .scrollIndicators(.hidden)
    }

    /// "Бодрая: сон 7 ч 12", her screen's "Бодрая · сон 7 ч 12" in a sentence.
    private var state: String {
        let sleep = shell.today.offset == 0 ? shell.today.day.sleepMinutes : shell.body.week.sleepMinutes
        return Words.aniState(sleep).replacingOccurrences(of: " · ", with: ": ")
    }
}
