import SwiftUI

struct ContentView: View {
    @AppStorage(AppSettings.hasSeenOnboarding) private var hasSeenOnboarding = false
    @StateObject private var router = AppRouter()
    @StateObject private var newTestModel = NewTestViewModel()

    var body: some View {
        Group {
            if !hasSeenOnboarding {
                OnboardingView(hasSeenOnboarding: $hasSeenOnboarding)
                    .transition(.opacity)
            } else {
                TabView(selection: $router.tab) {
                    DashboardView()
                        .tabItem {
                            Label("Overview", systemImage: "chart.line.uptrend.xyaxis")
                        }
                        .tag(AppRouter.Tab.dashboard)

                    NewTestView()
                        .tabItem {
                            Label(newTestModel.isEditingSavedTest ? "Edit Test" : "New Test", systemImage: "plus.circle.fill")
                        }
                        .tag(AppRouter.Tab.newTest)

                    TestHistoryView()
                        .tabItem {
                            Label("History", systemImage: "clock.fill")
                        }
                        .tag(AppRouter.Tab.history)

                    SettingsView()
                        .tabItem {
                            Label("Settings", systemImage: "gearshape.fill")
                        }
                        .tag(AppRouter.Tab.settings)
                }
                .overlay(alignment: .bottom) {
                    if let toast = router.toast {
                        ToastView(message: toast)
                            .padding(.bottom, 70)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: hasSeenOnboarding)
        .environmentObject(router)
        .environmentObject(newTestModel)
    }
}
