import Foundation

/// Maps lyric words to SF Symbols, used by the "Visual" and "Fisheye Visual"
/// styles where each recognised word is drawn beside a matching icon.
enum WordSymbols {

    /// Symbol name for a word, or nil when the word has no visual.
    static func symbol(for word: String) -> String? {
        let key = word.lowercased().trimmingCharacters(
            in: CharacterSet.alphanumerics.inverted)
        guard key.count >= 2 else { return nil }
        return map[key] ?? map[singular(key)]
    }

    /// Crude de-pluralisation so "stars" resolves like "star".
    private static func singular(_ w: String) -> String {
        if w.hasSuffix("ies"), w.count > 4 { return String(w.dropLast(3)) + "y" }
        if w.hasSuffix("es"), w.count > 3 { return String(w.dropLast(2)) }
        if w.hasSuffix("s"), !w.hasSuffix("ss"), w.count > 3 { return String(w.dropLast()) }
        return w
    }

    private static let map: [String: String] = [
        // time
        "wait": "hourglass", "time": "clock", "minute": "clock.badge", "hour": "clock",
        "clock": "clock", "night": "moon.stars.fill", "tonight": "moon.stars.fill",
        "day": "sun.max.fill", "today": "sun.max.fill", "morning": "sunrise.fill",
        "evening": "sunset.fill", "midnight": "moon.fill", "forever": "infinity",
        "yesterday": "calendar", "tomorrow": "calendar", "alarm": "alarm.fill",
        // feeling
        "love": "heart.fill", "heart": "heart.fill", "broken": "heart.slash.fill",
        "cry": "drop.fill", "tears": "drop.fill", "smile": "face.smiling",
        "happy": "face.smiling", "sad": "cloud.rain.fill", "angry": "flame.fill",
        "soul": "sparkles", "dream": "moon.zzz.fill", "sleep": "bed.double.fill",
        "alone": "person.fill", "together": "person.2.fill", "friend": "person.2.fill",
        "baby": "heart.circle.fill", "kiss": "mouth.fill", "hug": "figure.2.arms.open",
        // nature
        "sun": "sun.max.fill", "moon": "moon.fill", "star": "star.fill",
        "sky": "cloud.fill", "cloud": "cloud.fill", "rain": "cloud.rain.fill",
        "storm": "cloud.bolt.rain.fill", "thunder": "cloud.bolt.fill",
        "snow": "snowflake", "wind": "wind", "fire": "flame.fill",
        "water": "drop.fill", "ocean": "water.waves", "sea": "water.waves",
        "wave": "water.waves", "river": "water.waves", "mountain": "mountain.2.fill",
        "tree": "tree.fill", "flower": "camera.macro", "leaf": "leaf.fill",
        "earth": "globe", "world": "globe", "rainbow": "rainbow",
        "light": "light.max", "dark": "moon.fill", "shadow": "moon.fill",
        // travel
        "airplane": "airplane", "airport": "airplane.departure", "fly": "airplane",
        "car": "car.fill", "drive": "car.fill", "road": "road.lanes",
        "train": "tram.fill", "bus": "bus.fill", "bicycle": "bicycle",
        "boat": "sailboat.fill", "ship": "ferry.fill", "rocket": "airplane",
        "map": "map.fill", "bridge": "road.lanes", "anchor": "sailboat.fill",
        "home": "house.fill", "house": "house.fill", "city": "building.2.fill",
        "run": "figure.run", "walk": "figure.walk", "dance": "figure.dance",
        // things
        "phone": "iphone", "call": "phone.fill", "message": "message.fill",
        "camera": "camera.fill", "photo": "photo.fill", "picture": "photo.fill",
        "music": "music.note", "song": "music.note", "sing": "music.mic",
        "guitar": "guitar.fill", "piano": "pianokeys", "radio": "radio.fill",
        "book": "book.fill", "letter": "envelope.fill", "pen": "pencil",
        "money": "dollarsign.circle.fill", "gold": "crown.fill", "crown": "crown.fill",
        "diamond": "diamond.fill", "ring": "circle.circle",
        "key": "key.fill", "lock": "lock.fill", "door": "door.left.hand.open",
        "gift": "gift.fill", "balloon": "balloon.fill", "birthday": "birthday.cake.fill",
        "cake": "birthday.cake.fill", "coffee": "cup.and.saucer.fill",
        "drink": "wineglass.fill", "wine": "wineglass.fill", "bottle": "waterbottle.fill",
        "banana": "carrot.fill", "apple": "apple.logo", "battery": "battery.100",
        "umbrella": "umbrella.fill", "candle": "flame.fill", "bell": "bell.fill",
        "clothes": "tshirt.fill", "shoes": "shoe.fill", "hat": "hat.widebrim.fill",
        "mirror": "rectangle.portrait", "window": "window.vertical.open",
        "bed": "bed.double.fill", "chair": "chair.fill", "table": "table.furniture.fill",
        // body / people
        "eyes": "eye.fill", "eye": "eye.fill", "hand": "hand.raised.fill",
        "hands": "hands.clap.fill", "face": "face.smiling", "brain": "brain.head.profile",
        "voice": "waveform", "ear": "ear.fill", "blood": "drop.fill",
        "king": "crown.fill", "queen": "crown.fill", "angel": "sparkles",
        "girl": "person.fill", "boy": "person.fill", "man": "person.fill",
        "woman": "person.fill", "family": "figure.2.and.child.holdinghands",
        // action / abstract
        "fight": "figure.boxing", "boxing": "figure.boxing", "win": "trophy.fill",
        "lose": "arrow.down.circle.fill", "game": "gamecontroller.fill",
        "play": "play.fill", "stop": "stop.fill", "start": "play.circle.fill",
        "up": "arrow.up", "down": "arrow.down", "back": "arrow.uturn.backward",
        "away": "arrow.right", "stay": "pin.fill", "go": "arrow.right.circle.fill",
        "wait_": "hourglass", "search": "magnifyingglass", "find": "magnifyingglass",
        "lost": "questionmark.circle.fill", "question": "questionmark.circle.fill",
        "secret": "lock.fill", "truth": "checkmark.seal.fill", "lie": "xmark.seal.fill",
        "power": "bolt.fill", "energy": "bolt.fill", "speed": "gauge.high",
        "danger": "exclamationmark.triangle.fill", "safe": "shield.fill",
        "sick": "cross.case.fill", "medicine": "pills.fill",
        "ambulance": "cross.case.fill", "hospital": "cross.fill",
        "school": "graduationcap.fill", "work": "briefcase.fill",
        "sport": "sportscourt.fill", "baseball": "baseball.fill",
        "basketball": "basketball.fill", "football": "football.fill",
        "adventure": "map.fill", "party": "party.popper.fill",
        "crazy": "tornado", "wild": "hare.fill", "cool": "snowflake",
        "hot": "thermometer.sun.fill", "cold": "thermometer.snowflake"
    ]
}
