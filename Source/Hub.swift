// Everything the notch can show, in one place: the modules, the open tab and what the closed notch displays.

import AppKit
import Observation

@MainActor @Observable
final class Hub {
    let store: Store
    let player = NowPlaying()
    let audio = AudioOutput()
    let levels = Levels()
    let calendar = CalendarModel()
    let shelf: ShelfModel
    let mirror = MirrorModel()

    var tab: HubTab = .home
    /// A file is being dragged somewhere on screen.
    var dragging = false
    /// The drag is over the open panel, and over its AirDrop tile.
    var dropTarget = false
    var overAirDrop = false
    /// A drag that started on the shelf.
    @ObservationIgnored var draggingOut = false
    @ObservationIgnored var dragOutEnded: () -> Void = {}
    @ObservationIgnored var openSettings: () -> Void = {}
    @ObservationIgnored var closePanel: () -> Void = {}

    init(store: Store) {
        self.store = store
        shelf = ShelfModel(store: store)
    }

    func start() {
        shelf.load()
        apply()
        if !store.settings.tabs.contains(tab) { tab = store.settings.tabs.first ?? .home }
    }

    /// Turns each module fully on or off to match the settings. A module that's off runs nothing.
    func apply() {
        let s = store.settings
        player.set(on: s.music)
        levels.set(on: s.levels)
        calendar.set(on: s.calendar, hidden: s.hiddenCalendars)
        if !s.mirror { mirror.stop() }
        if !s.tabs.contains(tab), let first = s.tabs.first { tab = first }
    }

    var activity: Activity {
        Activity.pick(dragging: dragging && store.settings.shelf && store.settings.growOnDrag, level: levels.shown?.kind,
                      eventSoon: calendar.soon != nil, playing: player.playing && store.settings.showMusicClosed)
    }

    /// The panel opened on one display.
    func opened() {
        audio.set(on: store.settings.music)
        if store.settings.shelf { shelf.refresh() }
        if tab == .mirror { mirror.start() }
    }

    /// No panel is open: nothing it needed keeps running, and the camera never opens by itself next time.
    func closed() {
        audio.set(on: false)
        mirror.stop()
        if tab == .mirror { tab = store.settings.tabs.first ?? .home }
    }

    func show(_ t: HubTab) {
        guard store.settings.tabs.contains(t) else { return }
        tab = t
        if t == .mirror { mirror.start() } else { mirror.stop() }
        if t == .shelf { shelf.refresh() }
    }

    func step(_ by: Int) {
        let tabs = store.settings.tabs
        guard let i = tabs.firstIndex(of: tab), !tabs.isEmpty else { return }
        show(tabs[(i + by + tabs.count) % tabs.count])
    }
}
