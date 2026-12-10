import OSLog

/// Every decision Hark makes goes through os_log, not print().
///
/// This is deliberate. The app this one replaces logged its suppression
/// reasons with print(), which is discarded for a Finder-launched GUI app —
/// so when an alert silently failed to fire there was no way to find out why.
///
/// Tail everything with:
///   log stream --predicate 'subsystem == "com.ameliabradley.hark"' --info
enum Log {
    static let subsystem = "com.ameliabradley.hark"

    static let scheduler = Logger(subsystem: subsystem, category: "scheduler")
    static let rules = Logger(subsystem: subsystem, category: "rules")
    static let store = Logger(subsystem: subsystem, category: "store")
    static let overlay = Logger(subsystem: subsystem, category: "overlay")
}
