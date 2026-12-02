import SwiftUI

struct ContentView: View {
    var reduxStore: Store<AppState, AppAction>
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        // Check initialization error first (prevents app startup entirely)
        if let initializationError = reduxStore.state.initializationError {
            InitializationErrorView(errorMessage: initializationError)
                .environment(\.reduxStore, reduxStore)
        }
        // Show loading state while initializing
        else if !reduxStore.state.isInitializationComplete {
            ZStack {
                LinearGradient(
                    gradient: Gradient(colors: [
                        Color(.systemBackground),
                        Color(.systemGray6)
                    ]),
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .ignoresSafeArea()

                VStack(spacing: 16) {
                    ProgressView()
                        .scaleEffect(1.5)
                        .tint(.blue)

                    Text("Initializing App...")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(.secondary)
                }
            }
        }
        // Show normal app content after successful initialization
        else {
            ZStack {
                // Adaptive root navigation: a bottom tab bar on iPhone and in compact-width
                // iPad windows; a top tab bar that converts into a sidebar in
                // regular-width iPad windows. Selection lives in Redux state, so resizing a
                // window never loses the current destination.
                // Mock Data Mode banner is a real row above the TabView (not an overlay or
                // inset) so the floating iPad tab bar and toolbars lay out below it.
                VStack(spacing: 0) {
                    if reduxStore.state.isMockDataModeEnabled {
                        MockDataModeBanner {
                            Task {
                                await reduxStore.dispatch(action: .appLifecycle(.tabSelected(.settings)))
                            }
                        }
                    }

                    TabView(selection: Binding(
                        get: { reduxStore.state.selectedTab },
                        set: { tab in
                            Task {
                                await reduxStore.dispatch(action: .appLifecycle(.tabSelected(tab)))
                            }
                        }
                    )) {
                        SwiftUI.Tab(Tab.today.displayName, systemImage: Tab.today.iconName, value: Tab.today) {
                            TodayView()
                        }

                        SwiftUI.Tab(Tab.schedule.displayName, systemImage: Tab.schedule.iconName, value: Tab.schedule) {
                            ScheduleView()
                        }

                        SwiftUI.Tab(Tab.shiftTypes.displayName, systemImage: Tab.shiftTypes.iconName, value: Tab.shiftTypes) {
                            ShiftTypesView()
                        }

                        SwiftUI.Tab(Tab.locations.displayName, systemImage: Tab.locations.iconName, value: Tab.locations) {
                            LocationsView()
                        }

                        SwiftUI.Tab(Tab.changeLog.displayName, systemImage: Tab.changeLog.iconName, value: Tab.changeLog) {
                            ChangeLogView()
                        }

                        SwiftUI.Tab(Tab.settings.displayName, systemImage: Tab.settings.iconName, value: Tab.settings) {
                            SettingsView()
                        }

                        SwiftUI.Tab(Tab.about.displayName, systemImage: Tab.about.iconName, value: Tab.about) {
                            AboutView()
                        }
                    }
                    .tabViewStyle(.sidebarAdaptable)
                    // A sheet in compact width (iPhone), a side column on iPad.
                    .inspector(isPresented: Binding(
                        get: { reduxStore.state.assistant.isPresented },
                        set: { isPresented in
                            guard isPresented != reduxStore.state.assistant.isPresented else { return }
                            Task {
                                await reduxStore.dispatch(action: .assistant(.sheetToggled(isPresented)))
                            }
                        }
                    )) {
                        AssistantView()
                            .environment(\.reduxStore, reduxStore)
                    }
                }
                .environment(\.reduxStore, reduxStore)
                .disabled(!reduxStore.state.isNameConfigured)
                .opacity(reduxStore.state.isNameConfigured ? 1.0 : 0.5)

                // Onboarding modal - blocks interaction until name is set
                // Only show after profile is loaded to prevent flash
                if !reduxStore.state.isNameConfigured && reduxStore.state.isProfileLoaded {
                    UserNameOnboardingView()
                        .environment(\.reduxStore, reduxStore)
                }
            }
            .onAppear {
                Task {
                    await reduxStore.dispatch(action: .appLifecycle(.onAppAppear))
                    await reduxStore.dispatch(action: .assistant(.availabilityRequested))
                }
            }
            .onChange(of: scenePhase) { _, phase in
                // Apple Intelligence can be turned on or finish downloading while the app is away.
                guard phase == .active else { return }
                Task {
                    await reduxStore.dispatch(action: .assistant(.availabilityRequested))
                }
            }
        }
    }
}

//#Preview {
//    ContentView(reduxStore: Store(initialState: .init(), reducer: appReducer))
//}
