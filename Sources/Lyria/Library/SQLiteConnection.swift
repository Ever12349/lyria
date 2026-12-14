import Foundation
import SQLite3

enum SQLValue {
    case text(String)
    case int(Int64)
    case double(Double)
    case blob(Data)
    case null
}

final class SQLiteConnection: @unchecked Sendable {
    private var handle: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    deinit {
        if let handle {
            sqlite3_close(handle)
        }
    }

    func open(path: String) throws {
        if handle != nil { return }
        var opened: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let result = path.withCString { pointer in
            sqlite3_open_v2(pointer, &opened, flags, nil)
        }
        guard result == SQLITE_OK, let opened else {
            throw SQLiteError(message: "无法打开我的音乐数据库")
        }
        handle = opened
        try run("PRAGMA journal_mode = WAL")
        try run("PRAGMA foreign_keys = ON")
        try run("PRAGMA busy_timeout = 5000")
    }

    func migrate() throws {
        var version = try userVersion()
        if version < 1 {
            try exec(Schema.v1)
            try exec("PRAGMA user_version = 1")
            version = 1
        }
        if version < 2 {
            try exec(Schema.v2)
            try exec("PRAGMA user_version = 2")
            version = 2
        }
        if version < 3 {
            // Once. A later launch sees user_version 3 and does not wipe again.
            try transaction {
                try exec(Schema.v3)
                try exec("PRAGMA user_version = 3")
            }
            version = 3
        }
        if version < 4 {
            try transaction {
                try exec(Schema.v4)
                try exec("PRAGMA user_version = 4")
            }
            version = 4
        }
        if version < 5 {
            try transaction {
                try exec(Schema.v5)
                try exec("PRAGMA user_version = 5")
            }
        }
    }

    func exec(_ sql: String) throws {
        guard let handle else { throw SQLiteError(message: "数据库还没有打开") }
        var errorMessage: UnsafeMutablePointer<CChar>?
        let result = sqlite3_exec(handle, sql, nil, nil, &errorMessage)
        guard result == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? "SQL 失败"
            sqlite3_free(errorMessage)
            throw SQLiteError(message: message)
        }
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try run("BEGIN IMMEDIATE")
        do {
            let value = try body()
            try run("COMMIT")
            return value
        } catch {
            sqlite3_exec(handle, "ROLLBACK", nil, nil, nil)
            throw error
        }
    }

    func run(_ sql: String, _ values: [SQLValue] = [], _ row: ((OpaquePointer) throws -> Void)? = nil) throws {
        guard let handle else { throw SQLiteError(message: "数据库还没有打开") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw SQLiteError(message: String(cString: sqlite3_errmsg(handle)))
        }
        defer { sqlite3_finalize(statement) }
        for (offset, value) in values.enumerated() {
            try bind(statement, Int32(offset + 1), value)
        }
        while true {
            let result = sqlite3_step(statement)
            if result == SQLITE_ROW {
                try row?(statement)
            } else if result == SQLITE_DONE {
                return
            } else {
                throw SQLiteError(message: String(cString: sqlite3_errmsg(handle)))
            }
        }
    }

    static func text(_ statement: OpaquePointer, _ index: Int32) -> String {
        guard let pointer = sqlite3_column_text(statement, index) else { return "" }
        return String(cString: pointer)
    }

    static func optionalText(_ statement: OpaquePointer, _ index: Int32) -> String? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        let value = text(statement, index)
        return value
    }

    static func optionalDouble(_ statement: OpaquePointer, _ index: Int32) -> Double? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        let value = sqlite3_column_double(statement, index)
        return value.isFinite ? value : nil
    }

    static func blob(_ statement: OpaquePointer, _ index: Int32) -> Data? {
        if sqlite3_column_type(statement, index) == SQLITE_NULL { return nil }
        guard let pointer = sqlite3_column_blob(statement, index) else { return nil }
        let count = Int(sqlite3_column_bytes(statement, index))
        return Data(bytes: pointer, count: count)
    }

    private func bind(_ statement: OpaquePointer, _ index: Int32, _ value: SQLValue) throws {
        let result: Int32
        switch value {
        case .null:
            result = sqlite3_bind_null(statement, index)
        case .int(let int):
            result = sqlite3_bind_int64(statement, index, int)
        case .double(let value):
            result = sqlite3_bind_double(statement, index, value)
        case .text(let text):
            result = text.withCString { pointer in
                sqlite3_bind_text(statement, index, pointer, -1, transient)
            }
        case .blob(let data):
            result = data.withUnsafeBytes { buffer in
                sqlite3_bind_blob(
                    statement,
                    index,
                    buffer.baseAddress,
                    Int32(buffer.count),
                    transient
                )
            }
        }
        guard result == SQLITE_OK else {
            throw SQLiteError(message: "写入数据库参数失败")
        }
    }

    private func userVersion() throws -> Int64 {
        var version: Int64 = 0
        try run("PRAGMA user_version") { statement in
            version = sqlite3_column_int64(statement, 0)
        }
        return version
    }
}

struct SQLiteError: Error, CustomStringConvertible {
    var message: String
    var description: String { message }
}
