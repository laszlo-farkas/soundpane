import Foundation

enum VersionCompare {
    /// `1.0.10` is newer than `1.0.9`; optional leading `v` on tags is stripped elsewhere.
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        let left = parts(candidate)
        let right = parts(installed)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let lhs = index < left.count ? left[index] : 0
            let rhs = index < right.count ? right[index] : 0
            if lhs != rhs { return lhs > rhs }
        }
        return false
    }

    private static func parts(_ version: String) -> [Int] {
        version.split(separator: ".").map { part in
            Int(part.filter(\.isNumber)) ?? 0
        }
    }
}