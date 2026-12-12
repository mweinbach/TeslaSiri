import RealityKit
import SwiftUI

/// Hosts a `VehicleStage` in a transparent RealityView so the car sits directly on the
/// page at its authored showroom, charging, or driving angle.
/// A matching still covers the canvas until it draws. On a cache miss, use `placeholder`.
///
/// One loaded stage is shared by every screen that shows the same car. Whichever screen
/// appears last hosts it: the car moves into that screen's RealityView and takes on that
/// screen's state, such as live data on the Vehicle tab or a recorded drive on Drives.
struct VehicleStageView<Placeholder: View, Overlay: View>: View {
    let spec: VehicleModelSpec
    let state: VehicleStageState
    let stage: VehicleStage
    var framingZoom: Float = 1
    var accessibilityDescription: String
    /// Light the floor independently of the transparent live render and cached still.
    var showsAmbientLight = false
    var isRendering = true
    var stillKey: VehicleStillKey?
    /// Runs every rendered frame while this view hosts the stage, before the stage moves.
    var onFrame: ((VehicleStage, Double) -> Void)?
    var onHotspot: ((VehicleHotspot) -> Void)?
    @ViewBuilder var hotspotLabel: (VehicleHotspot) -> Overlay
    @ViewBuilder var placeholder: () -> Placeholder

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var host = VehicleStageHost()
    @State private var isOnscreen = false
    @State private var viewSize: CGSize = .zero

    private var isHost: Bool { stage.hostID == ObjectIdentifier(host) }
    private var isShowingStage: Bool { isOnscreen && isHost && isRendering && host.surface?.isPresenting == true }

    var body: some View {
        ZStack {
            showroomLighting
                .opacity(showsAmbientLight && state.mode != .driving ? 1 : 0)
                .animation(reduceMotion ? nil : .smooth(duration: 0.5), value: state.mode)

            if isOnscreen && isHost && isRendering {
                VehicleStageCanvas(stage: stage, host: host, fadesEdges: state.mode == .driving)
            }

            if !isShowingStage {
                if stillKey != host.key || host.isReading {
                    AppTheme.pageBackground
                } else if let image = host.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .mask(ShowroomEdgeFade())
                        .background {
                            AppTheme.pageBackground
                            if showsAmbientLight { showroomLighting }
                        }
                        .accessibilityHidden(true)
                        .transition(.opacity)
                } else {
                    placeholder()
                        .background(AppTheme.insetSurface)
                        .transition(.opacity)
                }
            }

            if isShowingStage {
                VehicleHotspotLayer(stage: stage, viewWidth: viewSize.width, onHotspot: onHotspot, hotspotLabel: hotspotLabel)
            }
        }
        .animation(reduceMotion || !isShowingStage ? nil : .easeOut(duration: 0.24), value: isShowingStage)
        .task(id: stillKey) { await host.loadStill(stillKey) }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
            viewSize = size
            if isHost { stage.viewSize = size }
        }
        .onAppear {
            isOnscreen = true
            hostStage()
        }
        .onDisappear {
            isOnscreen = false
            stage.detach(from: host)
        }
        .onChange(of: state) { _, newValue in
            if isHost { stage.apply(newValue) }
        }
        .onChange(of: colorScheme) { _, scheme in
            if isHost { stage.setAppearance(dark: scheme == .dark) }
        }
        .onChange(of: reduceMotion) { _, value in
            if isHost { stage.reduceMotion = value }
        }
        .onChange(of: framingZoom) { _, value in
            if isHost { stage.framingZoom = value }
        }
        .task(id: spec) {
            await stage.load(spec)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityDescription)
    }

    /// Moves the shared stage into this view and applies this view's state.
    private func hostStage() {
        stage.attach(to: host)
        if let onFrame {
            let stage = stage
            stage.onFrame = { [weak stage] deltaTime in
                guard let stage else { return }
                onFrame(stage, deltaTime)
            }
        }
        stage.viewSize = viewSize
        stage.reduceMotion = reduceMotion
        stage.framingZoom = framingZoom
        stage.setAppearance(dark: colorScheme == .dark)
        stage.apply(state)
    }

    /// Keep a neutral highlight under the tires even for dark paint. Fade back to the
    /// page at both edges, including while the cached car covers the first live frame.
    private var showroomLighting: some View {
        let dark = colorScheme == .dark
        return ZStack {
            if dark {
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0),
                        .init(color: Color(white: 0.095), location: 0.26),
                        .init(color: Color(white: 0.13), location: 0.65),
                        .init(color: .clear, location: 1)
                    ],
                    startPoint: .top, endPoint: .bottom
                )
            }
            EllipticalGradient(
                colors: dark
                    ? [Color(red: 0.265, green: 0.275, blue: 0.30), .clear]
                    : [.white.opacity(0.72), .clear],
                center: UnitPoint(x: 0.46, y: 0.56),
                startRadiusFraction: 0.04, endRadiusFraction: 0.44
            )
            .scaleEffect(x: 1.75, y: 0.9)
            .clipped()
            if let paint = stage.paintHighlight {
                EllipticalGradient(
                    colors: [Color(uiColor: paint).opacity(dark ? 0.028 : 0.025), .clear],
                    center: UnitPoint(x: 0.58, y: 0.62),
                    startRadiusFraction: 0, endRadiusFraction: 0.36
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Reads projected placements here so camera motion only invalidates the callouts.
private struct VehicleHotspotLayer<Overlay: View>: View {
    let stage: VehicleStage
    let viewWidth: CGFloat
    let onHotspot: ((VehicleHotspot) -> Void)?
    @ViewBuilder var hotspotLabel: (VehicleHotspot) -> Overlay

    @State private var measuredWidths: [VehicleHotspot: CGFloat] = [:]

    var body: some View {
        let layout = resolvedCallouts(for: stage.hotspots)
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for item in layout {
                    guard let leader = item.leader else { continue }
                    var path = Path()
                    path.move(to: leader.start)
                    path.addLine(to: leader.end)
                    context.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [.primary.opacity(0.28), .primary.opacity(0.08)]),
                            startPoint: leader.start,
                            endPoint: leader.end
                        ),
                        lineWidth: 0.75
                    )
                    let dotRect = CGRect(x: leader.end.x - 1.75, y: leader.end.y - 1.75, width: 3.5, height: 3.5)
                    context.fill(Path(ellipseIn: dotRect), with: .color(.primary.opacity(0.28)))
                }
            }
            .allowsHitTesting(false)

            ForEach(layout) { item in
                Button {
                    onHotspot?(item.hotspot)
                } label: {
                    hotspotLabel(item.hotspot)
                        .fixedSize()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(onHotspot == nil)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
                    guard width > 1 else { return }
                    let current = measuredWidths[item.hotspot] ?? 0
                    if abs(current - width) > 0.5 {
                        measuredWidths[item.hotspot] = width
                    }
                }
                .position(item.labelCenter)
                .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.22), value: layout.map(\.hotspot))
    }

    private struct ResolvedCallout: Identifiable {
        let hotspot: VehicleHotspot
        var labelCenter: CGPoint
        let estimatedWidth: CGFloat
        let anchor: CGPoint
        var leader: (start: CGPoint, end: CGPoint)?

        var id: VehicleHotspot { hotspot }
    }

    /// Arranges callout pills along a clean top rail above the car and spreads out any
    /// horizontal collisions (such as Trunk and Charge Port near each other) so pills never overlap.
    private func resolvedCallouts(for placements: [VehicleHotspotPlacement]) -> [ResolvedCallout] {
        guard !placements.isEmpty else { return [] }
        let width = max(viewWidth, 1)
        let horizontalInset: CGFloat = 14
        let gap: CGFloat = 10

        var items = placements.map { placement -> ResolvedCallout in
            let fallbackWidth: CGFloat = switch placement.hotspot {
            case .lock: 36
            case .frunk: 60
            case .trunk: 60
            case .chargePort: 64
            }
            let estimatedWidth = measuredWidths[placement.hotspot] ?? fallbackWidth
            let rowY: CGFloat = placement.hotspot == .lock ? 16 : 20
            let clampedX = min(max(placement.point.x, horizontalInset + estimatedWidth / 2), width - horizontalInset - estimatedWidth / 2)
            return ResolvedCallout(
                hotspot: placement.hotspot,
                labelCenter: CGPoint(x: clampedX, y: rowY),
                estimatedWidth: estimatedWidth,
                anchor: placement.point,
                leader: nil
            )
        }

        // Sort left-to-right and push overlapping pills apart cleanly.
        items.sort { $0.labelCenter.x < $1.labelCenter.x }
        for index in 1..<items.count {
            let minCenter = items[index - 1].labelCenter.x
                + items[index - 1].estimatedWidth / 2
                + gap
                + items[index].estimatedWidth / 2
            if items[index].labelCenter.x < minCenter {
                items[index].labelCenter.x = minCenter
            }
        }
        // Pull back inside the right margin if separation overflowed right.
        if let last = items.last {
            let maxRight = width - horizontalInset - last.estimatedWidth / 2
            if last.labelCenter.x > maxRight {
                let overflow = last.labelCenter.x - maxRight
                for index in items.indices {
                    items[index].labelCenter.x = max(
                        horizontalInset + items[index].estimatedWidth / 2,
                        items[index].labelCenter.x - overflow
                    )
                }
            }
        }

        for index in items.indices {
            let center = items[index].labelCenter
            let anchor = items[index].anchor
            let startY = center.y + 16
            if anchor.y > startY + 8 {
                items[index].leader = (
                    start: CGPoint(x: center.x, y: startY),
                    end: CGPoint(x: anchor.x, y: anchor.y - 3)
                )
            }
        }
        return items
    }
}

/// The RealityView itself. Its inputs change only when the stage loads or moves between
/// screens, so per-frame state changes elsewhere (speed, scrubbing) never rebuild it.
private struct VehicleStageCanvas: View {
    let stage: VehicleStage
    let host: VehicleStageHost
    var fadesEdges: Bool = false

    @State private var surface = VehicleStageSurface()

    var body: some View {
        RealityView { content in
            content.camera = .virtual
            // SwiftUI builds a new RealityView whenever this canvas comes back (returning to
            // the tab, scrolling back into view, the app becoming active). Entities that were
            // in an earlier RealityView don't draw in a later one, so each gets its own
            // anchor and camera and the stage moves the car across.
            let anchor = Entity()
            let camera = PerspectiveCamera()
            anchor.addChild(camera)
            content.add(anchor)
            let currentSurface = surface
            currentSurface.reset()
            currentSurface.anchor = anchor
            currentSurface.camera = camera
            host.surface = currentSurface
            stage.mount(for: host)
            currentSurface.subscription = content.subscribe(to: SceneEvents.Update.self) { [weak currentSurface] event in
                let deltaTime = event.deltaTime
                if Thread.isMainThread {
                    MainActor.assumeIsolated { currentSurface?.advance(stage, host: host, by: deltaTime) }
                } else {
                    Task { @MainActor in currentSurface?.advance(stage, host: host, by: deltaTime) }
                }
            }
        } update: { content in
            if let capture = surface.capture {
                content.renderingEffects.customPostProcessing = .effect(capture)
            } else {
                content.renderingEffects.customPostProcessing = .none
            }
        }
        .mask {
            if fadesEdges {
                VehicleStageEdgeFade()
            } else {
                ShowroomEdgeFade()
            }
        }
        .accessibilityHidden(true)
    }
}

/// The still belongs to the host, not the shared stage. It survives suspension of the
/// canvas when the app backgrounds or the hero scrolls out of view.
@MainActor @Observable
final class VehicleStageHost {
    weak var surface: VehicleStageSurface?
    private(set) var key: VehicleStillKey?
    private(set) var image: UIImage?
    private(set) var isReading = false
    private(set) var needsStill = false
    private var attempts = 0

    func loadStill(_ newKey: VehicleStillKey?) async {
        if key == newKey, image != nil { return }
        key = newKey
        image = nil
        attempts = 0
        needsStill = false
        isReading = newKey != nil
        guard let newKey else { return }
        let cached = await VehicleStillCache.shared.image(for: newKey)
        guard !Task.isCancelled, key == newKey else { return }
        image = cached
        isReading = false
        needsStill = cached == nil
    }

    func save(_ frame: CIImage?, for capturedKey: VehicleStillKey) async {
        guard key == capturedKey, needsStill else { return }
        needsStill = false
        let still: UIImage? = if let frame { await VehicleStillCache.shared.save(frame, for: capturedKey) } else { nil }
        guard key == capturedKey else { return }
        image = still
        attempts += 1
        needsStill = still == nil && attempts < 3
    }
}

/// Each new RealityView must produce its own frame, even if the shared model is ready.
@MainActor @Observable
final class VehicleStageSurface {
    var anchor: Entity?
    var camera: PerspectiveCamera?
    @ObservationIgnored var subscription: EventSubscription?
    private(set) var capture: VehicleFrameCapture?
    private(set) var isPresenting = false
    @ObservationIgnored private var frames = 0
    @ObservationIgnored private var captureUnavailable = false

    func reset() {
        subscription?.cancel()
        capture = nil
        isPresenting = false
        frames = 0
        captureUnavailable = false
    }

    func advance(_ stage: VehicleStage, host: VehicleStageHost, by deltaTime: Double) {
        guard host.surface === self, stage.hostID == ObjectIdentifier(host) else { return }
        stage.tick(deltaTime)
        guard !captureUnavailable, !isPresenting || host.needsStill || capture != nil,
              stage.isReady, stage.viewSize.height > 1 else { return }
        frames += 1
        if capture != nil {
            // Never leave the cover up on a renderer that skips custom postprocessing.
            if frames > 60 {
                capture = nil
                captureUnavailable = true
                isPresenting = true
            }
            return
        }
        // RealityKit can draw the opaque body several frames before its glass and
        // transparent floor are ready. Avoid publishing that partial frame as artwork.
        guard frames >= (host.key == nil ? 2 : 12) else { return }
        guard let key = host.key else {
            // Driving and replay have no still.
            isPresenting = true
            return
        }

        // Keep an existing still over the live canvas while charging materials load.
        // On a miss, reveal the car as soon as it draws and save a settled frame later.
        let settled = stage.canCapture(key)
        if !settled && (isPresenting || (host.image != nil && frames < 120)) { return }
        let saveFrame = settled && host.needsStill
        frames = 0
        let currentAnchor = anchor
        capture = VehicleFrameCapture(copyFrame: saveFrame) { [weak self, weak stage, weak host, weak currentAnchor] frame in
            Task { @MainActor in
                guard let self, let stage, let host, host.surface === self, self.anchor === currentAnchor, self.capture != nil,
                      stage.hostID == ObjectIdentifier(host) else { return }
                self.capture = nil
                self.isPresenting = true
                if saveFrame, stage.canCapture(key) {
                    await host.save(frame, for: key)
                }
            }
        }
    }

    deinit {
        subscription?.cancel()
    }
}

private struct ShowroomEdgeFade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.88),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

/// Dissolves the scene's edges into the page so the road and floor have no hard border.
private struct VehicleStageEdgeFade: View {
    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .black, location: 0.07),
                .init(color: .black, location: 0.93),
                .init(color: .clear, location: 1)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.08),
                    .init(color: .black, location: 0.86),
                    .init(color: .clear, location: 1)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}
