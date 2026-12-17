import MindWheelCore
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        @Bindable var confirm = app.confirmations
        Group {
            switch app.connection.state {
            case .notPaired:
                NavigationStack { PairingView(firstTime: true) }
            case .unauthorized(let message):
                NavigationStack { PairingView(firstTime: false, problem: message) }
            default:
                MainView(mode: app.mode)
            }
        }
        .alert("Are you sure?", isPresented: Binding(get: { app.confirmations.pending != nil }, set: { if !$0 { app.confirmations.answer(false) } }),
               presenting: app.confirmations.pending) { _ in
            Button("Yes") { app.confirmations.answer(true) }
            Button("No", role: .cancel) { app.confirmations.answer(false) }
        } message: { q in Text(q.text) }
    }
}

/// Where the user is, in both modes (`NavState`): the drawer picks places, each place keeps its own stack. Back, the
/// drawer and Plan | Build ask the screen on top first when it asks before it is left (`gate`).
@MainActor
@Observable
final class Navigator {
    var state: NavState
    @ObservationIgnored let gate = LeaveGate()
    /// The navigator on screen, for the swipe back.
    static weak var shown: Navigator?

    init(mode: Mode) { state = NavState(mode: mode) }

    func go(_ r: Route) { state.go(r) }
    func replace(_ r: Route) { state.replace(r) }
    func select(_ root: Route) { gate.leave { self.state.select(root) } }
    func switchMode(_ m: Mode) { gate.leave { self.state.switchMode(m) } }
    /// A place of `mode`'s sidebar, from the drawer: switches to that mode and opens it there.
    func open(_ root: Route, in mode: Mode) {
        gate.leave {
            self.state.switchMode(mode)
            self.state.select(root)
        }
    }
    func back() { gate.leave { self.state.back() } }

    func openFromDrawer(_ r: Route) {
        guard r != state.top else { return }
        gate.leave { self.state.openFromDrawer(r) }
    }

    /// Whether a swipe back may start: not while the screen on top asks first; then its question shows instead,
    /// and answering it goes back.
    func swipeBackMayStart() -> Bool {
        var deciding = true
        var allowed = false
        gate.leave {
            if deciding { allowed = true } else { self.state.back() }
        }
        deciding = false
        return allowed
    }
}

/// The paired app. Navigation is a drawer: opened from the ☰ button on a phone, always open beside the content on an
/// iPad or a wide window, as on Android.
struct MainView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var size
    @State private var navigator: Navigator
    @State private var drawerOpen = false

    init(mode: Mode) { _navigator = State(initialValue: Navigator(mode: mode)) }

    var body: some View {
        GeometryReader { geo in
            if size == .regular {
                HStack(spacing: 0) {
                    DrawerContent(visible: true, close: {})
                        .frame(width: 300)
                        .background(Brand.card.ignoresSafeArea())
                    Divider().ignoresSafeArea()
                    stack(openDrawer: nil)
                }
            } else {
                ZStack(alignment: .leading) {
                    stack(openDrawer: { drawerOpen = true })
                    if drawerOpen {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .onTapGesture { drawerOpen = false }
                            .accessibilityLabel("Close navigation")
                            .accessibilityAddTraits(.isButton)
                            .transition(.opacity)
                        DrawerContent(visible: drawerOpen, close: { drawerOpen = false })
                            .frame(width: min(340, geo.size.width * 0.86))
                            .background(Brand.background.ignoresSafeArea())
                            .gesture(DragGesture().onEnded { if $0.translation.width < -60 { drawerOpen = false } })
                            .transition(.move(edge: .leading))
                    }
                }
                .animation(.easeOut(duration: 0.25), value: drawerOpen)
            }
        }
        .environment(navigator)
        .modifier(EndLiveWhenLeft(state: navigator.state))
        .onChange(of: navigator.state.mode) { _, m in if app.mode != m { app.setMode(m) } }
        .onChange(of: app.mode) { _, m in if navigator.state.mode != m { navigator.state.switchMode(m) } }
        .onChange(of: app.connection.active?.fingerprint) { _, _ in navigator.state.restart() }
        .onChange(of: app.connection.lastHello?.instance?.id) { old, new in
            guard let old, let new, old != new else { return }
            let onInstances = navigator.state.top == .instances
            navigator.state.restart()
            if onInstances { navigator.go(.instances) }
        }
        .onChange(of: app.pendingRoute) { _, r in openPending(r) }
        .onAppear {
            Navigator.shown = navigator
            openPending(app.pendingRoute)
            #if DEBUG
            if ProcessInfo.processInfo.environment["MINDWHEEL_DRAWER"] == "1" { drawerOpen = true }
            #endif
        }
    }

    private func openPending(_ r: Route?) {
        guard let r else { return }
        app.pendingRoute = nil
        drawerOpen = false
        navigator.go(r)
    }

    private var placeKey: String { "\(navigator.state.mode.rawValue)|\(String(describing: navigator.state.place.root))" }

    private func stack(openDrawer: (() -> Void)?) -> some View {
        NavigationStack(path: Binding(get: { navigator.state.place.path }, set: { navigator.state.setPath($0) })) {
            RouteView(route: navigator.state.place.root, isRoot: true, go: navigator.go, replace: navigator.replace)
                .navigationDestination(for: Route.self) { r in
                    RouteView(route: r, isRoot: false, go: navigator.go, replace: navigator.replace)
                }
        }
        .id(placeKey)
        .environment(\.openDrawer, openDrawer)
    }
}

/// One screen, with what every screen has: the navigation button, then under the top bar the connection and a usage
/// limit when they need saying, and messages.
struct RouteView: View {
    @Environment(AppModel.self) private var app
    @Environment(Navigator.self) private var navigator
    @Environment(\.openDrawer) private var openDrawer
    let route: Route
    let isRoot: Bool
    let go: (Route) -> Void
    var replace: (Route) -> Void = { _ in }

    var body: some View {
        ScreenView(route: route)
            .labelStyle(.titleAndIcon)
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .safeAreaInset(edge: .top, spacing: 0) {
                VStack(spacing: 0) {
                    ConnectionBanner()
                    LimitBanner()
                    NoticeBar(go: go)
                }
            }
            .navigationBarBackButtonHidden(true)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !isRoot {
                        NavButton(up: true) { navigator.back() }
                    } else if let openDrawer {
                        NavButton(up: false, action: openDrawer)
                    }
                }
            }
            .environment(\.navigate, go)
            .environment(\.replaceScreen, replace)
    }
}

/// Live voice talks in one session: once that session isn't on the way back any more (the user went back from it,
/// or to another place or mode), it stops talking and listening. A new chat being started live counts as its session.
private struct EndLiveWhenLeft: ViewModifier {
    @Environment(AppModel.self) private var app
    let state: NavState

    func body(content: Content) -> some View {
        let live = app.live.chat
        let v = app.voice!
        let voiceOn = v.active || v.starting
        let talking = (live.active ? live.session : nil) ?? (voiceOn ? v.session : nil)
        let startingNew = (live.active && live.fromNew && live.session == nil) || (voiceOn && v.newSession != nil && v.session == nil)
        let keeps = state.keepsLive(talking: talking, startingNew: startingNew)
        content.onChange(of: keeps) { _, now in if !now { app.live.end() } }
    }
}

private struct NavigateKey: EnvironmentKey {
    static let defaultValue: (Route) -> Void = { _ in }
}

private struct ReplaceKey: EnvironmentKey {
    static let defaultValue: (Route) -> Void = { _ in }
}

private struct OpenDrawerKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    /// Opens a screen on top of the current place's stack.
    var navigate: (Route) -> Void {
        get { self[NavigateKey.self] }
        set { self[NavigateKey.self] = newValue }
    }

    /// Opens a screen in place of the current one (a finished recording becomes its meeting).
    var replaceScreen: (Route) -> Void {
        get { self[ReplaceKey.self] }
        set { self[ReplaceKey.self] = newValue }
    }

    /// Opens the navigation drawer; nil where it is always open beside the content.
    var openDrawer: (() -> Void)? {
        get { self[OpenDrawerKey.self] }
        set { self[OpenDrawerKey.self] = newValue }
    }
}

@MainActor
private enum NavButtonMemory {
    static var lastUp = false
}

/// The top bar's one navigation button: on a place's root the menu, which opens the drawer; deeper in a back arrow,
/// one level up. The three bars turn into the arrow on the way in and back on the way out.
struct NavButton: View {
    let up: Bool
    let action: () -> Void
    @State private var progress: CGFloat

    init(up: Bool, action: @escaping () -> Void) {
        self.up = up
        self.action = action
        _progress = State(initialValue: NavButtonMemory.lastUp ? 1 : 0)
    }

    var body: some View {
        Button(action: action) {
            MenuArrow(progress: progress)
                .stroke(style: StrokeStyle(lineWidth: 2, lineCap: .butt))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(up ? "Back" : "Open navigation")
        .onAppear {
            NavButtonMemory.lastUp = up
            withAnimation(.easeInOut(duration: 0.32)) { progress = up ? 1 : 0 }
        }
    }
}

/// Three bars at `progress` 0, a back arrow at 1, and every shape between: the middle bar shortens into the shaft,
/// the outer ones swing in to make the head, and the whole turns half a circle. Drawn on a 24-point grid.
struct MenuArrow: Shape {
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let u = min(rect.width, rect.height) / 24
        let p = min(max(progress, 0), 1)
        func lerp(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * p }
        let thickness = 2 * u
        let bar = 18 * u
        let headBar = lerp(bar, 8 * u * sqrt(2))
        let shaft = lerp(bar, 16 * u)
        let shaftCut = lerp(0, thickness / 2)
        let angle = lerp(0, 45) * .pi / 180
        let dx = headBar * cos(angle)
        let dy = headBar * sin(angle)
        let spread = lerp(5 * u, 0)
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let edge = c.x - shaft / 2
        var path = Path()
        path.move(to: CGPoint(x: edge + shaftCut, y: c.y))
        path.addLine(to: CGPoint(x: edge + shaft, y: c.y))
        path.move(to: CGPoint(x: edge, y: c.y - spread))
        path.addLine(to: CGPoint(x: edge + dx, y: c.y - spread - dy))
        path.move(to: CGPoint(x: edge, y: c.y + spread))
        path.addLine(to: CGPoint(x: edge + dx, y: c.y + spread + dy))
        let turn = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: (1 - p) * .pi).translatedBy(x: -c.x, y: -c.y)
        return path.applying(turn)
    }
}

/// While a usage limit is reached: an amber banner with an hourglass, on every screen, until it is lifted.
struct LimitBanner: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let u = app.usage, u.limited {
            let b = u.banner() ?? (heading: "\(u.brain)'s limit is reached", text: "")
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "hourglass").foregroundStyle(Brand.waiting)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.heading).font(.subheadline.weight(.semibold)).accessibilityAddTraits(.isHeader)
                    if !b.text.isEmpty { Text(b.text).font(.subheadline) }
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Brand.onWaitingContainer)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Brand.waitingContainer, in: RoundedRectangle(cornerRadius: 12))
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.bar)
        }
    }
}

/// A usage limit in a line, in amber with an hourglass: where it stopped a session, or why the message box waits.
struct LimitLine: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hourglass").foregroundStyle(Brand.waiting)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .foregroundStyle(Brand.onWaitingContainer)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Brand.waitingContainer, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Swipe back keeps working with the system back button hidden for the navigation button. In the app's own stack (not
/// in a sheet) it asks the screen on top first, as back does.
extension UINavigationController: @retroactive UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard viewControllers.count > 1 else { return false }
        return presentingViewController != nil || Navigator.shown?.swipeBackMayStart() != false
    }
}
