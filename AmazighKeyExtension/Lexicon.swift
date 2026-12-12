import Foundation
import SQLite3
import os

actor Lexicon {
    private struct Candidate {
        let word: String
        let score: Int
    }

    private let bundledURL: URL?
    private var bundled: SQLite?
    private var user: SQLite?
    private let log = Logger(subsystem: "com.amazighkey", category: "Lexicon")
    private let signposter = OSSignposter(subsystem: "com.amazighkey", category: "Lexicon")

    init(bundledURL: URL?) { self.bundledURL = bundledURL }

    func suggestions(for context: WordContext, fullAccess: Bool) -> [String] {
        let interval = signposter.beginInterval("Suggestions")
        defer { signposter.endInterval("Suggestions", interval) }
        let prefix = WordContext.key(context.prefix)
        let previous = WordContext.key(context.previous)
        guard prefix.count <= 48 else { return [] }
        var candidates: [String: Candidate] = [:]
        func offer(_ word: String, score: Int) {
            let key = WordContext.key(word)
            if candidates[key]?.score ?? Int.min < score {
                candidates[key] = Candidate(word: word, score: score)
            }
        }

        if bundled == nil, let bundledURL { bundled = try? SQLite(url: bundledURL, readOnly: true) }
        if !prefix.isEmpty, let bundled {
            collectDictionary(prefix, from: bundled, offer: offer)
        }
        if fullAccess, let user = userDatabase() {
            if !previous.isEmpty {
                try? user.query("""
                    SELECT next_word, count FROM bigrams
                    WHERE prev = ? ORDER BY count DESC, next LIMIT 16
                    """, [.text(previous)]) { row in
                    let word = SQLite.text(row, 0)
                    if prefix.isEmpty || WordContext.key(word).hasPrefix(prefix) {
                        offer(word, score: 2_500 + Int(sqlite3_column_int64(row, 1)))
                    }
                }
            }
            if !prefix.isEmpty {
                try? user.query("""
                    SELECT word, count FROM learned
                    WHERE key >= ? AND key < ? LIMIT 48
                    """, [.text(prefix), .text(prefix + "\u{10FFFF}")]) { row in
                    offer(SQLite.text(row, 0), score: 1_300 + Int(sqlite3_column_int64(row, 1)))
                }
            }
        }

        let ranked = candidates.values.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.word < $1.word
        }
        return ranked.prefix(3).map { candidate in
            if !context.prefix.isEmpty && context.prefix == context.prefix.uppercased()
                && context.prefix.count > 1 { return candidate.word.uppercased() }
            if context.prefix.first?.isUppercase == true {
                return candidate.word.prefix(1).uppercased() + candidate.word.dropFirst()
            }
            return candidate.word
        }
    }

    func learn(_ word: String, after previous: String) {
        let key = WordContext.key(word)
        let prior = WordContext.key(previous)
        guard !key.isEmpty, key.count <= 48,
              key.first?.isLetter == true, key.last?.isLetter == true,
              let user = userDatabase() else { return }
        do {
            try user.run("BEGIN IMMEDIATE")
            do {
                try user.run("""
                    INSERT INTO learned VALUES (?, ?, 1)
                    ON CONFLICT(key) DO UPDATE SET count = min(count + 1, 1000000)
                    """, [.text(key), .text(key)])
                if !prior.isEmpty, prior.count <= 48 {
                    try user.run("""
                        INSERT INTO bigrams VALUES (?, ?, ?, 1)
                        ON CONFLICT(prev, next) DO UPDATE SET count = min(count + 1, 1000000)
                        """, [.text(prior), .text(key), .text(key)])
                }
                try user.run("COMMIT")
            } catch {
                try? user.run("ROLLBACK")
                throw error
            }
        } catch {
            log.error("Échec de l’écriture de l’apprentissage")
        }
    }

    func releaseMemory() {
        bundled = nil
        user = nil
    }

    private func userDatabase() -> SQLite? {
        if let user { return user }
        do {
            let url = try SharedContainer.directory("Lexicon").appendingPathComponent("user.sqlite")
            let database = try SQLite(url: url, readOnly: false)
            try database.run("PRAGMA journal_mode = WAL")
            try database.run("""
                CREATE TABLE IF NOT EXISTS learned(
                    key TEXT PRIMARY KEY, word TEXT NOT NULL, count INTEGER NOT NULL
                ) WITHOUT ROWID
                """)
            try database.run("""
                CREATE TABLE IF NOT EXISTS bigrams(
                    prev TEXT NOT NULL, next TEXT NOT NULL, next_word TEXT NOT NULL,
                    count INTEGER NOT NULL, PRIMARY KEY(prev, next)
                ) WITHOUT ROWID
                """)
            try database.run("""
                CREATE INDEX IF NOT EXISTS bigram_rank ON bigrams(prev, count DESC, next)
                """)
            user = database
            return database
        } catch {
            log.error("Base utilisateur inaccessible")
            return nil
        }
    }

    private func collectDictionary(
        _ prefix: String, from db: SQLite, offer: (String, Int) -> Void
    ) {
        // The per-language prefix table limits rows for common one-letter prefixes.
        try? db.query("""
            SELECT w.word, w.frequency FROM prefixes p
            JOIN words w ON w.key = p.key AND w.lang = p.lang
            WHERE p.prefix = ?
            """, [.text(String(prefix.prefix(12)))]) { row in
            let word = SQLite.text(row, 0)
            if WordContext.key(word).hasPrefix(prefix) {
                offer(word, 600 + Self.weight(row))
            }
        }
        if prefix.count > 12 {
            try? db.query("SELECT word, frequency FROM words WHERE key >= ? AND key < ? LIMIT 24",
                          [.text(prefix), .text(prefix + "\u{10FFFF}")]) { row in
                offer(SQLite.text(row, 0), 600 + Self.weight(row))
            }
        }
        guard (3...24).contains(prefix.count) else { return }
        let characters = Array(prefix)
        var signatures: Set<String> = [prefix]
        for index in characters.indices {
            var removed = characters
            removed.remove(at: index)
            signatures.insert(String(removed))
        }
        let ordered = signatures.sorted()
        let parameters = Array(repeating: "?", count: ordered.count).joined(separator: ",")
        for lang in ["fr", "en", "kab"] {
            try? db.query("""
                SELECT w.word, e.frequency FROM edits e
                JOIN words w ON w.key = e.key AND w.lang = e.lang
                WHERE e.signature IN (\(parameters)) AND e.lang = ?
                LIMIT 32
                """, ordered.map(SQLiteValue.text) + [.text(lang)]) { row in
                let word = SQLite.text(row, 0)
                if Self.isOneEdit(characters, Array(WordContext.key(word))) {
                    offer(word, 360 + Self.weight(row))
                }
            }
        }
    }

    private static func weight(_ row: OpaquePointer) -> Int {
        let count = max(0, Double(sqlite3_column_int64(row, 1)))
        return min(500, Int(log2(count + 1) * 25))
    }

    private static func isOneEdit(_ lhs: [Character], _ rhs: [Character]) -> Bool {
        if lhs.count == rhs.count {
            let mismatch = lhs.indices.filter { lhs[$0] != rhs[$0] }
            if mismatch.count == 1 { return true }
            guard mismatch.count == 2 else { return false }
            let first = mismatch[0]
            let second = mismatch[1]
            return second == first + 1 && lhs[first] == rhs[second] && lhs[second] == rhs[first]
        }
        guard abs(lhs.count - rhs.count) == 1 else { return false }
        let shorter = lhs.count < rhs.count ? lhs : rhs
        let longer = lhs.count < rhs.count ? rhs : lhs
        let offset = shorter.indices.first { shorter[$0] != longer[$0] } ?? shorter.count
        return shorter.dropFirst(offset).elementsEqual(longer.dropFirst(offset + 1))
    }
}
