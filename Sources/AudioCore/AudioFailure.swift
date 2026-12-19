// Only the errors needed by the output transaction.
enum AudioFailure: Error {
    case deviceBusy, unsupported, engineStartFailed
}
