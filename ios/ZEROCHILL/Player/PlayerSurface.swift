import SwiftUI
import AVKit

/// UIView backed by an AVPlayerLayer. Used with custom controls and PiP.
final class PlayerLayerUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }
}

/// Hosts the AVPlayerLayer and an AVPictureInPictureController for the player.
struct PlayerSurface: UIViewRepresentable {
    let player: AVPlayer
    let model: PlayerViewModel
    var allowsPiP: Bool = true

    func makeUIView(context: Context) -> PlayerLayerUIView {
        let view = PlayerLayerUIView()
        view.backgroundColor = .black
        view.playerLayer.player = player
        view.playerLayer.videoGravity = .resizeAspect
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ uiView: PlayerLayerUIView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
        context.coordinator.attach(to: uiView)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(model: model, allowsPiP: allowsPiP)
    }

    final class Coordinator: NSObject, AVPictureInPictureControllerDelegate {
        private let model: PlayerViewModel
        let allowsPiP: Bool
        private weak var view: PlayerLayerUIView?
        private var pipController: AVPictureInPictureController?

        init(model: PlayerViewModel, allowsPiP: Bool) {
            self.model = model
            self.allowsPiP = allowsPiP
        }

        func attach(to view: PlayerLayerUIView) {
            let isNewView = self.view !== view
            self.view = view
            if allowsPiP, pipController == nil, AVPictureInPictureController.isPictureInPictureSupported() {
                view.layoutIfNeeded()
                let controller = AVPictureInPictureController(playerLayer: view.playerLayer)
                controller?.delegate = self
                controller?.canStartPictureInPictureAutomaticallyFromInline = true
                pipController = controller
                let attached = controller
                Task { @MainActor [model] in
                    model.attachPiPController(attached)
                }
            } else if isNewView, let controller = pipController {
                controller.delegate = self
            }
        }

        func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            Task { @MainActor [model] in
                model.pipDidStart()
            }
        }

        func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
            Task { @MainActor [model] in
                model.pipDidStop()
            }
        }

        func pictureInPictureController(
            _ pictureInPictureController: AVPictureInPictureController,
            failedToStartPictureInPictureWithError error: Error
        ) {
            let message = error.localizedDescription
            Task { @MainActor [model] in
                model.pipDidFail(message)
            }
        }

        func pictureInPictureController(
            _ pictureInPictureController: AVPictureInPictureController,
            restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
        ) {
            Task { @MainActor [model] in
                model.pipRestoreUI()
                completionHandler(true)
            }
        }
    }
}
