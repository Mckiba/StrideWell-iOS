//
//  RunFiles.swift
//  Stridewell
//
//  Recorded runs on disk: the one being recorded, written as it happens, and
//  finished runs waiting to upload.
//

import Foundation

/// A finished run on this phone that the backend has not confirmed yet.
nonisolated struct PendingRun: Codable, Equatable, Identifiable, Sendable {
    let userId: String
    let title: String
    let polyline: String
    let request: RecordedRunRequest
    /// Set when the backend refused the run. It is not sent again.
    var rejection: String?

    var id: String { request.id }
}

/// The route being followed, kept beside the run it belongs to.
nonisolated struct FollowedRoute: Codable, Equatable, Sendable {
    let runId: UUID
    let route: PlannedRoute
    /// Seconds since the start of the run.
    let since: Double
}

nonisolated struct RunFiles: Sendable {

    let directory: URL

    init(directory: URL = URL.applicationSupportDirectory.appending(path: "RecordedRuns")) {
        self.directory = directory
    }

    private var activeFile: URL { directory.appending(path: "active.run") }
    private var routeFile: URL { directory.appending(path: "active-route.json") }
    private var pendingDirectory: URL { directory.appending(path: "Pending") }

    /// Readable and writable while the phone is locked, once it has been
    /// unlocked since it was switched on.
    private static let protection: [FileAttributeKey: Any] = [
        .protectionKey: FileProtectionType.completeUntilFirstUserAuthentication
    ]

    // MARK: - The run being recorded

    /// Starts the file for a new run, replacing any earlier one.
    func startRun(_ session: RunSession) throws -> RunFileWriter {
        try makeDirectory(directory)
        var header = try JSONEncoder().encode(session)
        header.append(UInt8(ascii: "\n"))
        guard FileManager.default.createFile(atPath: activeFile.path, contents: header,
                                             attributes: Self.protection) else {
            throw CocoaError(.fileWriteUnknown)
        }
        removeRoute()
        return try RunFileWriter(url: activeFile)
    }

    /// The run left behind by a closed app, and a way to carry on writing it.
    func unfinishedRun() -> (session: RunSession, events: [RunEvent])? {
        guard let data = try? Data(contentsOf: activeFile) else { return nil }
        let text = String(decoding: data, as: UTF8.self)
        var lines = text.split(separator: "\n", omittingEmptySubsequences: true)[...]
        guard let header = lines.popFirst(),
              let session = try? JSONDecoder().decode(RunSession.self, from: Data(header.utf8)) else { return nil }
        // The last line may have been cut short. Without its line break it
        // could still read as a valid but wrong number.
        if !text.hasSuffix("\n") { lines = lines.dropLast() }
        return (session, lines.compactMap { RunEvent(line: $0) })
    }

    func continueRun() throws -> RunFileWriter {
        try RunFileWriter(url: activeFile, startOnNewLine: true)
    }

    func removeActiveRun() {
        try? FileManager.default.removeItem(at: activeFile)
        removeRoute()
    }

    // MARK: - The route being followed

    func saveRoute(_ route: FollowedRoute) {
        try? JSONEncoder().encode(route).write(
            to: routeFile, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func route(for session: RunSession) -> FollowedRoute? {
        guard let data = try? Data(contentsOf: routeFile),
              let route = try? JSONDecoder().decode(FollowedRoute.self, from: data) else { return nil }
        return route.runId == session.id ? route : nil
    }

    func removeRoute() {
        try? FileManager.default.removeItem(at: routeFile)
    }

    // MARK: - Runs waiting to upload

    func pendingRuns() -> [PendingRun] {
        let files = (try? FileManager.default.contentsOfDirectory(at: pendingDirectory,
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files
            .filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(PendingRun.self, from: Data(contentsOf: $0)) }
            .sorted { $0.request.started_at > $1.request.started_at }
    }

    func save(_ run: PendingRun) throws {
        try makeDirectory(pendingDirectory)
        try JSONEncoder().encode(run).write(
            to: pendingFile(run.id),
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        )
    }

    func removePending(_ id: String) {
        try? FileManager.default.removeItem(at: pendingFile(id))
    }

    private func pendingFile(_ id: String) -> URL {
        pendingDirectory.appending(path: "\(id).json")
    }

    private func makeDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true,
                                                attributes: Self.protection)
    }
}

// MARK: - Writer

/// Appends events to the active run's file.
nonisolated final class RunFileWriter {

    private let handle: FileHandle

    init(url: URL, startOnNewLine: Bool = false) throws {
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        // Ends a line that was cut short, so the next one stays readable.
        if startOnNewLine { try handle.write(contentsOf: Data("\n".utf8)) }
    }

    deinit {
        try? handle.close()
    }

    func append(_ event: RunEvent) throws {
        try handle.write(contentsOf: Data((event.line + "\n").utf8))
    }

    /// Pushes everything written so far to the disk itself.
    func sync() {
        try? handle.synchronize()
    }
}
