import Foundation
import AVFoundation
import UIKit
import WebRTC

/// Receiver-only WebRTC peer, interoperating with the existing browser's
/// SDP/ICE protocol. No audio activation until CallKit grants its audio session.
@MainActor
final class NativeRTC: NSObject, RTCPeerConnectionDelegate {
    enum Failure: Error { case unavailable, description, invalid }
    private static let factory: RTCPeerConnectionFactory = {
        RTCInitializeSSL()
        return RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(),
                                        decoderFactory: RTCDefaultVideoDecoderFactory())
    }()
    private let peer: RTCPeerConnection
    private let audio: RTCAudioTrack
    private var video: RTCVideoTrack?
    private var camera: RTCCameraVideoCapturer?
    private var remoteVideo: RTCVideoTrack?
    private weak var remoteView: RTCMTLVideoView?
    private weak var localView: RTCMTLVideoView?
    private var cameraRun = 0
    private var round = 0
    private var remoteReady = false
    private var localReady = false
    private var pendingLocal: [[String: Any]] = []
    private var pendingRemote: [(Int, RTCIceCandidate)] = []
    private var closed = false
    var onSignal: (([String: Any]) -> Void)?
    var onConnection: ((Bool) -> Void)?
    var onFailure: (() -> Void)?
    var hasVideo: Bool { video != nil }

    init(ice: [[String: Any]], videoCall: Bool) throws {
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        config.continualGatheringPolicy = .gatherContinually
        config.iceServers = ice.prefix(8).compactMap { value in
            guard let urls = value["urls"] as? [String], !urls.isEmpty,
                  urls.allSatisfy({ url in ["stun:", "stuns:", "turn:", "turns:"].contains(where: { url.hasPrefix($0) }) }) else { return nil }
            return RTCIceServer(urlStrings: urls, username: value["username"] as? String ?? "",
                                credential: value["credential"] as? String ?? "")
        }
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: ["DtlsSrtpKeyAgreement": "true"])
        guard let pc = Self.factory.peerConnection(with: config, constraints: constraints, delegate: nil) else { throw Failure.unavailable }
        peer = pc
        audio = Self.factory.audioTrack(with: Self.factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)), trackId: "slai-audio")
        super.init()
        peer.delegate = self
        audio.isEnabled = true
        _ = peer.add(audio, streamIds: ["slai"])
        if videoCall {
            let source = Self.factory.videoSource()
            let track = Self.factory.videoTrack(with: source, trackId: "slai-video")
            track.isEnabled = false
            video = track
            camera = RTCCameraVideoCapturer(delegate: source)
            _ = peer.add(track, streamIds: ["slai"])
        }
    }

    private func signal(_ kind: String, _ payload: [String: Any]) -> [String: Any] {
        ["kind": kind, "round": round, "payload": payload]
    }
    func receive(_ entry: [String: Any]) async throws {
        guard !closed, let kind = entry["kind"] as? String,
              let payload = entry["payload"] as? [String: Any] else { throw Failure.invalid }
        let r = payload["_round"] as? Int ?? 1
        guard (1...2).contains(r), r >= round else { return }
        if kind == "offer" {
            guard r == round + 1, let sdp = payload["sdp"] as? String, !sdp.isEmpty else { return }
            round = r
            remoteReady = false; localReady = false; pendingLocal.removeAll()
            try await setDescription(RTCSessionDescription(type: .offer, sdp: sdp), local: false)
            guard !closed else { throw Failure.unavailable }
            remoteReady = true
            for (candidateRound, candidate) in pendingRemote where candidateRound == round {
                try await addCandidate(candidate)
            }
            pendingRemote.removeAll { $0.0 <= round }
            let answer: RTCSessionDescription = try await withCheckedThrowingContinuation { c in
                peer.answer(for: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)) { sdp, error in
                    if let sdp = sdp, error == nil { c.resume(returning: sdp) }
                    else { c.resume(throwing: Failure.description) }
                }
            }
            guard !closed else { throw Failure.unavailable }
            try await setDescription(answer, local: true)
            guard !closed else { throw Failure.unavailable }
            onSignal?(signal("answer", ["type": "answer", "sdp": answer.sdp]))
            localReady = true; pendingLocal.forEach { onSignal?($0) }; pendingLocal.removeAll()
            // Track callbacks can occur before their renderer is attached.
            for transceiver in peer.transceivers {
                if let track = transceiver.receiver.track as? RTCVideoTrack { installRemote(track) }
            }
        } else if kind == "ice", let sdp = payload["candidate"] as? String {
            let candidate = RTCIceCandidate(sdp: sdp, sdpMLineIndex: Int32(payload["sdpMLineIndex"] as? Int ?? 0), sdpMid: payload["sdpMid"] as? String)
            if r == round && remoteReady { try await addCandidate(candidate) }
            else if pendingRemote.count < 128 { pendingRemote.append((r, candidate)) }
        }
    }
    private func setDescription(_ description: RTCSessionDescription, local: Bool) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let completion: (Error?) -> Void = { error in
                if error != nil { c.resume(throwing: Failure.description) } else { c.resume() }
            }
            if local { peer.setLocalDescription(description, completionHandler: completion) }
            else { peer.setRemoteDescription(description, completionHandler: completion) }
        }
    }
    private func addCandidate(_ candidate: RTCIceCandidate) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            peer.add(candidate) { error in
                if error != nil { c.resume(throwing: Failure.description) } else { c.resume() }
            }
        }
    }
    func mute(_ value: Bool) { audio.isEnabled = !value }
    func attach(remote: RTCMTLVideoView, local: RTCMTLVideoView) {
        detach()
        remoteView = remote; localView = local
        remoteVideo?.add(remote); video?.add(local)
    }
    func detach() {
        if let remote = remoteView { remoteVideo?.remove(remote) }
        if let local = localView { video?.remove(local) }
        remoteView = nil; localView = nil
    }
    private func installRemote(_ track: RTCVideoTrack) {
        guard !closed, hasVideo, remoteVideo !== track else { return }
        if let remote = remoteView { remoteVideo?.remove(remote); track.add(remote) }
        remoteVideo = track
    }
    func setCamera(_ enabled: Bool, completion: @escaping (Bool) -> Void = { _ in }) {
        cameraRun += 1
        let run = cameraRun
        guard let video = video, let camera = camera, !closed else { completion(false); return }
        if !enabled {
            video.isEnabled = false; camera.stopCapture(); completion(false); return
        }
        guard UIApplication.shared.applicationState == .active,
              AVCaptureDevice.authorizationStatus(for: .video) == .authorized,
              let device = (RTCCameraVideoCapturer.captureDevices().first { $0.position == .front } ?? RTCCameraVideoCapturer.captureDevices().first) else { completion(false); return }
        let formats = RTCCameraVideoCapturer.supportedFormats(for: device).filter {
            let size = CMVideoFormatDescriptionGetDimensions($0.formatDescription)
            return size.width <= 1280 && size.height <= 720 && $0.videoSupportedFrameRateRanges.contains { $0.minFrameRate <= 20 && $0.maxFrameRate >= 20 }
        }
        guard let format = formats.max(by: { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width < CMVideoFormatDescriptionGetDimensions($1.formatDescription).width }) else { completion(false); return }
        camera.startCapture(with: device, format: format, fps: 20) { [weak self] error in
            Task { @MainActor in
                guard let self = self, !self.closed, self.cameraRun == run else { completion(false); return }
                let ok = error == nil && UIApplication.shared.applicationState == .active
                self.video?.isEnabled = ok
                if !ok { self.camera?.stopCapture() }
                completion(ok)
            }
        }
    }
    func close() {
        if closed { return }
        setCamera(false); closed = true; audio.isEnabled = false
        detach(); onSignal = nil; onConnection = nil; onFailure = nil
        peer.delegate = nil; peer.close(); remoteVideo = nil
    }
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        if let track = stream.videoTracks.first { Task { @MainActor [weak self] in self?.installRemote(track) } }
    }
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    nonisolated func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        Task { @MainActor [weak self] in
            guard let self = self, !self.closed else { return }
            switch newState {
            case .connected, .completed: self.onConnection?(true)
            case .disconnected: self.onConnection?(false)
            case .failed: self.onConnection?(false)
            case .closed: break
            default: break
            }
        }
    }
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {
        Task { @MainActor [weak self] in
            guard let self = self, !self.closed, self.round > 0 else { return }
            var data: [String: Any] = ["candidate": candidate.sdp, "sdpMLineIndex": Int(candidate.sdpMLineIndex)]
            if let mid = candidate.sdpMid { data["sdpMid"] = mid }
            let item = self.signal("ice", data)
            if self.localReady { self.onSignal?(item) }
            else if self.pendingLocal.count < 128 { self.pendingLocal.append(item) }
        }
    }
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) { dataChannel.close() }
    nonisolated func peerConnection(_ peerConnection: RTCPeerConnection, didAdd rtpReceiver: RTCRtpReceiver, streams: [RTCMediaStream]) {
        if let track = rtpReceiver.track as? RTCVideoTrack { Task { @MainActor [weak self] in self?.installRemote(track) } }
    }
}
