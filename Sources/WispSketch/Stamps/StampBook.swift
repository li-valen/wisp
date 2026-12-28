import WispVisuals

/// All the small drawings by name. Claude may write other words for the same thing, and more than one of it.
enum StampBook {
    static let drawings: [String: Stamp] = [
        "person": .person, "people": .people, "tree": .tree, "flower": .flower, "cat": .cat, "fish": .fish, "heart": .heart, "eye": .eye,
        "cell": .cell, "neuron": .neuron, "dna": .dna, "virus": .virus, "microbe": .microbe, "atom": .atom, "flask": .flask, "magnet": .magnet,
        "battery": .battery, "spring": .spring, "weight": .weight, "ball": .ball, "sun": .sun, "moon": .moon, "star": .star, "earth": .earth,
        "computer": .computer, "phone": .phone, "server": .server, "database": .database, "cloud": .cloud, "globe": .globe, "robot": .robot,
        "chip": .chip, "gear": .gear, "camera": .camera, "house": .house, "building": .building, "hall": .hall, "shop": .shop, "factory": .factory,
        "mountain": .mountain, "car": .car, "rocket": .rocket, "flag": .flag, "door": .door, "book": .book, "page": .page, "folder": .folder,
        "letter": .letter, "bubble": .bubble, "pencil": .pencil, "clock": .clock, "hourglass": .hourglass, "coin": .coin, "lock": .lock, "key": .key,
        "bulb": .bulb, "lens": .lens, "box": .box, "bag": .bag, "balance": .balance, "cup": .cup, "check": .check, "cross": .cross,
        "question": .question, "leaf": .leaf, "drop": .drop, "brain": .brain, "fire": .fire, "hand": .hand, "ear": .ear, "lungs": .lungs, "boat": .boat,
        "plane": .plane, "train": .train, "bird": .bird, "apple": .apple, "microphone": .microphone, "bridge": .bridge,
    ]

    /// Other words for them.
    static let others: [String: [String]] = [
        "person": ["man", "woman", "human", "user", "student", "teacher", "child", "boy", "girl", "customer", "worker", "friend", "doctor", "patient", "alice", "bob"],
        "people": ["crowd", "group", "team", "family", "population", "users", "students", "customers", "class"],
        "tree": ["plant", "forest"], "cat": ["pet", "animal"], "heart": ["love"], "eye": ["observer", "view", "vision"],
        "cell": ["eukaryote"], "neuron": ["nerve", "synapse"], "dna": ["gene", "helix", "genome", "chromosome", "rna"], "virus": ["phage", "germ"],
        "microbe": ["bacterium", "bacteria", "prokaryote"], "atom": ["electron", "nucleus", "molecule"], "flask": ["beaker", "lab", "experiment", "chemical", "chemistry", "solution"],
        "battery": ["energy", "power"], "spring": ["coil"], "weight": ["mass", "load"], "ball": ["particle", "sphere", "marble"], "sun": ["sunlight", "light", "day"],
        "moon": ["night"], "earth": ["planet", "world"],
        "computer": ["laptop", "pc", "mac", "client", "browser", "desktop", "screen", "terminal"], "phone": ["smartphone", "mobile", "app", "iphone"],
        "server": ["host", "backend", "rack", "machine"], "database": ["db", "storage", "disk", "data", "store", "memory"], "globe": ["internet", "web", "network"],
        "robot": ["bot", "ai", "agent", "model"], "chip": ["cpu", "gpu", "processor", "ram"], "gear": ["cog", "engine", "settings", "process", "function", "motor"],
        "camera": ["photo", "picture", "image"], "house": ["home"], "building": ["office", "company", "hotel", "city", "tower", "hospital"],
        "hall": ["bank", "university", "museum", "court", "government", "school", "library", "temple"], "shop": ["market", "business", "restaurant", "cafe"],
        "factory": ["industry", "production"], "mountain": ["hill"], "car": ["vehicle", "taxi"], "rocket": ["spaceship", "launch"], "flag": ["goal", "finish"], "door": ["gate", "exit", "entrance"],
        "book": ["textbook", "notebook", "dictionary"], "page": ["document", "paper", "file", "note", "text", "contract", "essay", "code"], "folder": ["directory"],
        "letter": ["mail", "email", "envelope", "message", "packet"], "bubble": ["speech", "chat", "talk", "comment"], "pencil": ["pen", "write"],
        "clock": ["time", "watch"], "hourglass": ["wait", "timer"], "coin": ["money", "dollar", "cash", "price", "euro"], "lock": ["padlock", "security", "secret"], "key": ["password"],
        "bulb": ["idea", "lamp", "lightbulb"], "lens": ["magnifier", "search", "glass"], "box": ["package", "parcel", "container", "crate", "cube"], "bag": ["shopping"],
        "balance": ["scale", "scales", "justice", "law"], "cup": ["coffee", "tea", "mug"], "check": ["yes", "tick", "right", "ok", "correct"], "cross": ["no", "wrong", "x"], "question": ["unknown", "mystery"],
        "leaf": ["leaves", "foliage"], "drop": ["droplet", "water", "rain", "blood", "liquid"], "brain": ["mind", "cortex", "head"], "fire": ["flame", "heat", "combustion"],
        "hand": ["palm", "fingers"], "ear": ["hearing", "listener"], "lungs": ["lung"], "boat": ["ship", "sailboat"], "plane": ["airplane", "aircraft", "jet"],
        "train": ["locomotive", "railway"], "bird": ["sparrow", "pigeon"], "apple": ["fruit", "food"], "microphone": ["mic", "voice"],
    ]

    private static let words: [String: String] = others.reduce(into: [:]) { words, entry in
        for word in entry.value { words[word] = entry.key }
    }

    static func stamp(named name: String) -> Stamp? {
        // Several of something are drawn as one: "cells", "boxes".
        let singles = [name] + ["es", "s"].filter { name.hasSuffix($0) && name.count > $0.count + 2 }.map { String(name.dropLast($0.count)) }
        return singles.lazy.compactMap { drawings[$0] ?? words[$0].flatMap { drawings[$0] } }.first
    }
}
