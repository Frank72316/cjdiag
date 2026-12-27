package cjdiag

/** A catalog candidate. Scores are relative to this call, not probabilities. */
public class SignatureHit {
    SignatureHit(public let id: String, public let owner: String, public let declaration: String,
                 public let baselineRank: Int64, public let arityScore: Int64, public let labelScore: Int64,
                 public let typeScore: Int64, public let prefixScore: Int64) {}

    public prop score: Int64 {
        get() { arityScore + labelScore + typeScore + prefixScore }
    }

    func betterThan(other: SignatureHit): Bool {
        if (score != other.score) { return score > other.score }
        // Baseline positions are 1..3. Zero denotes a new candidate.
        baselineRank > 0 && (other.baselineRank == 0 || baselineRank < other.baselineRank)
    }
}

/** One matched call. The location is the original diagnostic's one-based cjc coordinate. */
public class SignatureEvidence {
    SignatureEvidence(public let line: Int64, public let column: Int64, public let owner: String,
                      public let member: String, public let kind: String, public let hits: Array<SignatureHit>) {}
}

/** An explanation contains document IDs, locations and match metadata, without the input program. */
public class SignatureReport {
    SignatureReport(public let ids: Array<String>, public let useOwner: Bool,
                    public let evidence: Array<SignatureEvidence>, public let fallbackReason: String) {}

    public prop mode: String {
        get() { if (evidence.isEmpty()) { "baseline" } else { "signature" } }
    }
}
