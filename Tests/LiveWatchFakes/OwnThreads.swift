import Darwin

/// What the threads of this process are doing.
enum OwnThreads {
    /// Whether another thread than the calling one runs, or is ready to and waits for a core.
    static var areComputing: Bool {
        var (list, count): (thread_act_array_t?, mach_msg_type_number_t) = (nil, 0)
        guard task_threads(mach_task_self_, &list, &count) == KERN_SUCCESS, let list else { return false }
        let threads = UnsafeBufferPointer(start: list, count: Int(count))
        defer {
            threads.forEach { mach_port_deallocate(mach_task_self_, $0) }
            let size = vm_size_t(threads.count * MemoryLayout<thread_act_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: list)), size)
        }
        let own = pthread_mach_thread_np(pthread_self())
        return threads.contains { $0 != own && isRunning($0) }
    }

    private static func isRunning(_ thread: thread_act_t) -> Bool {
        var info = thread_basic_info()
        var size = mach_msg_type_number_t(MemoryLayout<thread_basic_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(size)) {
                thread_info(thread, thread_flavor_t(THREAD_BASIC_INFO), $0, &size)
            }
        }
        return result == KERN_SUCCESS && info.run_state == TH_STATE_RUNNING
    }
}
