import Foundation
import SQLite3

enum SQLiteValue {
    case text(String)
    case integer(Int64)
}

final class SQLite {
    struct Failure: Error {
        let message: String
    }

    private let handle: OpaquePointer

    init(url: URL, readOnly: Bool) throws {
        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
        var opened: OpaquePointer?
        let status = sqlite3_open_v2(url.path, &opened, flags | SQLITE_OPEN_NOMUTEX, nil)
        guard status == SQLITE_OK, let opened else {
            if let opened { sqlite3_close(opened) }
            throw Failure(message: "SQLite open: \(status)")
        }
        handle = opened
        sqlite3_busy_timeout(handle, 40)
        try run("PRAGMA cache_size = -384")
        try run("PRAGMA mmap_size = 0")
        try run("PRAGMA temp_store = MEMORY")
    }

    deinit { sqlite3_close(handle) }

    func run(_ sql: String, _ arguments: [SQLiteValue] = []) throws {
        try query(sql, arguments) { _ in }
    }

    func query(_ sql: String, _ arguments: [SQLiteValue], row: (OpaquePointer) -> Void) throws {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK,
              let prepared else { throw failure() }
        defer { sqlite3_finalize(prepared) }
        for (index, argument) in arguments.enumerated() {
            let position = Int32(index + 1)
            let status: Int32
            switch argument {
            case .text(let value):
                status = value.withCString {
                    sqlite3_bind_text(prepared, position, $0, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
                }
            case .integer(let value):
                status = sqlite3_bind_int64(prepared, position, value)
            }
            guard status == SQLITE_OK else { throw failure() }
        }
        while true {
            switch sqlite3_step(prepared) {
            case SQLITE_ROW: row(prepared)
            case SQLITE_DONE: return
            default: throw failure()
            }
        }
    }

    static func text(_ statement: OpaquePointer, _ column: Int32) -> String {
        sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
    }

    private func failure() -> Failure {
        Failure(message: String(cString: sqlite3_errmsg(handle)))
    }
}
