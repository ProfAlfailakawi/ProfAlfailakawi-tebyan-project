import Foundation

// The app builds the widget's reading from the library the «قول فصل» screen already loaded (the widget never sees QawlQuestion).
extension TebyanBriefing {
    static func make(from questions: [QawlQuestion], english: Bool, now: Date = Date(), limit: Int = 14) -> TebyanBriefing? {
        // A lock screen is a poor place for a sensitive topic: those answers stay inside the app.
        let pool = questions
            .filter { !$0.isHighRisk && !$0.quickSummary.isEmpty && !$0.question.isEmpty && TebyanLink.validID($0.id) }
            .sorted { $0.id < $1.id }
        guard !pool.isEmpty else { return nil }
        let picks = pool.filter(\.isDailyPick)
        let rest = pool.filter { !$0.isDailyPick }
        let items = (picks + rest).prefix(limit).map {
            TebyanDaily(id: $0.id, question: String($0.question.prefix(160)), summary: String($0.quickSummary.prefix(220)), category: String($0.category.prefix(60)))
        }
        return TebyanBriefing(updatedAt: now, items: Array(items), english: english)
    }
}
