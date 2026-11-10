import PhotosUI
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// What a tap in the archive opens.
private enum MedOpen: Identifiable {
    case visit(MedVisit)
    case record(MedRecord)

    var id: String {
        switch self {
        case let .visit(v): "v-" + v.id
        case let .record(r): "r-" + r.id
        }
    }
}

/// The family's medical archive over the tab: one person or everyone, the
/// dates to keep in mind, medications now, visits, documents, doctors.
struct MedicalScreen: View {
    @Environment(Shell.self) private var shell
    @State private var person = 0
    @State private var open: MedOpen?

    private var model: MedicalModel { shell.medical }
    private var people: [MedPerson] { model.day.people }
    private var personId: String? { person == 0 || person > people.count ? nil : people[person - 1].id }
    private var d: MedicalModel.Snapshot { model.day.of(personId) }

    var body: some View {
        Page(title: "Медархив", back: { withAnimation(.snappy) { shell.place = nil } }) {
            switch shell.load {
            case .loading:
                Placeholder(height: 80); Placeholder(height: 120); Placeholder(height: 120)
            default:
                content
            }
        }
        .task { await model.reload() }
        .sheet(item: $open) { o in
            Group {
                switch o {
                case let .visit(v): VisitCard(visit: v)
                case let .record(r): RecordCard(record: model.day.records.first { $0.id == r.id } ?? r)
                }
            }
            .presentationDetents([.large])
            .presentationCornerRadius(Radius.sheet)
            .presentationDragIndicator(.visible)
            .presentationBackground(Palette.paper)
        }
    }

    @ViewBuilder private var content: some View {
        if people.count > 1 {
            Pills(items: ["Все"] + people.map(\.name), selected: $person)
        }
        if let problem = model.problem {
            Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
        }
        if d.empty {
            EmptyBlock(text: "В архиве пока пусто. Сюда пишутся приемы, анализы, выписки и лекарства всей семьи.",
                       action: "Добавить") { shell.medicalNew = true }
        }
        soon
        medications
        visits
        records
        providers
    }

    @ViewBuilder private var soon: some View {
        let list = MedicalModel.soon(d, today: model.date)
        if !list.isEmpty {
            BlockTitle(title: "Скоро")
            Card {
                ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                    Row(title: s.title, subtitle: subtitle(Words.dayLabel(s.date, today: model.date), s.person),
                        first: i == 0) {
                        if s.hasTask {
                            Image(systemName: "checklist").foregroundStyle(Palette.ink2)
                                .accessibilityLabel("Задача есть")
                        } else {
                            Button("В задачи") { Task { await model.task(for: s) } }
                                .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                                .frame(minWidth: 44, minHeight: 44)
                                .disabled(model.busy.contains(s.id))
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var medications: some View {
        let now = d.medications.filter { MedicalModel.current($0, today: model.date) }
        if !now.isEmpty {
            BlockTitle(title: "Лекарства сейчас")
            Card {
                ForEach(Array(now.enumerated()), id: \.element.id) { i, m in
                    Row(title: m.name, subtitle: subtitle(MedicalModel.medNote(m, today: model.date), m.personName),
                        first: i == 0) { EmptyView() }
                        .deleteMenu(m.name) { await model.delete("medical/medications/\(m.id)") }
                }
            }
        }
    }

    @ViewBuilder private var visits: some View {
        if !d.visits.isEmpty {
            BlockTitle(title: "Приемы")
            Card {
                ForEach(Array(d.visits.prefix(10).enumerated()), id: \.element.id) { i, v in
                    Button { open = .visit(v) } label: {
                        Row(title: v.reason,
                            subtitle: subtitle([Words.dayLabel(v.date, today: model.date), v.providerName]
                                .compactMap { $0 }.joined(separator: " · "), v.personName),
                            first: i == 0) { chevron }
                    }
                    .buttonStyle(.plain)
                    .deleteMenu(v.reason) { await model.delete("medical/visits/\(v.id)") }
                }
            }
        }
    }

    @ViewBuilder private var records: some View {
        if !d.records.isEmpty {
            BlockTitle(title: "Документы")
            Card {
                ForEach(Array(d.records.prefix(12).enumerated()), id: \.element.id) { i, r in
                    Button { open = .record(r) } label: {
                        Row(title: r.title,
                            subtitle: subtitle([MedicalModel.kindTitle(r.kind), Words.dayLabel(r.date, today: model.date)]
                                .joined(separator: " · "), r.personName),
                            first: i == 0) {
                            HStack(spacing: 6) {
                                if r.files > 0 {
                                    Image(systemName: "paperclip").font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Palette.ink2)
                                }
                                chevron
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .deleteMenu(r.title) { await model.delete("medical/records/\(r.id)") }
                }
            }
        }
    }

    @ViewBuilder private var providers: some View {
        if !model.day.providers.isEmpty {
            BlockTitle(title: "Врачи и клиники")
            Card {
                ForEach(Array(model.day.providers.enumerated()), id: \.element.id) { i, p in
                    Row(title: p.name,
                        subtitle: [p.specialty, p.clinic, p.phone, p.address].filter { !$0.isEmpty }
                            .joined(separator: " · "),
                        first: i == 0) { EmptyView() }
                        .textSelection(.enabled)
                }
            }
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Palette.ink3)
    }

    /// The person's name after the rest, only when everyone is shown.
    private func subtitle(_ text: String, _ person: String?) -> String {
        guard personId == nil, people.count > 1, let person, !person.isEmpty else { return text }
        return text.isEmpty ? person : text + " · " + person
    }
}

/// A visit open: who, where, what came of it, the follow-up, its documents.
struct VisitCard: View {
    @Environment(Shell.self) private var shell
    let visit: MedVisit
    @State private var open: MedRecord?

    private var model: MedicalModel { shell.medical }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(visit.reason).font(Typo.title).foregroundStyle(Palette.ink)
                    Text([Words.dayLabel(visit.date, today: model.date), visit.providerName, visit.personName]
                        .compactMap { $0 }.joined(separator: " · "))
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                if !visit.outcome.isEmpty {
                    Text(visit.outcome).font(Typo.body).foregroundStyle(Palette.ink)
                        .textSelection(.enabled)
                }
                if let f = visit.followUp {
                    Card {
                        Row(title: "Повторный прием", subtitle: Words.dayLabel(f, today: model.date), first: true) {
                            if visit.followUpTaskId != nil {
                                Text("в задачах").font(Typo.meta).foregroundStyle(Palette.ink2)
                            } else if f >= model.date {
                                Button("В задачи") {
                                    Task {
                                        await model.task(for: .init(id: visit.id, kind: .visit, date: f, title: "",
                                                                    person: nil, hasTask: false))
                                    }
                                }
                                .font(Typo.meta.weight(.semibold)).foregroundStyle(Palette.ink)
                                .frame(minWidth: 44, minHeight: 44)
                            }
                        }
                    }
                }
                let docs = model.day.records.filter { $0.visitId == visit.id }
                if !docs.isEmpty {
                    BlockTitle(title: "Документы")
                    Card {
                        ForEach(Array(docs.enumerated()), id: \.element.id) { i, r in
                            Button { open = r } label: {
                                Row(title: r.title, subtitle: MedicalModel.kindTitle(r.kind), first: i == 0) {
                                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(Palette.ink3)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .sheet(item: $open) { r in
            RecordCard(record: r)
                .presentationDetents([.large])
                .presentationCornerRadius(Radius.sheet)
                .presentationBackground(Palette.paper)
        }
    }
}

/// A document open: its note and files; a file opens in Quick Look, a photo
/// or a PDF can be added.
struct RecordCard: View {
    @Environment(Shell.self) private var shell
    let record: MedRecord
    @State private var preview: URL?
    @State private var photo: PhotosPickerItem?
    @State private var importing = false

    private var model: MedicalModel { shell.medical }
    private var uploading: Bool { model.busy.contains("upload-" + record.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.title).font(Typo.title).foregroundStyle(Palette.ink)
                    Text([MedicalModel.kindTitle(record.kind), Words.dayLabel(record.date, today: model.date),
                          record.personName ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Typo.meta).foregroundStyle(Palette.ink2)
                }
                if !record.note.isEmpty {
                    Text(record.note).font(Typo.body).foregroundStyle(Palette.ink).textSelection(.enabled)
                }

                BlockTitle(title: "Файлы")
                if let list = model.files[record.id], !list.isEmpty {
                    Card {
                        ForEach(Array(list.enumerated()), id: \.element.id) { i, f in
                            Button {
                                Task { preview = await model.download(f) }
                            } label: {
                                Row(title: f.name, subtitle: MedicalModel.size(f.bytes), first: i == 0) {
                                    if model.busy.contains(f.id) {
                                        ProgressView()
                                    } else {
                                        Image(systemName: f.contentType == "application/pdf" ? "doc.richtext" : "photo")
                                            .foregroundStyle(Palette.ink2)
                                    }
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                } else if record.files > 0 && model.files[record.id] == nil {
                    Placeholder(height: 52)
                } else {
                    Text("Файлов нет").font(Typo.meta).foregroundStyle(Palette.ink2)
                }

                if let problem = model.problem {
                    Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
                }
                HStack(spacing: Space.s) {
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label("Фото", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 52)
                    }
                    Button { importing = true } label: {
                        Label("PDF", systemImage: "doc").frame(maxWidth: .infinity, minHeight: 52)
                    }
                }
                .font(Typo.callout.weight(.semibold)).foregroundStyle(Palette.ink)
                .buttonStyle(.plain)
                .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.button, style: .continuous))
                .disabled(uploading)
                .overlay { if uploading { ProgressView() } }
            }
            .padding(Space.edge)
            .padding(.top, Space.s)
        }
        .task { await model.open(record) }
        .quickLookPreview($preview)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                defer { photo = nil }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.85) else { return }
                await model.attach(jpeg, name: record.title + ".jpg", type: "image/jpeg", to: record)
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            guard case let .success(url) = result else { return }
            Task {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                guard let data = try? Data(contentsOf: url) else { return }
                await model.attach(data, name: url.lastPathComponent, type: "application/pdf", to: record)
            }
        }
    }
}

/// A new visit, document or medication, for a person of the archive or a
/// new one.
struct MedicalNewSheet: View {
    @Environment(Shell.self) private var shell
    @Environment(\.dismiss) private var dismiss

    @State private var kind = 0
    @State private var person: String?
    @State private var newPerson = ""
    @State private var date = Date.now
    @State private var title = ""
    @State private var note = ""
    @State private var provider: String?
    @State private var followUp = false
    @State private var followDate = Date.now.addingTimeInterval(14 * 86_400)
    @State private var recordKind = 0
    @State private var dose = ""
    @State private var schedule = ""
    @State private var ends = false
    @State private var endDate = Date.now.addingTimeInterval(14 * 86_400)

    private var model: MedicalModel { shell.medical }
    private var ready: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty
            && (person != nil || !newPerson.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SheetBar(title: "В медархив") { dismiss() }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Pills(items: ["Прием", "Документ", "Лекарство"], selected: $kind)

                    field(["Причина приема", "Название документа", "Название лекарства"][kind], $title)

                    VStack(spacing: 0) {
                        Menu {
                            Button("Новый человек") { person = nil }
                            ForEach(model.day.people) { p in Button(p.name) { person = p.id } }
                        } label: {
                            pick("Кто", model.day.people.first { $0.id == person }?.name ?? "новый", first: true)
                        }
                        if kind == 0 && !model.day.providers.isEmpty {
                            Menu {
                                Button("Без врача") { provider = nil }
                                ForEach(model.day.providers) { p in Button(p.name) { provider = p.id } }
                            } label: {
                                pick("Врач", model.day.providers.first { $0.id == provider }?.name ?? "не указан")
                            }
                        }
                        if kind != 2 { dateRow(kind == 0 ? "День приема" : "День документа", $date) }
                    }
                    .padding(.horizontal, Space.l)
                    .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))

                    if person == nil { field("Имя", $newPerson) }

                    switch kind {
                    case 0:
                        Toggle("Повторный прием", isOn: $followUp.animation(.snappy))
                            .font(Typo.body).tint(Palette.ink)
                        if followUp { dateRow("Когда", $followDate) }
                    case 1:
                        Pills(items: MedicalModel.recordKinds.map(MedicalModel.kindTitle), selected: $recordKind)
                    default:
                        field("Как назначено: доза", $dose)
                        field("Когда принимать", $schedule)
                        Toggle("Есть последний день", isOn: $ends.animation(.snappy))
                            .font(Typo.body).tint(Palette.ink)
                        if ends { dateRow("До", $endDate) }
                    }

                    TextField(kind == 0 ? "Что сказал врач" : "Заметка", text: $note, axis: .vertical)
                        .font(Typo.body).foregroundStyle(Palette.ink)
                        .padding(Space.l)
                        .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))

                    if let problem = model.problem {
                        Text(problem).font(Typo.meta).foregroundStyle(Palette.alert)
                    }
                    if kind == 1 {
                        Text("Файлы добавляются в карточке документа после сохранения.")
                            .font(Typo.meta).foregroundStyle(Palette.ink2)
                    }
                    InkButton(title: "Сохранить", busy: model.busy.contains("create"), action: save)
                        .disabled(!ready || model.busy.contains("create"))
                        .opacity(ready ? 1 : 0.4)
                }
                .padding(Space.edge)
            }
        }
        .onAppear {
            person = model.day.people.first?.id
            if let d = Day.date(model.date) {
                date = d
                followDate = d.addingTimeInterval(14 * 86_400)
                endDate = followDate
            }
        }
    }

    private func save() {
        let text = title.trimmingCharacters(in: .whitespaces)
        let body = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var json: [String: Any] = [:]
        if let person { json["person_id"] = person }
        let path: String
        switch kind {
        case 0:
            path = "medical/visits"
            json["date"] = Day.string(from: date)
            json["reason"] = text
            json["outcome"] = body
            if let provider { json["provider_id"] = provider }
            if followUp { json["follow_up"] = Day.string(from: followDate) }
        case 1:
            path = "medical/records"
            json["date"] = Day.string(from: date)
            json["kind"] = MedicalModel.recordKinds[recordKind]
            json["title"] = text
            json["note"] = body
        default:
            path = "medical/medications"
            json["name"] = text
            json["dose"] = dose.trimmingCharacters(in: .whitespaces)
            json["schedule"] = schedule.trimmingCharacters(in: .whitespaces)
            json["start_date"] = Day.string(from: date)
            if ends { json["end_date"] = Day.string(from: endDate) }
            json["note"] = body
        }
        Task {
            if await model.create(path, json, newPerson: person == nil ? newPerson : nil) { dismiss() }
        }
    }

    private func field(_ prompt: String, _ text: Binding<String>) -> some View {
        TextField(prompt, text: text)
            .font(Typo.body).foregroundStyle(Palette.ink)
            .padding(.horizontal, Space.l).frame(height: 52)
            .background(Palette.fog, in: RoundedRectangle(cornerRadius: Radius.field, style: .continuous))
    }

    private func pick(_ title: String, _ value: String, first: Bool = false) -> some View {
        HStack {
            Text(title).font(Typo.body).foregroundStyle(Palette.ink)
            Spacer()
            Text(value).font(Typo.body).foregroundStyle(Palette.ink2).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink3)
        }
        .frame(minHeight: 52)
        .overlay(alignment: .top) { if !first { Rectangle().fill(Palette.hairline).frame(height: 1) } }
        .contentShape(Rectangle())
    }

    private func dateRow(_ title: String, _ value: Binding<Date>) -> some View {
        HStack {
            Text(title).font(Typo.body).foregroundStyle(Palette.ink)
            Spacer()
            DatePicker("", selection: value, displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "ru_RU"))
        }
        .frame(minHeight: 52)
        .overlay(alignment: .top) { Rectangle().fill(Palette.hairline).frame(height: 1) }
    }
}
