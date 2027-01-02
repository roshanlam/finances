import Foundation

/// A year of made-up statements, carried in the app.
///
/// "Try it with made-up data" on the first screen shows the app working
/// without a computer to connect to. The figures are what `finances demo`
/// invents (accounts, merchants and amounts are all fictional), saved by
/// `scripts/demo_site.py` and copied into `Demo/`. Nothing here is read from
/// a real statement, and nothing is fetched.
enum Demo {
    static func answer<T: Decodable>(_ path: String, query: [String: String]) throws -> T {
        if path == "transactions" { return try decode(transactions(query)) }
        guard let url = Bundle.main.url(forResource: path, withExtension: "json", subdirectory: "Demo")
                ?? Bundle.main.url(forResource: path, withExtension: "json"),
              let data = try? Data(contentsOf: url) else { throw APIError.unreadable }
        return try decode(data)
    }

    static func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try JSONDecoder().decode(T.self, from: data) } catch { throw APIError.unreadable }
    }

    /// What the computer does for `/api/transactions`: filter, sort, one page.
    private static func transactions(_ q: [String: String]) throws -> Data {
        guard let url = Bundle.main.url(forResource: "transactions", withExtension: "json", subdirectory: "Demo")
                ?? Bundle.main.url(forResource: "transactions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let all = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { throw APIError.unreadable }
        return try transactions(q, in: all)
    }

    /// The same, over any copy of the whole list (the away view has its own).
    static func transactions(_ q: [String: String], in all: [String: Any]) throws -> Data {
        guard var rows = all["transactions"] as? [[String: Any]] else { throw APIError.unreadable }
        let nonSpend = Set(all["nonSpend"] as? [String] ?? [])
        let amount = { (t: [String: Any]) in (t["amount"] as? NSNumber)?.doubleValue ?? 0 }
        let text = { (t: [String: Any], k: String) in (t[k] as? String ?? "").lowercased() }

        if q["spendOnly"] == "true" {
            rows = rows.filter { amount($0) > 0 && !nonSpend.contains($0["category"] as? String ?? "") }
        }
        let search = (q["search"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        if !search.isEmpty {
            rows = rows.filter { text($0, "description").contains(search) || text($0, "merchant").contains(search) }
        }
        let newestFirst = (q["order"] ?? "desc") == "desc"
        rows.sort {
            let (a, b) = ($0["date"] as? String ?? "", $1["date"] as? String ?? "")
            return newestFirst ? a > b : a < b
        }
        let limit = max(1, min(Int(q["limit"] ?? "") ?? 100, 1000))
        let offset = max(0, Int(q["offset"] ?? "") ?? 0)
        let page = Array(rows.dropFirst(offset).prefix(limit))
        return try JSONSerialization.data(withJSONObject: ["transactions": page, "total": rows.count])
    }
}
