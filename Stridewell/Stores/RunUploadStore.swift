//
//  RunUploadStore.swift
//  Stridewell
//
//  Recorded runs that are still only on this phone. A run stays here until the
//  backend confirms it, so losing the connection never loses a run.
//

import Foundation
import UIKit

@Observable
final class RunUploadStore {

    /// Runs on this phone, newest first. They can belong to more than one athlete.
    private(set) var runs: [PendingRun] = []

    /// What the backend answered for runs uploaded since the app opened, by run id.
    private(set) var uploaded: [String: RecordedRunResponse] = [:]

    /// Goes up with every upload; screens listing runs reload when it changes.
    private(set) var uploadCount = 0

    private let files: RunFiles
    @ObservationIgnored private var uploading: Task<Void, Never>?

    init(files: RunFiles = RunFiles()) {
        self.files = files
        runs = files.pendingRuns()
    }

    func runs(for userId: String?) -> [PendingRun] {
        runs.filter { $0.userId == userId }
    }

    /// Throws when the phone could not write the run down.
    func add(_ run: PendingRun) throws {
        try files.save(run)
        runs = files.pendingRuns()
    }

    func remove(_ id: String) {
        files.removePending(id)
        runs = files.pendingRuns()
    }

    /// After an athlete deletes their account.
    func removeAll(for userId: String?) {
        for run in runs(for: userId) { files.removePending(run.id) }
        runs = files.pendingRuns()
    }

    // MARK: - Upload

    /// Sends every waiting run of the signed-in athlete. Calling it again while
    /// it works waits for the same uploads.
    func upload(apiClient: APIClient, userId: @escaping () -> String?) async {
        if let uploading { return await uploading.value }
        let task = Task { await sendAll(apiClient: apiClient, userId: userId) }
        uploading = task
        await task.value
        uploading = nil
    }

    private func sendAll(apiClient: APIClient, userId: () -> String?) async {
        // Runs can be added or saved for another athlete while this works.
        runs = files.pendingRuns()
        guard runs.contains(where: { $0.userId == userId() && $0.rejection == nil }) else { return }

        let background = UIApplication.shared.beginBackgroundTask(withName: "Upload run")
        defer { UIApplication.shared.endBackgroundTask(background) }

        var tried: Set<String> = []
        // Oldest first, and only while the same athlete is signed in.
        while let run = runs.last(where: { $0.userId == userId() && $0.rejection == nil && !tried.contains($0.id) }) {
            tried.insert(run.id)
            switch await apiClient.recordRun(run.request) {
            case .success(let response):
                uploaded[run.id] = response
                uploadCount += 1
                remove(run.id)
            case .failure(400, let message):
                // The backend will never accept this one, so it is not sent again.
                var rejected = run
                rejected.rejection = message
                try? add(rejected)
            case .failure(0, _), .failure(401, _):
                // No connection, or signed out: the others would fail too.
                return
            case .failure:
                continue
            }
        }
    }
}
