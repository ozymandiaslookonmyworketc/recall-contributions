import Foundation

/// Files only the owner may read.
enum PrivateFile {
    /// Writes `data` to `file` so that it is never readable by anyone but the owner: a new file
    /// beside it, made with mode 0600, is written and then renamed over it (whole or not at all).
    /// False when it couldn't be written.
    @discardableResult
    static func write(_ data: Data, to file: URL) -> Bool {
        let tmp = file.deletingLastPathComponent().appendingPathComponent(".\(file.lastPathComponent).\(UUID().uuidString).tmp")
        let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { return false }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
            if rename(tmp.path, file.path) == 0 { return true }
            unlink(tmp.path)
        } catch {
            try? handle.close()
            unlink(tmp.path)
        }
        return false
    }
}
