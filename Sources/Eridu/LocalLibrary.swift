import Foundation

/// Lazily cache one value per connected library, including empty lookups. A cache
/// can consult another cache while loading (for example a sheet and its marks).
@propertyWrapper
final class LibraryCached<Value> {
    private let make: () -> Value
    private var cached: Value?

    init(wrappedValue make: @autoclosure @escaping () -> Value) { self.make = make }

    var wrappedValue: Value {
        LocalLibrary.lock.lock()
        defer { LocalLibrary.lock.unlock() }
        if let cached { return cached }
        let value = make()
        cached = .some(value)
        LocalLibrary.invalidators.append { self.cached = nil }
        return value
    }
}

/// The on-disk pointer belongs to this installation, outside exported preferences.
/// Decoders read a stable snapshot until the main thread commits a new library.
enum LocalLibrary {
    typealias Selection = (root: URL, names: [String])
    static let location = appHome.appendingPathComponent("local-library.path")
    fileprivate static let lock = NSRecursiveLock()
    fileprivate static var invalidators: [() -> Void] = []

    static func characters(in root: URL) -> [String] {
        let root = root.standardizedFileURL.resolvingSymlinksInPath()
        return roster.filter { name in
            let folder = root.appendingPathComponent("Packs").appendingPathComponent(name)
            guard folder.resolvingSymlinksInPath().path == folder.path,
                  let profile: Profile = loadJSON(folder.appendingPathComponent("character.json")),
                  profile.schema == 1, profile.name == name, validLeaf(profile.portrait),
                  let first = Wardrobe.collection[name]?.first,
                  ordinaryAsset(folder.appendingPathComponent(first.file), upTo: 160_000_000)
            else { return false }
            return ordinaryAsset(folder.appendingPathComponent(profile.portrait), upTo: 160_000_000)
        }
    }

    private static var selection: Selection? = {
        guard ordinaryAsset(location, upTo: 8192),
              let path = try? String(contentsOf: location, encoding: .utf8), path.hasPrefix("/") else { return nil }
        let root = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        let names = characters(in: root)
        return names.isEmpty ? nil : (root, names)
    }()

    static var active: Selection? {
        lock.lock()
        defer { lock.unlock() }
        return selection
    }

    /// A complete, already extracted package. Do not take over a customized room.
    static func activateImported(_ root: URL) throws {
        try change(to: root, fullImport: true)
    }

    /// A user-selected directory may hold a subset of the known characters.
    static func connect(_ root: URL?) throws {
        try change(to: root, fullImport: false)
    }

    private static func change(to root: URL?, fullImport: Bool) throws {
        guard Thread.isMainThread else { throw KitError("请在主线程切换角色库。") }
        let next: Selection?
        if let root {
            guard root.isFileURL else { throw KitError("请选择本机的角色库。") }
            let dir = root.standardizedFileURL.resolvingSymlinksInPath()
            let names = characters(in: dir)
            guard !names.isEmpty, !fullImport || names == roster, dir.path.utf8.count <= 8192 else {
                throw KitError(fullImport ? "角色库需要包含八位角色的清单和原皮立绘。" : "未找到可用的本地角色。")
            }
            // Check the displayed image before committing, even for a silent pack.
            for name in names {
                guard let first = Wardrobe.collection[name]?.first,
                      CompanionArchive.isImage(dir.appendingPathComponent("Packs/\(name)/\(first.file)"))
                else { throw KitError("无法读取" + name + "的原皮立绘。") }
            }
            next = (dir, names)
        } else {
            next = nil
        }

        // The importer may have been running for a while. Merge into the current
        // in-memory room, not a stale copy from the beginning of extraction.
        let room = Room.shared
        var state = room.prefs
        let useDefault = fullImport && state.order == [samplePet] && state.active == [samplePet]
            && !state.options.keys.contains { $0 != samplePet && !roster.contains($0) }

        // Only the main thread schedules these two serial prefetch queues.
        // Finish their work before replacing shared sheets and GPU caches.
        ShowLibrary.finishPrefetch()
        WalkArt.finishPrefetch()
        try commit(next)
        FrameAssets.clearPrefetch()
        portraitCache.removeAllObjects()
        frameCache.removeAllObjects()
        Voice.shared.invalidateLibrary()

        if fullImport { state.lastLibraryNames = nil }
        restore(&state)
        if useDefault {
            state.active = ["千夏"]
            state.main = "千夏"
        }
        state.normalize()
        room.prefs = state
        if useDefault || !state.order.contains(room.edit) { room.edit = room.primary }
        room.libraryRevision &+= 1
        room.save()
        room.controller?.rebuild()
    }

    private static func commit(_ next: Selection?) throws {
        lock.lock()
        defer { lock.unlock() }
        if let next {
            try next.root.path.write(to: location, atomically: true, encoding: .utf8)
        } else if fm.fileExists(atPath: location.path) {
            try fm.removeItem(at: location)
        }
        selection = next
        invalidators.forEach { $0() }
        invalidators.removeAll()
    }

    static func restore(_ state: inout RoomSettings) {
        let available = active?.names ?? []
        state.order.removeAll { roster.contains($0) && !available.contains($0) }
        // Restore reconnected roles, while respecting manual removals from an unchanged library.
        let previous = state.lastLibraryNames ?? []
        for name in available where !state.order.contains(name) && !previous.contains(name) {
            state.order.append(name)
        }
        state.lastLibraryNames = available
        if state.order.isEmpty { state.order = [samplePet] }
        if !state.order.contains(state.main) { state.main = state.order[0] }
    }
}
