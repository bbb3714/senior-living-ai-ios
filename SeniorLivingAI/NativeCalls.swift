import UIKit
import PushKit
import CallKit
import AVFoundation
import WebRTC

@MainActor
final class NativeCalls: NSObject, PKPushRegistryDelegate, CXProviderDelegate {
    static let shared = NativeCalls()
    weak var dashboard: DashboardViewController?
    private let provider: CXProvider
    private let controller = CXCallController()
    private var registry: PKPushRegistry?
    private(set) var token: String?
    private(set) var generation = 0
    private var secret: String?
    private var current: Call?
    private weak var screen: NativeCallViewController?
    private var audioActive = false
    var enabled: Bool { UserDefaults.standard.bool(forKey: "slaiVoIPEnabled") }
    var showName: Bool { UserDefaults.standard.bool(forKey: "slaiVoIPShowName") }
    var activeID: String? { current?.id }
    var registered: Bool { VoIPCredentials.load() != nil }
    private final class Call {
        let id: String, uuid: UUID, credential: VoIPCredentials, video: Bool, expiry: Date
        var name = "Senior Living AI contact", residence = ""
        var answering = false, accepted = false, iceReady = false, muted = false, speaker = false, camera = false
        var connected: Date?, disconnected: Date?, action: CXAnswerCallAction?, peer: NativeRTC?, task: Task<Void, Never>?
        var pending: [[String: Any]] = [], cursor = 0
        var background = UIBackgroundTaskIdentifier.invalid
        init(id: String, uuid: UUID, credential: VoIPCredentials, video: Bool, expiry: Date) {
            self.id = id; self.uuid = uuid; self.credential = credential; self.video = video; self.expiry = expiry
        }
    }
    override init() {
        let config = CXProviderConfiguration(localizedName: "Senior Living AI")
        config.supportsVideo = true
        config.maximumCallGroups = 1
        config.maximumCallsPerCallGroup = 1
        config.supportedHandleTypes = [.generic]
        config.includesCallsInRecents = false
        provider = CXProvider(configuration: config)
        super.init()
        provider.setDelegate(self, queue: .main)
    }
    func start() {
        #if !DEBUG
        if registry == nil {
            let reg = PKPushRegistry(queue: .main)
            reg.delegate = self
            reg.desiredPushTypes = [.voIP]
            registry = reg
        }
        #endif
    }
    func registration() -> (token: String, secret: String, generation: Int)? {
        guard enabled, let token = token else { return nil }
        if secret == nil { secret = VoIPCredentials.load()?.secret ?? VoIPCredentials.newSecret() }
        guard let secret = secret else { return nil }
        return (token, secret, generation)
    }
    func registered(binding: String, token: String, secret: String, generation: Int) {
        guard binding.count == 32, binding.allSatisfy({ "0123456789abcdef".contains($0) }) else { return }
        let fresh = VoIPCredentials(binding: binding, secret: secret, token: token)
        guard self.generation == generation, enabled, self.token == token else {
            if VoIPCredentials.load()?.binding != binding { revoke(fresh) }
            return
        }
        let old = VoIPCredentials.load()
        if fresh.save() {
            if let old = old, old.binding != fresh.binding { revoke(old) }
        } else { revoke(fresh) }
    }
    private func revoke(_ credential: VoIPCredentials) {
        Task { _ = try? await VoIPAPI.request("revoke", credential: credential) }
    }
    func signedOut() {
        generation += 1; secret = nil
        UserDefaults.standard.set(false, forKey: "slaiVoIPEnabled")
        UserDefaults.standard.set(false, forKey: "slaiVoIPShowName")
        if let call = current { finish(call, reason: .failed, server: call.answering ? "end" : nil) }
        if let credential = VoIPCredentials.load() { revoke(credential) }
        VoIPCredentials.clear()
    }
    func presentSettings(from vc: UIViewController, available: Bool) {
        let label = enabled ? (registered ? "Enabled on this iPhone." : "Waiting for device registration.") : "Incoming calls are off."
        let alert = UIAlertController(title: "iPhone incoming calls", message: available ? label + " Caller details on the lock screen are optional." : "Native incoming calls are not enabled by your administrator.", preferredStyle: .alert)
        #if !DEBUG
        if available && !enabled {
            alert.addAction(UIAlertAction(title: "Enable incoming calls", style: .default) { [weak self] _ in
                let expected = self?.generation
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    Task { @MainActor in
                        guard let self = self, self.generation == expected else { return }
                        if allowed {
                            UserDefaults.standard.set(true, forKey: "slaiVoIPEnabled")
                            self.start(); self.dashboard?.refreshIOSCalls(force: true)
                        } else if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            })
        }
        #endif
        if enabled {
            alert.addAction(UIAlertAction(title: "Disable incoming calls", style: .destructive) { [weak self] _ in
                self?.signedOut(); self?.dashboard?.refreshIOSCalls(force: true)
            })
            alert.addAction(UIAlertAction(title: showName ? "Hide caller name on lock screen" : "Show caller name on lock screen", style: .default) { [weak self] _ in
                guard let self = self else { return }
                UserDefaults.standard.set(!self.showName, forKey: "slaiVoIPShowName")
            })
        }
        alert.addAction(UIAlertAction(title: "Close", style: .cancel))
        vc.present(alert, animated: true)
    }
    func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        guard type == .voIP else { return }
        token = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
        dashboard?.refreshIOSCalls(force: true)
    }
    func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
        guard type == .voIP else { return }
        generation += 1; token = nil; secret = nil
        if let credential = VoIPCredentials.load() { revoke(credential) }
        VoIPCredentials.clear()
        dashboard?.refreshIOSCalls(force: true)
    }
    private func update(_ call: Call?) -> CXCallUpdate {
        let update = CXCallUpdate()
        update.remoteHandle = CXHandle(type: .generic, value: "Senior Living AI")
        update.localizedCallerName = showName ? (call?.name ?? "Senior Living AI contact") : "Senior Living AI contact"
        update.hasVideo = call?.video ?? false
        update.supportsHolding = false; update.supportsGrouping = false
        update.supportsUngrouping = false; update.supportsDTMF = false
        return update
    }
    func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload, for type: PKPushType, completion: @escaping () -> Void) {
        guard type == .voIP else { completion(); return }
        let p = payload.dictionaryPayload
        let payloadUUID = (p["uuid"] as? String).flatMap(UUID.init(uuidString:))
        let uuid = payloadUUID ?? UUID()
        var entry: Call?
        if payloadUUID != nil, enabled, current == nil, let creds = VoIPCredentials.load(),
           p["binding"] as? String == creds.binding, let id = p["id"] as? String,
           !id.isEmpty, id.count <= 18, id.utf8.allSatisfy({ (48...57).contains($0) }),
           let raw = p["expires"] as? NSNumber, let media = p["media"] as? String, ["voice","video"].contains(media),
           raw.doubleValue > Date().timeIntervalSince1970 {
            entry = Call(id: id, uuid: uuid, credential: creds, video: media == "video", expiry: Date(timeIntervalSince1970: raw.doubleValue))
            current = entry
        }
        // Every VoIP delivery is promptly reported to CallKit, even an expired
        // invitation; only an authenticated live invitation can be answered.
        provider.reportNewIncomingCall(with: uuid, update: update(entry)) { [weak self] error in
            Task { @MainActor in
                defer { completion() }
                guard let self = self else { return }
                guard let entry = entry else {
                    if error == nil && self.current?.uuid != uuid { self.provider.reportCall(with: uuid, endedAt: Date(), reason: .failed) }
                    return
                }
                guard self.current === entry else {
                    if error == nil { self.provider.reportCall(with: uuid, endedAt: Date(), reason: .failed) }
                    return
                }
                if error != nil { self.finish(entry, reason: .failed, report: false); return }
                self.dashboard?.setNativeCall(entry.id)
                self.background(entry)
                self.monitor(entry)
            }
        }
    }
    private func background(_ call: Call) {
        call.background = UIApplication.shared.beginBackgroundTask(withName: "Incoming call") { [weak self, weak call] in
            Task { @MainActor in
                guard let self = self, let call = call, self.current === call else { return }
                if call.connected == nil { self.finish(call, reason: .failed, server: call.answering ? "end" : nil) }
                else { self.endBackground(call) }
            }
        }
    }
    private func endBackground(_ call: Call) {
        if call.background != .invalid { UIApplication.shared.endBackgroundTask(call.background); call.background = .invalid }
    }
    private func profile(_ call: Call, _ data: [String: Any]) {
        if let name = data["name"] as? String, !name.isEmpty { call.name = String(name.prefix(160)) }
        if let residence = data["residence"] as? String { call.residence = String(residence.prefix(160)) }
        provider.reportCall(with: call.uuid, updated: update(call))
        refreshScreen()
    }
    private func monitor(_ call: Call) {
        guard !call.answering else { return }
        call.task = Task { [weak self, weak call] in
            guard let self = self, let call = call else { return }
            while !Task.isCancelled && self.current === call && !call.answering {
                if Date() >= call.expiry { self.finish(call, reason: .unanswered); return }
                do {
                    let data = try await VoIPAPI.request("status", credential: call.credential, id: call.id, uuid: call.uuid)
                    guard !Task.isCancelled, self.current === call, !call.answering else { return }
                    switch data["status"] as? String {
                    case "ringing": self.profile(call, data)
                    case "elsewhere": self.finish(call, reason: .answeredElsewhere); return
                    default: self.finish(call, reason: .remoteEnded); return
                    }
                } catch VoIPAPI.Failure.rejected(_) {
                    if !Task.isCancelled && self.current === call && !call.answering { self.finish(call, reason: .failed) }; return
                } catch {}
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
    }
    func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        guard let call = current, call.uuid == action.callUUID, !call.answering, Date() < call.expiry,
              AVAudioSession.sharedInstance().recordPermission == .granted else { action.fail(); return }
        call.answering = true; call.action = action; call.task?.cancel()
        do {
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: call.video ? .videoChat : .voiceChat, options: [.allowBluetooth])
            RTCAudioSession.sharedInstance().useManualAudio = true
            RTCAudioSession.sharedInstance().isAudioEnabled = audioActive
        } catch { finish(call, reason: .failed); return }
        sceneActive()
        call.task = Task { [weak self, weak call] in
            guard let self = self, let call = call else { return }
            do {
                let data = try await VoIPAPI.request("accept", credential: call.credential, id: call.id, uuid: call.uuid)
                guard self.current === call, !Task.isCancelled else {
                    _ = try? await VoIPAPI.request("end", credential: call.credential, id: call.id, uuid: call.uuid); return
                }
                guard data["status"] as? String == "accepted", data["media"] as? String == (call.video ? "video" : "voice") else { throw VoIPAPI.Failure.invalid }
                call.accepted = true
                self.profile(call, data)
                let peer = try NativeRTC(ice: data["ice"] as? [[String: Any]] ?? [], videoCall: call.video)
                call.peer = peer; peer.mute(call.muted)
                peer.onSignal = { [weak self, weak call] item in
                    guard let self = self, let call = call, self.current === call else { return }
                    if call.pending.count >= 256 { self.finish(call, reason: .failed, server: "end") } else { call.pending.append(item) }
                }
                peer.onConnection = { [weak self, weak call] ready in
                    guard let self = self, let call = call, self.current === call else { return }
                    call.iceReady = ready
                    if ready {
                        call.disconnected = nil
                        if let answer = call.action { call.action = nil; answer.fulfill(withDateConnected: Date()) }
                        self.markConnected(call)
                    } else { call.disconnected = call.disconnected ?? Date(); self.refreshScreen() }
                }
                self.refreshScreen()
                try await self.receive(call, data)
                await self.exchange(call)
            } catch {
                if self.current === call { self.finish(call, reason: .failed, server: "end") }
            }
        }
    }
    private func receive(_ call: Call, _ data: [String: Any]) async throws {
        for item in data["signals"] as? [[String: Any]] ?? [] {
            guard current === call, !Task.isCancelled, let id = item["id"] as? Int else { throw VoIPAPI.Failure.invalid }
            if id <= call.cursor { continue }
            try await call.peer?.receive(item)
            call.cursor = id
        }
    }
    private func exchange(_ call: Call) async {
        var lastSuccess = Date()
        while current === call && !Task.isCancelled {
            if let disconnected = call.disconnected, Date().timeIntervalSince(disconnected) > 15 {
                finish(call, reason: .failed, server: "end"); return
            }
            if call.connected == nil && Date() > call.expiry.addingTimeInterval(20) { finish(call, reason: .failed, server: "end"); return }
            let outgoing = Array(call.pending.prefix(12))
            do {
                let data = try await VoIPAPI.request("exchange", credential: call.credential, id: call.id, uuid: call.uuid, after: call.cursor, signals: outgoing)
                guard current === call, !Task.isCancelled else { return }
                guard data["status"] as? String == "accepted" else { finish(call, reason: .remoteEnded); return }
                call.pending.removeFirst(min(outgoing.count,call.pending.count))
                try await receive(call, data)
                lastSuccess = Date()
            } catch VoIPAPI.Failure.rejected(_) {
                if current === call { finish(call, reason: .failed, server: "end") }; return
            } catch {
                if Date().timeIntervalSince(lastSuccess) > 12 { if current === call { finish(call, reason: .failed, server: "end") }; return }
            }
            try? await Task.sleep(nanoseconds: call.connected == nil ? 350_000_000 : 1_000_000_000)
        }
    }
    private func markConnected(_ call: Call) {
        if call.iceReady && audioActive && call.connected == nil { call.connected = Date(); endBackground(call) }
        refreshScreen()
    }
    func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        audioActive = true
        RTCAudioSession.sharedInstance().audioSessionDidActivate(audioSession)
        RTCAudioSession.sharedInstance().isAudioEnabled = current?.answering == true
        if let call = current {
            call.speaker = audioSession.currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
            markConnected(call)
        }
    }
    func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        audioActive = false
        RTCAudioSession.sharedInstance().isAudioEnabled = false
        RTCAudioSession.sharedInstance().audioSessionDidDeactivate(audioSession)
        refreshScreen()
    }
    func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        guard let call = current, call.uuid == action.callUUID else { action.fulfill(); return }
        finish(call, reason: .remoteEnded, report: false, server: call.answering ? "end" : "decline")
        action.fulfill()
    }
    func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        guard let call = current, call.uuid == action.callUUID else { action.fail(); return }
        call.muted = action.isMuted; call.peer?.mute(call.muted); refreshScreen(); action.fulfill()
    }
    func providerDidReset(_ provider: CXProvider) {
        if let call = current { finish(call, reason: .failed, report: false, server: call.answering ? "end" : nil) }
    }
    func provider(_ provider: CXProvider, timedOutPerforming action: CXAction) {
        if let call = current { finish(call, reason: .failed, server: call.answering ? "end" : nil) }
    }
    private func finish(_ call: Call, reason: CXCallEndedReason, report: Bool = true, server: String? = nil) {
        guard current === call else { return }
        current = nil
        call.task?.cancel(); call.action?.fail(); call.action = nil; call.peer?.close()
        RTCAudioSession.sharedInstance().isAudioEnabled = false
        endBackground(call)
        if report { provider.reportCall(with: call.uuid, endedAt: Date(), reason: reason) }
        dashboard?.setNativeCall(nil)
        screen?.dismiss(animated: UIApplication.shared.applicationState == .active); screen = nil
        if let server = server { Task { _ = try? await VoIPAPI.request(server, credential: call.credential, id: call.id, uuid: call.uuid) } }
    }
    func sceneInactive() {
        if let call = current { call.camera = false; call.peer?.setCamera(false); refreshScreen() }
    }
    func sceneActive() {
        guard UIApplication.shared.applicationState == .active, let call = current, call.answering,
              screen == nil, let dashboard = dashboard, dashboard.viewIfLoaded?.window != nil,
              dashboard.presentedViewController == nil else { return }
        let vc = NativeCallViewController(video: call.video)
        vc.modalPresentationStyle = .fullScreen
        vc.onMute = { [weak self, weak call] in
            guard let self = self, let call = call, self.current === call else { return }
            self.controller.request(CXTransaction(action: CXSetMutedCallAction(call: call.uuid, muted: !call.muted))) { _ in }
        }
        vc.onSpeaker = { [weak self, weak call] in
            guard let self = self, let call = call, self.current === call else { return }
            do { try AVAudioSession.sharedInstance().overrideOutputAudioPort(call.speaker ? .none : .speaker); call.speaker.toggle(); self.refreshScreen() } catch {}
        }
        vc.onCamera = { [weak self, weak call] in
            guard let self = self, let call = call, self.current === call, call.peer != nil else { return }
            let turnOn = !call.camera
            Task { @MainActor in
                if turnOn && AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined { _ = await AVCaptureDevice.requestAccess(for: .video) }
                guard self.current === call else { return }
                call.peer?.setCamera(turnOn) { ok in call.camera = ok; self.refreshScreen() }
            }
        }
        vc.onEnd = { [weak self, weak call] in
            guard let self = self, let call = call, self.current === call else { return }
            self.controller.request(CXTransaction(action: CXEndCallAction(call: call.uuid))) { error in
                if error != nil { Task { @MainActor in self.finish(call, reason: .failed, server: "end") } }
            }
        }
        screen = vc; dashboard.present(vc, animated: true); refreshScreen()
    }
    private func refreshScreen() {
        guard let call = current else { return }
        guard let screen = screen else { sceneActive(); return }
        if let peer = call.peer { screen.attach(peer) }
        screen.update(name: call.name, residence: call.residence, connected: call.connected,
                      ready: call.iceReady && audioActive, muted: call.muted, speaker: call.speaker, camera: call.camera)
    }
}
