import Foundation

// The app builds the widget's reading from the library the «قول فصل» screen already loaded (the widget never sees QawlQuestion).
extension TebyanBriefing {
    /// Public answers on private family matters that the library does not mark «high»: kept off widgets and the Lock Screen
    /// by id (they stay in the app). Death (q-2), inappropriate content (q-3), harassment (q-11), birth and sex (q-14),
    /// bullying (q-15), smoking (q-38), divorce (q-49).
    static let offWidgetIDs: Set<String> = ["q-2", "q-3", "q-11", "q-14", "q-15", "q-38", "q-49"]

    static func make(from questions: [QawlQuestion], english: Bool, now: Date = Date(), limit: Int = 60) -> TebyanBriefing? {
        // A lock screen is a poor place for a sensitive topic: those answers stay inside the app.
        let pool = questions
            .filter { !$0.isHighRisk && !offWidgetIDs.contains($0.id) && !$0.quickSummary.isEmpty && !$0.question.isEmpty && TebyanLink.validID($0.id) }
            .sorted { $0.id < $1.id }
        guard !pool.isEmpty else { return nil }
        let picks = pool.filter(\.isDailyPick)
        let rest = pool.filter { !$0.isDailyPick }
        let items = (picks + rest).prefix(limit).map {
            TebyanDaily(id: $0.id, question: String($0.question.prefix(160)), summary: $0.quickSummary, category: String($0.category.prefix(60)))
        }
        return TebyanBriefing(updatedAt: now, items: Array(items), english: english)
    }
}
