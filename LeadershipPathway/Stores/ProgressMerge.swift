import Foundation

extension ProgressSnapshot {
    /// Combines the progress on this device with the progress saved in iCloud.
    ///
    /// `base` is the version both sides last agreed on. Anything one side added since then is kept,
    /// and anything one side removed since then (a passage marked unread, a reset) is removed, so
    /// two devices used in turn, or at the same time, never wipe out each other's work. When both
    /// sides changed the same value differently, the more generous answer wins: the earlier
    /// completion date and the higher memory score. Otherwise this device wins.
    static func merge(base: ProgressSnapshot, local: ProgressSnapshot, remote: ProgressSnapshot) -> ProgressSnapshot {
        var merged = ProgressSnapshot()
        merged.completedPassages = mergeSet(base.completedPassages, local.completedPassages, remote.completedPassages)
        merged.dayCompletionDates = mergeDictionary(base.dayCompletionDates, local.dayCompletionDates,
                                                    remote.dayCompletionDates) { min($0, $1) }
        merged.notes = mergeDictionary(base.notes, local.notes, remote.notes) { mine, _ in mine }
        merged.startDate = mergeValue(base.startDate, local.startDate, remote.startDate) { mine, _ in mine }
        merged.memoryPracticeDays = mergeDictionary(base.memoryPracticeDays, local.memoryPracticeDays,
                                                    remote.memoryPracticeDays) { mine, _ in mine }
        merged.memoryBestScores = mergeDictionary(base.memoryBestScores, local.memoryBestScores,
                                                  remote.memoryBestScores) { max($0, $1) }
        merged.knowingGodRead = mergeSet(base.knowingGodRead, local.knowingGodRead, remote.knowingGodRead)
        return merged
    }

    /// Kept when both sides have it, added when either side added it, gone when either side removed it.
    private static func mergeSet<Element: Hashable>(_ base: Set<Element>, _ local: Set<Element>,
                                                    _ remote: Set<Element>) -> Set<Element> {
        local.intersection(remote)
            .union(local.subtracting(base))
            .union(remote.subtracting(base))
    }

    private static func mergeDictionary<Key: Hashable, Value: Equatable>(
        _ base: [Key: Value], _ local: [Key: Value], _ remote: [Key: Value],
        conflict: (Value, Value) -> Value
    ) -> [Key: Value] {
        var merged: [Key: Value] = [:]
        for key in Set(base.keys).union(local.keys).union(remote.keys) {
            merged[key] = mergeValue(base[key], local[key], remote[key], conflict: conflict)
        }
        return merged
    }

    private static func mergeValue<Value: Equatable>(_ base: Value?, _ local: Value?, _ remote: Value?,
                                                     conflict: (Value, Value) -> Value) -> Value? {
        if local == remote { return local }
        if local == base { return remote }
        if remote == base { return local }
        // Both sides changed it. Keep a value rather than lose one.
        if let local, let remote { return conflict(local, remote) }
        return local ?? remote
    }
}
