import Testing
@testable import MedicineCore

struct SpokenMedTests {
    private func read(_ s: String) -> SpokenMed { .read(s) }

    @Test func fullSentence() {
        let m = read("Thuốc ho uống 3 ngày, sáng 1 viên, tối 1 viên, sau ăn")
        #expect(m == SpokenMed(name: "Thuốc ho", slots: [.sang, .toi], doses: [.sang: 1, .toi: 1], days: 3, note: "Sau ăn"))
        #expect(!m.missingDose)
    }

    /// Câu người dùng nêu, đúng như bộ của Apple trả về ("02 liều"): thiếu số viên thì phải hỏi.
    @Test func missingPillsIsAskedNotGuessed() {
        let m = read("Thuốc ho uống 3 ngày mỗi ngày 02 liều sáng chiều sau ăn")
        #expect(m.name == "Thuốc ho" && m.days == 3 && m.note == "Sau ăn")
        #expect(m.slots == [.sang, .toi] && m.doses.isEmpty && m.missingDose && m.warnings.isEmpty)
    }

    @Test func numbersInWords() {
        let m = read("kháng sinh uống bảy ngày sáng một viên tối hai viên")
        #expect(m == SpokenMed(name: "Kháng sinh", slots: [.sang, .toi], doses: [.sang: 1, .toi: 2], days: 7))
        #expect(read("sáng một viên uống hai mươi mốt ngày").days == 21)
        #expect(read("sáng một viên uống mười lăm ngày").days == 15)
    }

    @Test(arguments: [
        ("sáng 1 viên trưa 1 viên tối 2 viên", [Slot.sang: 1, .trua: 1, .toi: 2]),
        ("1 viên buổi sáng 2 viên buổi tối", [.sang: 1, .toi: 2]),
        ("sáng và trưa 1 viên, tối 2 viên", [.sang: 1, .trua: 1, .toi: 2]),
        ("mỗi lần 2 viên sáng và tối", [.sang: 2, .toi: 2]),
        ("ngày 2 lần mỗi lần 1 viên sáng tối", [.sang: 1, .toi: 1]),
        ("ngày uống 3 lần, mỗi lần 1 viên", [.sang: 1, .trua: 1, .toi: 1]),
        ("uống 1 viên buổi sáng và buổi tối", [.sang: 1, .toi: 1]),
        ("mỗi ngày 1 viên buổi trưa", [.trua: 1]),
        ("uống buổi tối trước khi đi ngủ 1 viên", [.toi: 1]),
        ("8 giờ sáng 1 viên", [.sang: 1]),
        ("uống 5 ngày 1 viên buổi sáng", [.sang: 1]),
    ])
    func doses(_ s: String, _ expected: [Slot: Int]) {
        let m = read(s)
        #expect(m.doses == expected && m.slots == Set(expected.keys) && m.warnings.isEmpty)
    }

    /// Không chắc số viên nào của cữ nào thì để trống.
    @Test(arguments: [
        "mỗi ngày 2 viên sáng tối", "sáng 1 viên 2 viên tối", "sáng 1 viên sáng 2 viên", "sáng 1 viên tối", "sáng 10 viên",
        "1 viên sáng 2 viên",
    ])
    func unclearDosesAreAsked(_ s: String) { #expect(read(s).missingDose) }

    /// Điều app không làm đúng được: báo và không điền cữ nào.
    @Test(arguments: [
        "mỗi lần nửa viên ngày 2 lần sáng và tối", "sáng 1 viên rưỡi", "sáng 1,5 viên", "sáng 1/2 viên", "sáng rưỡi viên",
        "2 ngày 1 lần sáng 1 viên", "uống cách ngày sáng 1 viên", "mỗi tuần 1 lần sáng 1 viên", "hai ngày uống một lần sáng một viên",
        "sáng 5 ml", "thuốc ho sáng 1 muỗng",
        "sáng 1 viên à không 2 viên", "sáng 1 viên không uống buổi trưa", "sáng 1 viên trưa không uống", "sáng 1 viên tối thì nghỉ",
        "khi nào sốt thì uống 1 viên sáng", "khi đau uống 1 viên buổi tối",
        "sáng 1 viên chiều 1 viên tối 1 viên", "ngày 4 lần mỗi lần 1 viên",
        "thuốc ho sáng 1 viên thuốc sốt tối 2 viên", "ba ngày đầu sáng 2 viên các ngày sau sáng 1 viên",
        "sáng 2 viên trong 3 ngày sau đó 1 viên", "cứ mỗi 8 tiếng uống 1 viên", "sáng 1 đến 2 viên", "sáng 1-2 viên",
        "sáng thứ hai 1 viên",
    ])
    func unsupportedIsNeverFilledIn(_ s: String) {
        let m = read(s)
        #expect(m.slots.isEmpty && m.doses.isEmpty && !m.warnings.isEmpty)
    }

    @Test func timesPerDayMismatch() {
        #expect(read("ngày 3 lần sáng 1 viên tối 1 viên").warnings.count == 1)
        let m = read("thuốc dạ dày ngày 2 lần")
        #expect(m.slots.isEmpty && m.warnings.count == 1)
        #expect(read("sáng 1 viên tối đa 4 viên").slots == [.sang])
    }

    @Test(arguments: [
        ("uống 1 tuần sáng 1 viên", 7), ("uống trong 1 tháng", 30), ("uống nửa tháng", 15), ("uống 2 tuần", 14),
        ("uống 3 ngày mỗi ngày 2 lần", 3), ("trong mười ngày", 10),
    ])
    func days(_ s: String, _ n: Int) { #expect(read(s).days == n) }

    @Test(arguments: [
        "1 ngày 2 lần", "sau 3 ngày tái khám", "ngày 3 tháng 10", "uống 3 ngày rồi uống 5 ngày", "sáng 1 viên", "uống 0 ngày",
        "uống 900 ngày",
    ])
    func noDays(_ s: String) { #expect(read(s).days == nil) }

    @Test(arguments: [
        ("sáng 1 viên sau khi ăn", "Sau ăn"), ("sau ăn no", "Sau ăn"), ("uống trước ăn 30 phút", "Trước ăn 30 phút"),
        ("trong bữa ăn", "Trong bữa ăn"), ("lúc bụng đói", "Lúc bụng đói"), ("tối 1 viên trước khi đi ngủ", "Trước khi ngủ"),
        ("uống sau bữa ăn sáng", "Sau ăn"), ("trước ăn ba mươi phút", "Trước ăn 30 phút"),
    ])
    func notes(_ s: String, _ note: String) { #expect(read(s).note == note) }

    /// Hai lời dặn trái nhau thì không chọn hộ.
    @Test func conflictingNotes() { #expect(read("sáng trước ăn tối sau ăn").note == nil) }

    @Test(arguments: [
        ("thuốc huyết áp sáng 1 viên", "Thuốc huyết áp"), ("Paracetamol 500 mg sáng 1 viên", "Paracetamol"),
        ("vitamin c mỗi sáng 1 viên", "Vitamin c"), ("tôi uống thuốc ho 3 ngày", "Thuốc ho"),
        ("Amlodipin 50mg sáng 1 viên", "Amlodipin"), ("thuốc đau dạ dày uống trước ăn", "Thuốc đau dạ dày"),
        ("bác sĩ dặn uống thuốc mỡ máu buổi tối 1 viên", "Thuốc mỡ máu"), ("canxi", "Canxi"),
    ])
    func names(_ s: String, _ name: String) { #expect(read(s).name == name) }

    @Test(arguments: ["sáng 1 viên", "uống thuốc sáng 1 viên", "", "   ", "mỗi ngày 2 lần", "1 viên buổi sáng"])
    func noName(_ s: String) { #expect(read(s).name == nil) }

    @Test func silence() { #expect(read(" ").isEmpty && !read("sáng 1 viên").isEmpty && !read("sáng nửa viên").isEmpty) }

    @Test func pillsNeeded() { #expect(SpokenMed.pillsNeeded(days: 3, doses: [.sang: 1, .toi: 2]) == 9) }
}

struct DictationTests {
    private func text(_ updates: [(String, Bool)]) -> String {
        var d = Dictation()
        for (s, end) in updates { d.update(s, endsUtterance: end) }
        return d.text
    }

    @Test func growingSentenceIsReplaced() {
        #expect(text([("Thuốc", false), ("Thuốc ho", false), ("Thuốc ho uống 3 ngày", true)]) == "Thuốc ho uống 3 ngày")
    }

    @Test func pauseKeepsTheFirstPart() {
        #expect(text([("Thuốc ho uống 3 ngày", true), ("Sáng", false), ("Sáng 1 viên", true)]) == "Thuốc ho uống 3 ngày Sáng 1 viên")
        // Bắt đầu lại mà không báo chốt câu.
        #expect(text([("Thuốc ho uống 3 ngày", false), ("Sáng", false), ("Sáng 1 viên", false)]) == "Thuốc ho uống 3 ngày Sáng 1 viên")
    }

    /// Bản cuối gồm cả câu, hoặc rỗng, thì không được lặp hay mất chữ.
    @Test func finalResult() {
        #expect(text([("Thuốc ho uống 3 ngày", true), ("Thuốc ho uống 3 ngày sáng 1 viên", true)]) == "Thuốc ho uống 3 ngày sáng 1 viên")
        #expect(text([("Thuốc ho", true), ("", true)]) == "Thuốc ho")
    }
}
