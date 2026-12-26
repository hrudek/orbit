import Foundation
#if canImport(Glibc)
import Glibc
#endif

enum FileLock {
    /// Runs `body` while holding an exclusive lock on the file at `url`, created with its folder when missing. The lock
    /// keeps out other processes and other threads.
    static func hold<T>(_ url: URL, _ body: () throws -> T) rethrows -> T {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let descriptor = open(url.path, O_CREAT | O_RDWR, 0o644)
        if descriptor >= 0 { flock(descriptor, LOCK_EX) }
        defer {
            if descriptor >= 0 {
                flock(descriptor, LOCK_UN)
                close(descriptor)
            }
        }
        return try body()
    }
}
