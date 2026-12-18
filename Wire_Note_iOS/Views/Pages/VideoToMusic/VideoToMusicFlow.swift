import SwiftUI

struct VideoToMusicFlow: View {
    @StateObject private var videoToMusicData = VideoToMusicData()
    @State private var isNavigated = false

    var body: some View {
        NavigationView {
            VStack {
                NavigationLink(destination: VideoToMusicPages.UploadVideoPage().environmentObject(videoToMusicData), isActive: $isNavigated) {
                    EmptyView()
                }
                .onAppear {
                    isNavigated = true  
                }
            }
            .navigationTitle("Video to Music")
        }
    }
}

#Preview {
    VideoToMusicFlow()
}
