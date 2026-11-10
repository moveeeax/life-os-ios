import SwiftUI

// MARK: Form parts

/// A one-line field on the fog.
struct FormField: View {
    let prompt: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .default

    var body: some View {
        TextField(prompt, text: $text)
            .keyboardType(keyboard)
            .font(Typo.body).foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.l).frame(height: 52)
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }
}

/// A number with its name on the left and its unit on the right: the
/// field keeps saying what it is once it is filled.
struct FormNumber: View {
    let title: String
    let unit: String
    @Binding var text: String
    var keyboard: UIKeyboardType = .decimalPad

    var body: some View {
        HStack(spacing: Space.s) {
            Text(title).font(Typo.body).foregroundStyle(Palette.ink)
            Spacer(minLength: Space.s)
            TextField("–", text: $text)
                .keyboardType(keyboard)
                .multilineTextAlignment(.trailing)
                .font(Typo.row).foregroundStyle(Palette.ink)
                .frame(maxWidth: 110)
            Text(unit).font(Typo.meta).foregroundStyle(Palette.ink3)
        }
        .padding(.horizontal, Space.l).frame(minHeight: 52)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }
}

/// A line of text with its name on the left, kept once filled.
struct FormText: View {
    let title: String
    @Binding var text: String

    var body: some View {
        HStack(spacing: Space.s) {
            Text(title).font(Typo.body).foregroundStyle(Palette.ink)
            TextField("–", text: $text)
                .multilineTextAlignment(.trailing)
                .font(Typo.body).foregroundStyle(Palette.ink)
        }
        .padding(.horizontal, Space.l).frame(minHeight: 52)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }
}

/// A day (and maybe a time) picked on the fog.
struct FormDate: View {
    let title: String
    @Binding var date: Date
    var time = false

    var body: some View {
        HStack {
            Text(title).font(Typo.body).foregroundStyle(Palette.ink)
            Spacer()
            DatePicker("", selection: $date, displayedComponents: time ? .hourAndMinute : .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "ru_RU"))
        }
        .padding(.horizontal, Space.l).frame(minHeight: 52)
        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }
}

/// The save button with the model's problem over it.
struct FormSave: View {
    let title: String
    let ready: Bool
    let busy: Bool
    let problem: String?
    let action: () -> Void

    var body: some View {
        if let problem { Text(problem).font(Typo.meta).foregroundStyle(Palette.alert) }
        InkButton(title: title, busy: busy, action: action)
            .disabled(!ready || busy)
            .opacity(ready ? 1 : 0.4)
    }
}

/// Countries by their ISO codes with Russian names: one or several,
/// searched by name or code.
struct CountryPicker: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selected: [String]
    var single = false
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: single ? "Страна" : "Страны") { dismiss() }
            FormField(prompt: "Название или код", text: $query)
                .padding(.horizontal, Space.edge).padding(.vertical, Space.s)
            List(CountryPicker.matching(query), id: \.self) { code in
                Button {
                    if single { selected = [code]; dismiss(); return }
                    if let i = selected.firstIndex(of: code) { selected.remove(at: i) } else { selected.append(code) }
                } label: {
                    HStack {
                        Text(CountryPicker.name(code)).foregroundStyle(Palette.ink)
                        Spacer()
                        Text(code).font(Typo.meta).foregroundStyle(Palette.ink3)
                        if selected.contains(code) {
                            Image(systemName: "checkmark").foregroundStyle(Palette.ink)
                        }
                    }
                    .frame(minHeight: 44)
                }
            }
            .listStyle(.plain)
        }
    }

    /// Every two-letter region, by Russian name.
    nonisolated static let all: [String] = Locale.Region.isoRegions
        .map(\.identifier)
        .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) }
        .sorted { name($0) < name($1) }

    nonisolated static func name(_ code: String) -> String {
        Locale(identifier: "ru_RU").localizedString(forRegionCode: code) ?? code
    }

    nonisolated static func matching(_ q: String) -> [String] {
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.lowercased() == q || name($0).lowercased().contains(q) }
    }
}

/// A row that opens the country picker.
struct CountryField: View {
    let title: String
    @Binding var codes: [String]
    var single = false
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            HStack {
                Text(title).font(Typo.body).foregroundStyle(Palette.ink)
                Spacer()
                Text(codes.isEmpty ? "выбрать" : codes.map(CountryPicker.name).joined(separator: ", "))
                    .font(Typo.body).foregroundStyle(Palette.ink2).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Palette.ink3)
            }
            .padding(.horizontal, Space.l).frame(minHeight: 52)
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $picking) {
            CountryPicker(selected: $codes, single: single)
                .presentationDetents([.large])
                .presentationBackground(Palette.paper)
        }
    }
}

// MARK: Goal

/// A new goal: what, the area, the kind with its numbers, until when, why.
struct NewGoalSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var area = 0
    @State private var kind = 0
    @State private var due = Date.now.addingTimeInterval(90 * 86_400)
    @State private var unit = ""
    @State private var start = ""
    @State private var target = ""
    @State private var count = ""
    @State private var why = ""

    nonisolated static let areas = ["growth", "health", "finance", "projects", "relationships", "travel"]
    nonisolated static let kinds = ["steps", "number", "count", "binary"]

    private var model: GoalsModel { shell.goals }
    private var number: (Double, Double)? {
        guard let a = Double(start.replacingOccurrences(of: ",", with: ".")),
              let b = Double(target.replacingOccurrences(of: ",", with: ".")), a != b else { return nil }
        return (a, b)
    }
    private var ready: Bool {
        guard !title.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        switch Self.kinds[kind] {
        case "number": return number != nil
        case "count": return Int(count).map { $0 > 0 } ?? false
        default: return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Новая цель") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormField(prompt: "Чего хочу добиться", text: $title)
                    Pills(items: Self.areas.map(NewGoalSheet.areaTitle), selected: $area)
                    Pills(items: ["Шаги", "Число", "Счетчик", "Да или нет"], selected: $kind)
                    Text(kindNote).font(Typo.meta).foregroundStyle(Palette.ink2)
                    switch Self.kinds[kind] {
                    case "number":
                        HStack(spacing: Space.s) {
                            FormField(prompt: "Сейчас", text: $start, keyboard: .decimalPad)
                            FormField(prompt: "Цель", text: $target, keyboard: .decimalPad)
                            FormField(prompt: "кг, км", text: $unit)
                        }
                    case "count":
                        FormField(prompt: "Сколько раз", text: $count, keyboard: .numberPad)
                    default:
                        EmptyView()
                    }
                    FormDate(title: "Срок", date: $due)
                    TextField("Зачем это мне", text: $why, axis: .vertical)
                        .font(Typo.body).foregroundStyle(Palette.ink)
                        .padding(Space.l)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    FormSave(title: "Завести цель", ready: ready, busy: model.busy, problem: model.problem, action: save)
                }
                .padding(Space.edge)
            }
        }
    }

    private var kindNote: String {
        switch Self.kinds[kind] {
        case "steps": "Прогресс считается по закрытым задачам цели."
        case "number": "Значение отмечается в карточке цели, например вес."
        case "count": "Сколько раз сделать к сроку, например тренировки."
        default: "К сроку ответишь: получилось или нет."
        }
    }

    private func save() {
        let k = Self.kinds[kind]
        var json: [String: Any] = [
            "title": title.trimmingCharacters(in: .whitespaces), "area": Self.areas[area], "kind": k,
            "due": Day.string(from: due), "start_date": Day.string(from: .now),
            "why": why.trimmingCharacters(in: .whitespacesAndNewlines),
        ]
        if k == "number", let (a, b) = number {
            json["start_value"] = a
            json["target_value"] = b
            json["unit"] = unit.trimmingCharacters(in: .whitespaces)
        }
        if k == "count", let n = Int(count) { json["target_count"] = n }
        Task { if await model.create("goals", json) { dismiss() } }
    }

    nonisolated static func areaTitle(_ a: String) -> String {
        switch a {
        case "growth": "Рост"
        case "health": "Здоровье"
        case "finance": "Деньги"
        case "projects": "Проекты"
        case "relationships": "Отношения"
        case "travel": "Путешествия"
        default: a
        }
    }
}

// MARK: Travel

/// What the travel sheets make.
enum TravelSheet: Identifiable {
    case trip
    case item(TripItem)
    case contact(TripItem)
    case document
    case crossing

    var id: String {
        switch self {
        case .trip: "trip"
        case let .item(t): "item-" + t.id
        case let .contact(t): "contact-" + t.id
        case .document: "document"
        case .crossing: "crossing"
        }
    }
}

struct TravelSheetView: View {
    let sheet: TravelSheet

    var body: some View {
        switch sheet {
        case .trip: NewTripSheet()
        case let .item(t): NewPlanItemSheet(trip: t)
        case let .contact(t): NewContactSheet(trip: t)
        case .document: NewDocumentSheet()
        case .crossing: NewCrossingSheet()
        }
    }
}

/// A new trip: name, dates, countries, why, what is booked.
struct NewTripSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var from = Date.now.addingTimeInterval(14 * 86_400)
    @State private var to = Date.now.addingTimeInterval(21 * 86_400)
    @State private var countries: [String] = []
    @State private var purpose = 0
    @State private var cost = ""
    @State private var currency = 0
    @State private var note = ""

    nonisolated static let purposes = ["leisure", "business", "family", "relocation", "other"]
    private var model: TravelModel { shell.travel }
    private var currencies: [String] {
        var seen = Set<String>()
        return (shell.money.accounts.map(\.currency) + ["USD", "EUR", "KZT"]).filter { seen.insert($0).inserted }
    }
    private var amount: Double? { Double(cost.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "")) }
    private var ready: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && to >= from && (cost.isEmpty || (amount ?? -1) >= 0)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Новая поездка") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormField(prompt: "Куда, например Тбилиси", text: $name)
                    FormDate(title: "Начало", date: $from)
                    FormDate(title: "Конец", date: $to)
                    if to < from { Text("Конец раньше начала").font(Typo.meta).foregroundStyle(Palette.alert) }
                    CountryField(title: "Страны", codes: $countries)
                    Pills(items: ["Отдых", "Работа", "Семья", "Переезд", "Другое"], selected: $purpose)
                    FormField(prompt: "Брони уже на сумму", text: $cost, keyboard: .decimalPad)
                    if !cost.isEmpty {
                        Pills(items: currencies.map { "\(Words.currency($0)) \($0)" }, selected: $currency)
                    }
                    TextField("Заметка", text: $note, axis: .vertical)
                        .font(Typo.body).foregroundStyle(Palette.ink)
                        .padding(Space.l)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
                    FormSave(title: "Завести поездку", ready: ready, busy: model.busy, problem: model.problem) {
                        var json: [String: Any] = [
                            "name": name.trimmingCharacters(in: .whitespaces), "start_date": Day.string(from: from),
                            "end_date": Day.string(from: to), "countries": countries,
                            "purpose": Self.purposes[purpose], "note": note.trimmingCharacters(in: .whitespacesAndNewlines),
                        ]
                        if !cost.isEmpty, let amount {
                            json["booked_cost"] = ["amount": amount, "currency": currencies[min(currency, currencies.count - 1)]]
                        }
                        Task { if await model.create("travel/trips", json) { dismiss() } }
                    }
                }
                .padding(Space.edge)
            }
        }
    }
}

/// A line of a trip's plan: a flight, a stay, a booking or a note.
struct NewPlanItemSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let trip: TripItem

    @State private var kind = 0
    @State private var title = ""
    @State private var date = Date.now
    @State private var timed = false
    @State private var time = Date.now
    @State private var end = Date.now
    @State private var reference = ""
    @State private var note = ""

    nonisolated static let kinds = ["flight", "stay", "booking", "note"]
    private var model: TravelModel { shell.travel }
    private var stay: Bool { Self.kinds[kind] == "stay" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "В план: " + trip.name) { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Pills(items: ["Перелет", "Жилье", "Бронь", "Заметка"], selected: $kind)
                    FormField(prompt: stay ? "Где живем" : Self.kinds[kind] == "flight" ? "Откуда и куда" : "Что",
                              text: $title)
                    FormDate(title: stay ? "Заезд" : "День", date: $date)
                    if stay {
                        FormDate(title: "Выезд", date: $end)
                    } else {
                        Toggle("Есть время", isOn: $timed.animation(.snappy)).font(Typo.body).tint(Palette.ink)
                        if timed { FormDate(title: "Время", date: $time, time: true) }
                    }
                    FormField(prompt: Self.kinds[kind] == "flight" ? "Рейс, например KC 157" : "Номер брони",
                              text: $reference)
                    FormField(prompt: "Заметка", text: $note)
                    FormSave(title: "Добавить", ready: !title.trimmingCharacters(in: .whitespaces).isEmpty
                                && (!stay || end >= date),
                             busy: model.busy, problem: model.problem) {
                        var json: [String: Any] = [
                            "kind": Self.kinds[kind], "title": title.trimmingCharacters(in: .whitespaces),
                            "date": Day.string(from: date), "reference": reference.trimmingCharacters(in: .whitespaces),
                            "note": note.trimmingCharacters(in: .whitespaces),
                        ]
                        if stay { json["end_date"] = Day.string(from: end) }
                        if timed && !stay { json["time"] = Self.clock(time) }
                        Task { if await model.create("travel/trips/\(trip.id)/items", json, trip: trip) { dismiss() } }
                    }
                }
                .padding(Space.edge)
            }
        }
        .onAppear {
            if let d = Day.date(trip.startDate) { date = d; end = d.addingTimeInterval(86_400) }
        }
    }

    /// "09:40".
    nonisolated static func clock(_ d: Date) -> String {
        let c = Day.calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

/// A person of a trip: host, guide, driver.
struct NewContactSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss
    let trip: TripItem

    @State private var name = ""
    @State private var role = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var note = ""

    private var model: TravelModel { shell.travel }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Контакт поездки") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormField(prompt: "Имя", text: $name)
                    FormField(prompt: "Кто это: хозяин жилья, гид", text: $role)
                    FormField(prompt: "Телефон", text: $phone, keyboard: .phonePad)
                    FormField(prompt: "Почта", text: $email, keyboard: .emailAddress)
                        .textInputAutocapitalization(.never)
                    FormField(prompt: "Заметка", text: $note)
                    FormSave(title: "Добавить", ready: !name.trimmingCharacters(in: .whitespaces).isEmpty,
                             busy: model.busy, problem: model.problem) {
                        let json: [String: Any] = [
                            "name": name.trimmingCharacters(in: .whitespaces), "role": role, "phone": phone,
                            "email": email.trimmingCharacters(in: .whitespaces), "note": note,
                        ]
                        Task { if await model.create("travel/trips/\(trip.id)/contacts", json, trip: trip) { dismiss() } }
                    }
                }
                .padding(Space.edge)
            }
        }
    }
}

/// A passport, visa or insurance with the day it runs out.
struct NewDocumentSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var holder = ""
    @State private var kind = 0
    @State private var number = ""
    @State private var until = Date.now.addingTimeInterval(365 * 86_400)
    @State private var note = ""

    nonisolated static let kinds = ["passport", "visa", "insurance", "other"]
    private var model: TravelModel { shell.travel }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Документ") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Pills(items: ["Паспорт", "Виза", "Страховка", "Другое"], selected: $kind)
                    FormField(prompt: "Чей", text: $holder)
                    FormField(prompt: "Номер, если нужен", text: $number)
                    FormDate(title: "Действует до", date: $until)
                    FormField(prompt: "Заметка", text: $note)
                    FormSave(title: "Добавить", ready: !holder.trimmingCharacters(in: .whitespaces).isEmpty,
                             busy: model.busy, problem: model.problem) {
                        let json: [String: Any] = [
                            "holder": holder.trimmingCharacters(in: .whitespaces), "kind": Self.kinds[kind],
                            "number": number.trimmingCharacters(in: .whitespaces),
                            "valid_until": Day.string(from: until), "note": note,
                        ]
                        Task { if await model.create("travel/documents", json) { dismiss() } }
                    }
                }
                .padding(Space.edge)
            }
        }
    }
}

/// A border crossed on a day: from one country to another.
struct NewCrossingSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var date = Date.now
    @State private var from: [String] = []
    @State private var to: [String] = []
    @State private var place = ""

    private var model: TravelModel { shell.travel }
    private var ready: Bool { from.count == 1 && to.count == 1 && from != to }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "Пересечение границы") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    FormDate(title: "День", date: $date)
                    CountryField(title: "Откуда", codes: $from, single: true)
                    CountryField(title: "Куда", codes: $to, single: true)
                    FormField(prompt: "Где: аэропорт, пункт пропуска", text: $place)
                    Text("Из пересечений считаются дни по странам.").font(Typo.meta).foregroundStyle(Palette.ink2)
                    FormSave(title: "Записать", ready: ready, busy: model.busy, problem: model.problem) {
                        let json: [String: Any] = [
                            "date": Day.string(from: date), "from": from[0], "to": to[0],
                            "place": place.trimmingCharacters(in: .whitespaces),
                        ]
                        Task { if await model.create("travel/crossings", json) { dismiss() } }
                    }
                }
                .padding(Space.edge)
            }
        }
    }
}
