import SwiftUI
import SceneKit

/// Holographic Earth + energy field centerpiece.
/// Uses SceneKit for a real 3D globe. Optional Earth texture asset improves fidelity.
struct OrbVisualizerView: View {
    let state: AssistantState

    var body: some View {
        ZStack {
            // Outer atmospheric bloom
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            accent.opacity(0.35),
                            accent.opacity(0.12),
                            accent.opacity(0.03),
                            Color.clear
                        ],
                        center: .center,
                        startRadius: 60,
                        endRadius: 220
                    )
                )
                .blur(radius: 20)
                .scaleEffect(1.15)

            // SceneKit Earth + rings + pedestal
            GeometryReader { proxy in
                EarthSceneView(accent: accent)
                    .frame(
                        width: proxy.size.width * 1.4,
                        height: proxy.size.height * 1.4
                    )
                    .position(
                        x: proxy.size.width / 2,
                        y: proxy.size.height / 2
                    )
            }

            // Title treatment overlaid on lower portion of globe (reference style)
            VStack(spacing: 4) {
                Spacer()
                Text("J.A.R.V.I.S.")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [.white, accent.opacity(0.95)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .tracking(6)
                    .shadow(color: accent.opacity(0.8), radius: 12)
                    .shadow(color: accent.opacity(0.4), radius: 24)

                Text("YOUR PERSONAL AI ASSISTANT")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(accent.opacity(0.85))
                    .tracking(2.2)
                    .shadow(color: accent.opacity(0.5), radius: 6)
            }
            .padding(.bottom, 36)
            .allowsHitTesting(false)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var accent: Color {
        switch state {
        case .idle, .listening, .speaking: return JARVISTheme.Colors.cyan
        case .thinking, .executing: return JARVISTheme.Colors.blue
        case .waiting: return JARVISTheme.Colors.blueSoft
        case .error: return JARVISTheme.Colors.statusError
        }
    }
}

// MARK: - SceneKit Earth

struct EarthSceneView: NSViewRepresentable {
    var accent: Color

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = buildScene()
        view.backgroundColor = .clear
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.layer?.backgroundColor = NSColor.clear.cgColor
        view.isPlaying = true
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        view.antialiasingMode = .multisampling4X
        return view
    }

    func updateNSView(_ nsView: SCNView, context: Context) {
        // Accent updates could recolor rings if needed later
    }

    private func buildScene() -> SCNScene {
        let scene = SCNScene()
        scene.background.contents = NSColor.clear

        // Camera
        let cameraNode = SCNNode()
        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 49
        cameraNode.position = SCNVector3(0, 0.05, 4.4)
        scene.rootNode.addChildNode(cameraNode)

        // Key light (cyan holographic)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.color = NSColor(red: 0.55, green: 0.9, blue: 1.0, alpha: 1)
        key.light?.intensity = 650
        key.eulerAngles = SCNVector3(-0.6, 0.8, 0)
        scene.rootNode.addChildNode(key)

        // Fill
        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.color = NSColor(red: 0.2, green: 0.5, blue: 1.0, alpha: 1)
        fill.light?.intensity = 120
        fill.position = SCNVector3(-2, 1, 2)
        scene.rootNode.addChildNode(fill)

        // Ambient
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.color = NSColor(red: 0.05, green: 0.1, blue: 0.2, alpha: 1)
        ambient.light?.intensity = 80
        scene.rootNode.addChildNode(ambient)

        // Earth group (rotates)
        let earthGroup = SCNNode()
        scene.rootNode.addChildNode(earthGroup)

        // Earth sphere
        let earth = SCNSphere(radius: 0.86)
        earth.segmentCount = 192
        let earthMat = SCNMaterial()

        // Prefer bundled texture if present; otherwise procedural holographic look
        let bundledEarthURL = Bundle.module.url(
            forResource: "earth-day",
            withExtension: "jpg"
        )
        let bundledEarthImage = bundledEarthURL.flatMap {
            NSImage(contentsOf: $0)
        }

        if let img = bundledEarthImage
            ?? NSImage(named: "earth_day")
            ?? NSImage(named: "Earth") {
            earthMat.diffuse.contents = img
            earthMat.metalness.contents = 0.0
            earthMat.roughness.contents = 0.88
        } else {
            // Procedural holographic Earth (blue oceans + brighter land suggestion)
            earthMat.diffuse.contents = NSColor(red: 0.05, green: 0.22, blue: 0.48, alpha: 1)
            earthMat.emission.contents = NSColor(red: 0.0, green: 0.45, blue: 0.75, alpha: 1)
            earthMat.emission.intensity = 0.35
            earthMat.metalness.contents = 0.15
            earthMat.roughness.contents = 0.65
        }
        earthMat.lightingModel = .physicallyBased
        earthMat.shininess = 0.4
        earth.firstMaterial = earthMat

        let earthNode = SCNNode(geometry: earth)
        earthGroup.addChildNode(earthNode)

        // Atmosphere shell
        let atmo = SCNSphere(radius: 0.90)
        atmo.segmentCount = 64
        let atmoMat = SCNMaterial()
        atmoMat.diffuse.contents = NSColor(red: 0.2, green: 0.7, blue: 1.0, alpha: 0.12)
        atmoMat.transparency = 0.55
        atmoMat.writesToDepthBuffer = false
        atmoMat.blendMode = .add
        atmo.firstMaterial = atmoMat
        let atmoNode = SCNNode(geometry: atmo)
        earthGroup.addChildNode(atmoNode)

        // Outer glow shell
        let glow = SCNSphere(radius: 0.96)
        glow.segmentCount = 48
        let glowMat = SCNMaterial()
        glowMat.diffuse.contents = NSColor(red: 0.0, green: 0.85, blue: 1.0, alpha: 0.08)
        glowMat.transparency = 0.7
        glowMat.writesToDepthBuffer = false
        glowMat.blendMode = .add
        glow.firstMaterial = glowMat
        let glowNode = SCNNode(geometry: glow)
        earthGroup.addChildNode(glowNode)

        // Orbital rings (tilted)
        for i in 0..<4 {
            let ring = makeRing(
                radius: 1.12 + CGFloat(i) * 0.15,
                thickness: 0.006 + CGFloat(i) * 0.002,
                opacity: 0.48 - Double(i) * 0.10
            )
            ring.eulerAngles = SCNVector3(
                Float.pi / 2.4,
                Float(i) * 0.4,
                Float(i) * 0.25
            )
            // Independent slow rotation
            let spin = SCNAction.repeatForever(
                SCNAction.rotateBy(x: 0, y: CGFloat(i % 2 == 0 ? 1 : -1) * 0.35, z: 0, duration: 8 + Double(i) * 2)
            )
            ring.runAction(spin)
            scene.rootNode.addChildNode(ring)
        }

        // Pedestal base rings (horizontal ellipses approximated as thin tori scaled)
        for i in 0..<3 {
            let base = makeRing(
                radius: 0.7 + CGFloat(i) * 0.28,
                thickness: 0.02,
                opacity: 0.55 - Double(i) * 0.12
            )
            base.position = SCNVector3(0, -1.35 - Float(i) * 0.08, 0)
            base.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            base.scale = SCNVector3(1, 1, 0.22) // flatten into ellipse-like
            scene.rootNode.addChildNode(base)
        }

        // Soft pedestal light disc
        let disc = SCNCylinder(radius: 1.1, height: 0.02)
        let discMat = SCNMaterial()
        discMat.diffuse.contents = NSColor(red: 0.0, green: 0.7, blue: 1.0, alpha: 0.15)
        discMat.emission.contents = NSColor(red: 0.0, green: 0.8, blue: 1.0, alpha: 0.4)
        discMat.emission.intensity = 0.6
        discMat.transparency = 0.5
        discMat.writesToDepthBuffer = false
        discMat.blendMode = .add
        disc.firstMaterial = discMat
        let discNode = SCNNode(geometry: disc)
        discNode.position = SCNVector3(0, -1.32, 0)
        scene.rootNode.addChildNode(discNode)

        // Earth rotation
        let rotate = SCNAction.repeatForever(SCNAction.rotateBy(x: 0, y: 1, z: 0, duration: 36))
        earthGroup.runAction(rotate)

        return scene
    }

    private func makeRing(radius: CGFloat, thickness: CGFloat, opacity: Double) -> SCNNode {
        let torus = SCNTorus(ringRadius: radius, pipeRadius: thickness)
        torus.ringSegmentCount = 96
        torus.pipeSegmentCount = 16
        let mat = SCNMaterial()
        mat.diffuse.contents = NSColor(red: 0.0, green: 0.9, blue: 1.0, alpha: CGFloat(opacity))
        mat.emission.contents = NSColor(red: 0.0, green: 0.85, blue: 1.0, alpha: 1)
        mat.emission.intensity = 0.9
        mat.lightingModel = .constant
        torus.firstMaterial = mat
        return SCNNode(geometry: torus)
    }
}

#Preview {
    ZStack {
        JARVISTheme.Colors.backgroundPrimary
        OrbVisualizerView(state: .idle)
    }
    .frame(width: 500, height: 500)
    .preferredColorScheme(.dark)
}
