import SceneKit
import SwiftUI

/// Voiture en 3D sur un plateau qui tourne lentement ; on peut aussi la tourner au doigt.
struct CarPreview: UIViewRepresentable {
    let style: CarStyle

    final class Coordinator {
        let turntable = SCNNode()
        var modelID: String?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        let scene = SCNScene()
        view.scene = scene
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.minimumVerticalAngle = 5
        view.defaultCameraController.maximumVerticalAngle = 70

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 34 // la plus longue voiture tient en entier, aileron compris
        camera.camera?.projectionDirection = .horizontal
        camera.position = SCNVector3(5.0, 3.2, 7.4)
        camera.look(at: SCNVector3(0, 0.35, 0))
        scene.rootNode.addChildNode(camera)

        let sun = SCNNode()
        sun.light = SCNLight()
        sun.light?.type = .directional
        sun.light?.intensity = 1100
        sun.light?.castsShadow = true
        sun.light?.shadowRadius = 6
        sun.light?.shadowColor = UIColor.black.withAlphaComponent(MapTheme.current.standShadow)
        sun.eulerAngles = SCNVector3(-1.0, 0.6, 0)
        scene.rootNode.addChildNode(sun)
        let sky = SCNNode()
        sky.light = SCNLight()
        sky.light?.type = .ambient
        sky.light?.intensity = 500
        sky.light?.color = UIColor(hex: 0xDCE4FF)
        scene.rootNode.addChildNode(sky)

        let floor = SCNNode(geometry: SCNCylinder(radius: 2.9, height: 0.06))
        floor.position.y = -0.03
        floor.geometry?.firstMaterial?.lightingModel = .lambert
        floor.geometry?.firstMaterial?.diffuse.contents = MapTheme.current.stand
        (floor.geometry as? SCNCylinder)?.radialSegmentCount = 96
        scene.rootNode.addChildNode(floor)

        let turntable = context.coordinator.turntable
        if !UIAccessibility.isReduceMotionEnabled {
            turntable.runAction(.repeatForever(.rotateBy(x: 0, y: 2 * .pi, z: 0, duration: 24)))
        }
        scene.rootNode.addChildNode(turntable)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        let coordinator = context.coordinator
        if coordinator.modelID != style.modelID {
            coordinator.modelID = style.modelID
            coordinator.turntable.childNodes.forEach { $0.removeFromParentNode() }
            if let car = style.model.url.flatMap(CarNode.load) { coordinator.turntable.addChildNode(car) }
        }
        CarNode.paint(coordinator.turntable, with: style)
    }
}
