import Foundation

/// Evidence is restricted to URLs first seen while a project is in focus.
/// Time only accrues across consecutive samples in the same project, and
/// closed tabs immediately lose their in-memory evidence.
public struct TabFocusTracker {
    private struct Sample {
        var urls: Set<URL>
        var project: String?
        var date: Date
    }

    private var last: Sample?
    private var evidence: [URL: [String: TimeInterval]] = [:]

    public init() {}

    public mutating func observe(urls: Set<URL>, focusedProject: String?, at time: Date) {
        defer { last = Sample(urls: urls, project: focusedProject, date: time) }
        evidence = evidence.filter { urls.contains($0.key) }
        guard let prior = last, let project = focusedProject else { return }
        for url in urls.subtracting(prior.urls) {
            evidence[url, default: [:]][project] = 0
        }
        guard prior.project == project else { return }
        // Don't count sleep, foreground transitions, or long stalls as evidence.
        let interval = time.timeIntervalSince(prior.date)
        guard (0...15).contains(interval) else { return }
        for url in urls.intersection(prior.urls) {
            guard let seconds = evidence[url]?[project] else { continue }
            evidence[url, default: [:]][project] = min(120, seconds + interval)
        }
    }

    public func seconds(for url: URL, project: String) -> TimeInterval {
        evidence[url]?[project] ?? 0
    }

    public func localPorts(for project: String) -> Set<Int> {
        Set(evidence.compactMap { url, projects -> Int? in
            guard let seconds = projects[project], seconds >= 8,
                  let host = url.host?.lowercased(),
                  ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else { return nil }
            return url.port
        })
    }
}
