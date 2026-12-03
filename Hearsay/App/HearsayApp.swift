import SwiftUI

@main
struct HearsayApp: App {
    @State private var store: StoryStore
    @State private var viewModel: StoryViewModel

    init() {
        let store = StoryStore()
        _store = State(initialValue: store)
        _viewModel = State(initialValue: StoryViewModel(store: store))
    }

    var body: some Scene {
        WindowGroup {
            #if targetEnvironment(macCatalyst)
            PhoneCanvas { root }
                .task { PhoneShapedWindow.attach() }
            #else
            root
            #endif
        }
    }

    private var root: some View {
        RootView()
            .environment(store)
            .environment(viewModel)
            .tint(Theme.accent)
    }
}
