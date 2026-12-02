import Foundation

// The delegate of the background download session. It is NOT tied to the main actor: iOS calls it on its own
// queue, also when the app was started just to deliver finished songs. It puts each finished song into the
// DownloadStore right inside the callback (the temporary file is deleted as soon as the callback returns), then
// tells the model what happened. Logs only counts and error codes.
final class DownloadSessionDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let store: DownloadStore
    private let lock = NSLock()
    private var stored = Set<Int>()                       // task numbers whose file was stored
    private var eventsDone = false                        // the system said "that was all" before anyone asked
    private var eventWaiters: [CheckedContinuation<Void, Never>] = []
    private var resultHandler: (@Sendable (DownloadTaskInfo?, Bool, Int) -> Void)?

    init(store: DownloadStore) {
        self.store = store
    }

    // Called once for each ended task: its info, whether the song was stored, and an error or HTTP code (0 = none).
    // A cancelled task reports code NSURLErrorCancelled.
    func setResultHandler(_ handler: @escaping @Sendable (DownloadTaskInfo?, Bool, Int) -> Void) {
        lock.lock()
        resultHandler = handler
        lock.unlock()
    }

    // Waits until the system has delivered everything for the background session.
    func waitForEvents() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            lock.lock()
            if eventsDone {
                eventsDone = false
                lock.unlock()
                continuation.resume()
                return
            }
            eventWaiters.append(continuation)
            lock.unlock()
        }
    }

    // MARK: URLSession callbacks

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let info = DownloadTaskInfo.decode(downloadTask.taskDescription),
              let status = (downloadTask.response as? HTTPURLResponse)?.statusCode,
              DownloadQueue.isSuccess(status: status) else { return }
        // Must happen now: the temporary file disappears when this method returns.
        let ok = store.store(trackKey: info.trackKey, variantTag: info.variantTag,
                             fileExtension: info.fileExtension, from: location, keepSource: false)
        if ok {
            lock.lock()
            stored.insert(downloadTask.taskIdentifier)
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let wasStored = stored.remove(task.taskIdentifier) != nil
        let handler = resultHandler
        lock.unlock()
        var code = 0
        if let error = error {
            code = (error as NSError).code
        } else if !wasStored {
            code = (task.response as? HTTPURLResponse)?.statusCode ?? -1
        }
        handler?(DownloadTaskInfo.decode(task.taskDescription), wasStored, code)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.lock()
        let waiting = eventWaiters
        eventWaiters = []
        if waiting.isEmpty { eventsDone = true }
        lock.unlock()
        for waiter in waiting { waiter.resume() }
    }
}
