/// What programs want to put on the clipboard. Any output can ask, and as often as it likes.
struct CopyOffers {
    struct Offer: Identifiable, Equatable {
        let id: Int
        let text: String
    }

    /// The newest one, until the user has answered it.
    private(set) var current: Offer?
    private var count = 0
    /// Answered texts and until when they are not asked about again.
    private var answered: [String: ContinuousClock.Instant] = [:]

    /// A text that keeps coming within this time stays away.
    static let pause = Duration.seconds(5)

    mutating func receive(_ text: String, at now: ContinuousClock.Instant = .now) {
        answered = answered.filter { $0.value > now }
        if answered[text] != nil {
            answered[text] = now + Self.pause
            return
        }
        guard text != current?.text else { return }
        count += 1
        current = Offer(id: count, text: text)
    }

    /// A newer offer stays: the user has not seen it yet.
    mutating func answer(_ offer: Offer, copied: Bool, at now: ContinuousClock.Instant = .now) {
        // The clipboard holds this one now, so any other is worth asking about again.
        if copied { answered = [:] }
        answered[offer.text] = now + Self.pause
        if current == offer { current = nil }
    }

    mutating func clear() { current = nil }
}
