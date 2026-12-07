import SwiftUI

/// Reserve the showroom space without showing another car on a cache miss.
struct VehicleHeroArtwork: View {
    var isLoading = false

    var body: some View {
        AppTheme.pageBackground
            .overlay {
                if isLoading {
                    ProgressView()
                } else {
                    Image(systemName: "car.side")
                        .font(.largeTitle)
                        .foregroundStyle(.tertiary)
                }
            }
            .accessibilityHidden(true)
    }
}
