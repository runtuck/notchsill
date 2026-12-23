// What's playing, in any app, without a permission and without polling.
//
// macOS only tells its own programs what is playing (since 15.4). Notchsill runs one of them, /usr/bin/osascript, with the
// short script below. It waits for macOS's own "now playing changed" notifications and prints a line for each. It reads
// commands (play, next, seek) from its input and quits as soon as Notchsill does. It only runs while Music is on.

import AppKit
import Observation

enum PlayerScript {
    static let source = #"""
    ObjC.import('Foundation'); ObjC.import('stdlib');
    const out = $.NSFileHandle.fileHandleWithStandardOutput, input = $.NSFileHandle.fileHandleWithStandardInput;
    function say(o) { out.writeData($(JSON.stringify(o) + '\n').dataUsingEncoding(4)); }
    $.NSBundle.bundleWithPath('/System/Library/PrivateFrameworks/MediaRemote.framework/').load;
    const R = $.NSClassFromString('MRNowPlayingRequest');
    const P = 'kMRMediaRemoteNowPlayingInfo';
    let last = '', lastArt = '', look = 9;
    function js(v) { try { const u = ObjC.unwrap(v); return u === undefined ? null : u; } catch (e) { return null; } }
    // Covers are loaded separately from the title, by a controller that calls back (on its own thread) when one arrives.
    let controller = null;
    function cover(id, info) {
      const direct = info.objectForKey(P + 'ArtworkData');
      if (direct && !direct.isNil()) return direct;
      try {
        const items = controller.response.playbackQueue.contentItems;
        for (let i = 0; i < Number(items.count); i++) {
          const it = items.objectAtIndex(i);
          if (js(it.identifier) !== id) continue;
          const d = it.artwork.imageData;
          return d && !d.isNil() ? d : null;
        }
      } catch (e) {}
      return null;
    }
    function watchCovers() {
      const again = { types: ['void', ['id', 'id']], 
        implementation: (c, x) => { if (o) o.performSelectorOnMainThreadWithObjectWaitUntilDone('changed:', $(), false); } };
      ObjC.registerSubclass({ name: 'NotchsillCovers', methods: { 'controller:didLoadResponse:': again, 'controller:didUpdateResponse:': again,
        'controller:didLoadArtworkForContentItems:': again } });
      const C = $.NSClassFromString('MRNowPlayingController'), conf = C.localRouteController.configuration;
      const q = $.NSClassFromString('MRPlaybackQueueRequest').defaultPlaybackQueueRequest;
      q.setIncludeMetadata(true); q.setArtworkWidth(480); q.setArtworkHeight(480);
      conf.setRequestPlaybackQueue(true); conf.setPlaybackQueueRequest(q);
      controller = C.alloc.initWithConfiguration(conf);
      controller.setDelegate(covers = $.NotchsillCovers.alloc.init);
      controller.beginLoadingUpdates;
    }
    let covers = null, o = null;
    function report() {
      try {
        const item = R.localNowPlayingItem, info = item.nowPlayingInfo;
        const get = k => js(info.objectForKey(P + k));
        const title = get('Title');
        if (!title) { if (last !== 'none') { last = 'none'; lastArt = ''; say({ kind: 'none' }); } return; }
        const client = R.localNowPlayingPlayerPath.client;
        const stamp = get('Timestamp');
        const t = { kind: 'track', title: String(title), artist: get('Artist') || '', album: get('Album') || '',
          app: js(client.parentApplicationBundleIdentifier) || js(client.bundleIdentifier) || '', playing: !!R.localIsPlaying,
          duration: Number(get('Duration')) || 0, elapsed: Number(get('ElapsedTime')) || 0, rate: Number(get('PlaybackRate')) || 0,
          stamp: stamp instanceof Date ? stamp.getTime() / 1000 : 0 };
        const line = JSON.stringify(t);
        if (line !== last) { last = line; say(t); }
        const art = cover(js(item.identifier), info), size = art ? Number(art.length) : 0;
        const key = [t.app, t.title, t.artist, t.album, size].join('|');
        if (key !== lastArt) {
          lastArt = key;
          look = size ? 9 : 0;
          say({ kind: 'art', data: size > 0 && size < 12000000 ? js(art.base64EncodedStringWithOptions(0)) : '' });
          lookAgain();
        }
      } catch (e) { if (last !== 'none') { last = 'none'; lastArt = ''; say({ kind: 'none' }); } }
    }
    // A cover can arrive without a callback: look three more times, then leave it.
    function lookAgain() {
      if (look >= 3 || !o) return;
      o.performSelectorWithObjectAfterDelay('again:', $(), [0.4, 1.2, 4][look]);
    }
    function run_command(line) {
      const codes = { play: 0, pause: 1, toggle: 2, next: 4, previous: 5 }, parts = line.trim().split(' ');
      if (parts[0] in codes) $.MRMediaRemoteSendCommand(codes[parts[0]], $());
      else if (parts[0] === 'seek' && isFinite(Number(parts[1]))) $.MRMediaRemoteSetElapsedTime(Number(parts[1]));
    }
    if (js(R) === null && !R.localNowPlayingItem) { say({ kind: 'unavailable' }); $.exit(0); }
    ObjC.bindFunction('MRMediaRemoteRegisterForNowPlayingNotifications', ['void', ['id']]);
    ObjC.bindFunction('MRMediaRemoteSendCommand', ['bool', ['int', 'id']]);
    ObjC.bindFunction('MRMediaRemoteSetElapsedTime', ['void', ['double']]);
    ObjC.registerSubclass({ name: 'NotchsillObserver', methods: {
      'changed:': { types: ['void', ['id']], implementation: n => report() },
      'again:': { types: ['void', ['id']], implementation: n => { if (look < 3) { look++; report(); lookAgain(); } } },
      'typed:': { types: ['void', ['id']], implementation: n => {
        const data = n.userInfo.objectForKey('NSFileHandleNotificationDataItem');
        if (js(data) === null || Number(data.length) === 0) $.exit(0);
        const text = js($.NSString.alloc.initWithDataEncoding(data, 4)) || '';
        for (const line of text.split('\n')) if (line) run_command(line);
        input.readInBackgroundAndNotify;
      } } } });
    o = $.NotchsillObserver.alloc.init;
    const center = $.NSNotificationCenter.defaultCenter;
    $.MRMediaRemoteRegisterForNowPlayingNotifications($.NSOperationQueue.mainQueue.underlyingQueue);
    for (const n of ['NowPlayingInfoDidChange', 'NowPlayingApplicationIsPlayingDidChange', 'NowPlayingApplicationDidChange'])
      center.addObserverSelectorNameObject(o, 'changed:', 'kMRMediaRemote' + n + 'Notification', $());
    center.addObserverSelectorNameObject(o, 'typed:', 'NSFileHandleReadCompletionNotification', input);
    input.readInBackgroundAndNotify;
    try { watchCovers(); } catch (e) {}
    say({ kind: 'ready' });
    report();
    $.NSRunLoop.currentRunLoop.run;
    """#
}

@MainActor @Observable
final class NowPlaying {
    enum Status: Equatable { case off, starting, running, unavailable }

    private(set) var status: Status = .off
    private(set) var track: Track?
    private(set) var art: NSImage?
    /// The artwork's average color, brightened to read on black.
    private(set) var tint: NSColor = .white
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var input: FileHandle?
    @ObservationIgnored private var lines = LineBuffer(limit: PlayerMessage.artLimit * 2)
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var startedAt = Date.distantPast
    @ObservationIgnored private var artClear: DispatchWorkItem?
    @ObservationIgnored private var unanswered = false

    var playing: Bool { track?.playing == true }
    var helperPID: Int32? { process?.processIdentifier }

    func set(on: Bool) {
        if on {
            guard status == .off || status == .unavailable else { return }
            failures = 0
            start()
        } else {
            stop()
            status = .off
            track = nil
            setArt(nil)
        }
    }

    private func start() {
        guard process == nil else { return }
        generation += 1
        let mine = generation
        status = .starting
        startedAt = Date()
        lines = LineBuffer(limit: PlayerMessage.artLimit * 2)
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-l", "JavaScript", "-e", PlayerScript.source]
        p.environment = ["PATH": "/usr/bin:/bin", "HOME": NSHomeDirectory()]
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        stdout.fileHandleForReading.readabilityHandler = { h in
            let data = h.availableData
            if data.isEmpty { h.readabilityHandler = nil; return }
            DispatchQueue.main.async { MainActor.assumeIsolated { self.received(data, mine) } }
        }
        p.terminationHandler = { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.ended(mine) } }
        }
        do {
            try p.run()
            // Only the helper holds the far ends: closing ours lets it see when Notchsill is gone.
            try? stdin.fileHandleForReading.close()
            _ = fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            process = p
            input = stdin.fileHandleForWriting
        } catch {
            status = .unavailable
        }
    }

    private func stop() {
        generation += 1
        try? input?.close()
        input = nil
        if let process, process.isRunning { process.terminate() }
        process = nil
    }

    private func received(_ data: Data, _ mine: Int) {
        guard mine == generation else { return }
        for line in lines.append(data) {
            guard let message = PlayerMessage.parse(line, now: Date()) else { continue }
            switch message {
            case .ready: status = .running
            case .unavailable: status = .unavailable
            case .track(let t):
                unanswered = false
                if t?.id != track?.id { scheduleArtClear() }
                if t != track { track = t }
                if t == nil { setArt(nil) }
            case .art(let d):
                // "No cover" may only mean "not yet".
                if let image = d.flatMap(Self.thumbnail) { setArt(image) } else if art != nil { scheduleArtClear() }
            }
        }
    }

    /// Players often send the title first and the cover a moment later: keep the old one briefly instead of flashing a blank.
    private func scheduleArtClear() {
        artClear?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.setArt(nil) } }
        artClear = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: work)
    }

    private func setArt(_ image: NSImage?) {
        artClear?.cancel()
        if art == nil && image == nil { return }
        art = image
        tint = image.flatMap(Self.average) ?? .white
    }

    private func ended(_ mine: Int) {
        guard mine == generation else { return }
        process = nil
        input = nil
        track = nil
        setArt(nil)
        guard status != .unavailable else { return }
        if Date().timeIntervalSince(startedAt) > 600 { failures = 0 }
        guard let wait = Backoff.delay(failures: failures) else { status = .unavailable; return }
        failures += 1
        status = .starting
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, mine == self.generation, self.status == .starting else { return }
                self.start()
            }
        }
    }

    // MARK: Controls

    private func send(_ command: String) {
        try? input?.write(contentsOf: Data((command + "\n").utf8))
    }

    /// The button changes at once instead of waiting for the player to answer. If it never does, the button goes back.
    func toggle() {
        send("toggle")
        guard var t = track else { return }
        let before = t
        t.elapsed = t.position(at: Date())
        t.stamp = Date()
        t.playing.toggle()
        track = t
        let guess = t
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { if let self, self.unanswered, self.track == guess { self.track = before } }
        }
        unanswered = true
    }
    func next() { send("next") }
    func previous() { send("previous") }

    func seek(to seconds: Double) {
        guard var t = track, t.duration > 0 else { return }
        let s = min(max(seconds, 0), t.duration)
        send("seek \(String(format: "%.2f", s))")
        t.elapsed = s
        t.stamp = Date()
        track = t
    }

    func openPlayer() {
        guard let id = track?.app, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    // MARK: Artwork

    /// Decodes at most a 320-pixel cover, whatever size the player sent.
    static func thumbnail(_ data: Data) -> NSImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 320] as CFDictionary) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func average(_ image: NSImage) -> NSColor? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        var px = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(srgbRed: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255, blue: CGFloat(px[2]) / 255, alpha: 1)
        return NSColor(hue: c.hueComponent, saturation: min(c.saturationComponent, 0.65), brightness: max(c.brightnessComponent, 0.85), alpha: 1)
    }

    #if SNAPSHOT || UITEST
    func demo(_ t: Track?, art: NSImage?) {
        status = .running
        track = t
        self.art = art
        tint = art.flatMap(Self.average) ?? .white
    }
    #endif
}
