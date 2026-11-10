import Foundation
import Testing
@testable import LifeOS

@MainActor struct MedicalTests {
    @Test func rowsDecode() throws {
        let v = try Wire.decode([MedVisit].self, from: Data("""
        {"data": [{"id": "v", "person_id": "p", "person_name": "Я", "provider_id": null, "provider_name": null,
          "date": "2026-10-28", "reason": "Осмотр", "outcome": "", "follow_up": "2026-11-14",
          "follow_up_task_id": null}], "count": 1}
        """.utf8))
        #expect(v.first?.followUp == "2026-11-14")
        let r = try Wire.decode([MedRecord].self, from: Data("""
        {"data": [{"id": "r", "person_id": "p", "person_name": "Я", "visit_id": null, "date": "2026-10-30",
          "kind": "lab", "title": "ОАК", "note": "", "files": 2}]}
        """.utf8))
        #expect(r.first?.files == 2)
        let up = try Wire.decode(FileUpload.self, from: Data("""
        {"data": {"file": {"id": "f", "parent_kind": "medical_record", "parent_id": "r", "name": "a.pdf",
          "content_type": "application/pdf", "bytes": 1024, "status": "pending", "created_at": "x"},
          "upload": {"url": "https://s3.example/x", "headers": {"Content-Type": "application/pdf",
            "Cache-Control": "private"}}}}
        """.utf8))
        #expect(up.upload.headers["Content-Type"] == "application/pdf")
        #expect(up.file.status == "pending")
    }

    @Test func soonTakesFollowUpsAndEndingMedications() {
        var s = MedicalModel.demoSnapshot
        let soon = MedicalModel.soon(s, today: "2026-11-09")
        #expect(soon.map(\.id) == ["x1", "m1"])
        #expect(soon[0].title == "Повторный прием: Плановый осмотр")
        // Past follow-ups and far ends stay out.
        #expect(MedicalModel.soon(s, today: "2026-11-15").map(\.id) == ["m1"])
        s.medications[0] = MedMedication(id: "m1", personId: "p1", personName: nil, name: "D", dose: "", schedule: "",
                                         startDate: nil, endDate: "2027-01-01", endTaskId: nil, note: "")
        #expect(MedicalModel.soon(s, today: "2026-11-15").isEmpty)
    }

    @Test func currentAndFilter() {
        let m = MedicalModel.demoSnapshot.medications[0]
        #expect(MedicalModel.current(m, today: "2026-11-09"))
        #expect(!MedicalModel.current(m, today: "2026-11-21"))
        #expect(!MedicalModel.current(m, today: "2026-10-01"))
        let mine = MedicalModel.demoSnapshot.of("p2")
        #expect(mine.visits.map(\.id) == ["x2"])
        #expect(mine.medications.isEmpty)
        #expect(mine.people.count == 2)
    }

    @Test func words() {
        #expect(MedicalModel.kindTitle("discharge") == "Выписка")
        #expect(MedicalModel.size(182_000) == "177 КБ")
        #expect(MedicalModel.size(2_516_582) == "2,4 МБ")
        #expect(MedicalModel.safeName("ОАК 28.10", type: "application/pdf") == "ОАК 28.10.pdf")
        #expect(MedicalModel.safeName("scan.JPG", type: "image/jpeg") == "scan.JPG")
        #expect(MedicalModel.safeName("a/b", type: "image/png") == "a_b.png")
        #expect(MedicalModel.medNote(MedicalModel.demoSnapshot.medications[0], today: "2026-11-09")
                == "1 капсула · утром · до 20 нояб.")
    }
}
