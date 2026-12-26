import UIKit
import WebRTC

@MainActor
final class NativeCallViewController: UIViewController {
    private let video: Bool
    private let nameLabel = UILabel(), residenceLabel = UILabel(), stateLabel = UILabel()
    private let remote = RTCMTLVideoView(frame: .zero), local = RTCMTLVideoView(frame: .zero)
    private let muteButton = UIButton(type: .system), speakerButton = UIButton(type: .system), cameraButton = UIButton(type: .system)
    private weak var peer: NativeRTC?
    private var timer: Timer?
    private var connected: Date?, ready = false
    var onMute: (() -> Void)?, onSpeaker: (() -> Void)?, onCamera: (() -> Void)?, onEnd: (() -> Void)?
    init(video: Bool) { self.video = video; super.init(nibName: nil, bundle: nil) }
    required init?(coder: NSCoder) { fatalError("Programmatic view") }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.07, green: 0.19, blue: 0.29, alpha: 1)
        let title = UILabel(); title.text = video ? "Video call" : "Voice call"
        for (label, size, weight) in [(title, 18.0, UIFont.Weight.semibold), (nameLabel, 30.0, .bold), (residenceLabel, 18.0, .regular), (stateLabel, 20.0, .semibold)] {
            label.font = .systemFont(ofSize: size, weight: weight); label.textColor = .white
            label.numberOfLines = 2; label.textAlignment = .center; label.adjustsFontForContentSizeCategory = true
        }
        let mark = UIImageView(image: UIImage(named: "AppMark")); mark.contentMode = .scaleAspectFit
        mark.heightAnchor.constraint(equalToConstant: 64).isActive = true
        let stack = UIStackView(arrangedSubviews: [title,mark,nameLabel,residenceLabel,stateLabel])
        stack.axis = .vertical; stack.spacing = 12; stack.alignment = .fill
        if video {
            let frame = UIView(); frame.backgroundColor = .black; frame.layer.cornerRadius = 16; frame.clipsToBounds = true
            remote.videoContentMode = .scaleAspectFit; local.videoContentMode = .scaleAspectFill
            for renderer in [remote,local] { renderer.translatesAutoresizingMaskIntoConstraints = false; frame.addSubview(renderer) }
            NSLayoutConstraint.activate([remote.topAnchor.constraint(equalTo: frame.topAnchor), remote.bottomAnchor.constraint(equalTo: frame.bottomAnchor), remote.leadingAnchor.constraint(equalTo: frame.leadingAnchor), remote.trailingAnchor.constraint(equalTo: frame.trailingAnchor), local.widthAnchor.constraint(equalToConstant: 80), local.heightAnchor.constraint(equalToConstant: 104), local.trailingAnchor.constraint(equalTo: frame.trailingAnchor,constant: -8), local.bottomAnchor.constraint(equalTo: frame.bottomAnchor,constant: -8), frame.heightAnchor.constraint(equalToConstant: 180)])
            stack.addArrangedSubview(frame)
        }
        func style(_ button: UIButton, _ label: String, _ icon: String, color: UIColor = UIColor(red: 0.16,green: 0.35,blue: 0.48,alpha: 1), action: @escaping () -> Void) {
            var config = UIButton.Configuration.filled()
            config.title = label; config.image = UIImage(systemName: icon); config.imagePadding = 8
            config.baseForegroundColor = .white; config.baseBackgroundColor = color; config.cornerStyle = .large
            button.configuration = config; button.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
            button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        }
        style(muteButton,"Mute","mic.slash") { [weak self] in self?.onMute?() }
        style(speakerButton,"Speaker","speaker.wave.2") { [weak self] in self?.onSpeaker?() }
        let controls = UIStackView(arrangedSubviews: [muteButton,speakerButton]); controls.spacing = 12; controls.distribution = .fillEqually
        stack.addArrangedSubview(controls)
        if video { style(cameraButton,"Turn camera on","video") { [weak self] in self?.onCamera?() }; stack.addArrangedSubview(cameraButton) }
        let end = UIButton(type: .system)
        style(end,"End call","phone.down.fill",color: UIColor(red: 0.75,green: 0.12,blue: 0.19,alpha: 1)) { [weak self] in self?.onEnd?() }
        stack.addArrangedSubview(end)
        let scroll = UIScrollView(); scroll.translatesAutoresizingMaskIntoConstraints = false; stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll); scroll.addSubview(stack)
        NSLayoutConstraint.activate([scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor), scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor), scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor), stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor,constant: 24), stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor,constant: -24), stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor,constant: 24), stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor,constant: -24), stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor,constant: -48)])
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in Task { @MainActor in self?.tick() } }
    }
    override func viewDidDisappear(_ animated: Bool) { super.viewDidDisappear(animated); timer?.invalidate(); timer = nil }
    func attach(_ peer: NativeRTC) { if self.peer !== peer { self.peer = peer; peer.attach(remote: remote, local: local) } }
    func update(name: String, residence: String, connected: Date?, ready: Bool, muted: Bool, speaker: Bool, camera: Bool) {
        loadViewIfNeeded()
        nameLabel.text = name; residenceLabel.text = residence
        self.connected = connected; self.ready = ready
        muteButton.configuration?.title = muted ? "Unmute" : "Mute"
        speakerButton.configuration?.title = speaker ? "Speaker off" : "Speaker"
        cameraButton.configuration?.title = camera ? "Turn camera off" : "Turn camera on"
        tick()
    }
    private func tick() {
        if let started = connected {
            let seconds = max(0,Int(Date().timeIntervalSince(started)))
            stateLabel.text = ready ? String(format: "Connected  %02d:%02d",seconds/60,seconds%60) : "Reconnecting…"
        } else { stateLabel.text = "Connecting…" }
    }
}
