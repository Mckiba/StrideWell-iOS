import SwiftUI

/// Renders the user's personal run heatmap as a full-screen background layer.
/// Falls back to a gradient for new users or on any error — never shows error UI.
///
/// Reads a shared HeatmapViewModel from the environment (injected at app startup).
/// All screens share the same instance so the rendered image is never re-generated
/// on tab switches — eliminating the flash when navigating between tabs.
struct HeatmapBackgroundView: View {

    @Environment(\.apiClient) private var apiClient
    @Environment(\.locationStore) private var locationStore
    @Environment(\.heatmapViewModel) private var sharedViewModel
    @Environment(\.colorScheme) private var colorScheme
    let userId: String

    /// Fallback for previews or contexts where no shared ViewModel is injected.
    @State private var localViewModel: HeatmapViewModel?
    @State private var locationFired = false

    /// The active ViewModel — shared takes priority, local is a safety fallback.
    private var viewModel: HeatmapViewModel? { sharedViewModel ?? localViewModel }

    /// Maps the current SwiftUI color scheme to UIKit for the snapshot renderer.
    private var uiStyle: UIUserInterfaceStyle { colorScheme == .dark ? .dark : .light }

    /// Shown until the heatmap is ready.
    private var placeholder: Color { colorScheme == .dark ? .black : AppColor.surfaceElevated }

    private var fallbackColors: [Color] {
        colorScheme == .dark
            ? [Color(hex: "#0D1117"), Color(hex: "#1A1F2E")]
            : [Color(hex: "#F7F9FC"), Color(hex: "#E6ECF4")]
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                placeholder.ignoresSafeArea()

                if let viewModel {
                    contentView(for: viewModel.state)
                        .animation(.easeIn(duration: 0.4), value: isReady(viewModel.state))
                }
            }
            .task {
                // geo.size is zero during the first layout pass — bail and let SwiftUI
                // re-enter .task once the frame is resolved.
                guard geo.size.width > 0, geo.size.height > 0 else { return }

                let vm: HeatmapViewModel
                if let shared = sharedViewModel {
                    // Shared ViewModel already exists — update size, skip if already loaded
                    vm = shared
                    vm.targetSize = geo.size
                } else {
                    // No shared ViewModel injected (e.g. preview) — create a local one
                    let newVm = HeatmapViewModel(apiClient: apiClient)
                    newVm.targetSize = geo.size
                    localViewModel = newVm
                    vm = newVm
                }

                // Already loading or loaded — don't re-trigger.
                // .error is allowed through so a transient failure can be retried.
                switch vm.state {
                case .idle, .error: break
                default: return
                }

                locationStore.requestLocation()

                if locationStore.coordinate == nil {
                    for _ in 0..<15 {
                        try? await Task.sleep(for: .milliseconds(100))
                        if locationStore.coordinate != nil { break }
                    }
                    // Signing out removes this view while it waits.
                    guard !Task.isCancelled else { return }
                }

                let coord = locationStore.coordinate
                locationFired = coord != nil
                vm.load(userId: userId, userLocation: coord, userInterfaceStyle: uiStyle)
            }
            .onAppear {
                // Within-session recovery: if a transient failure set state to .error,
                // retry whenever the view becomes visible again (e.g. returning to a tab).
                guard let vm = viewModel, case .error = vm.state else { return }
                vm.load(userId: userId, userLocation: locationStore.coordinate, userInterfaceStyle: uiStyle)
            }
            .onChange(of: locationStore.didReceiveLocation) { _, received in
                guard received, !locationFired, let vm = viewModel else { return }
                locationFired = true
                vm.invalidateAndRegenerate(userId: userId, userLocation: locationStore.coordinate,
                                           userInterfaceStyle: uiStyle)
            }
            .onChange(of: colorScheme) { _, _ in
                guard let vm = viewModel else { return }
                vm.invalidateAndRegenerate(userId: userId, userLocation: locationStore.coordinate,
                                           userInterfaceStyle: uiStyle)
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func contentView(for state: HeatmapState) -> some View {
        switch state {
        case .idle, .loading:
            placeholder.ignoresSafeArea()

        case .ready(let image):
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .ignoresSafeArea()
                .overlay(colorScheme == .dark
                    ? Color(hex: "#121212").opacity(0.88)
                    : Color.white.opacity(0.85))
                .transition(.opacity)

        case .insufficient, .error:
            LinearGradient(
                colors: fallbackColors,
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()
        }
    }

    private func isReady(_ state: HeatmapState) -> Bool {
        if case .ready = state { return true }
        return false
    }
}
