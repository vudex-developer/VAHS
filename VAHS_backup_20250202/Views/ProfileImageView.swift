import SwiftUI

struct ProfileImageView: View {
    // 캐릭터 스타일 열거형
    enum CharacterStyle: String, CaseIterable {
        case classic = "person.circle.fill"
        case bubble = "person.crop.circle.fill"
        case square = "person.crop.square.fill"
        case artsy = "person.crop.artframe"
        case circle = "person.fill.viewfinder"
        case badge = "person.crop.circle.badge.fill"
    }
    
    @State private var selectedStyle: CharacterStyle = .classic
    
    var body: some View {
        Menu {
            ForEach(CharacterStyle.allCases, id: \.self) { style in
                Button(action: {
                    withAnimation {
                        selectedStyle = style
                    }
                }) {
                    Label(style.rawValue, systemImage: style.rawValue)
                }
            }
        } label: {
            Image(systemName: selectedStyle.rawValue)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 35, height: 35)
                .foregroundStyle(.blue.gradient)
                .symbolRenderingMode(.multicolor)
                .shadow(radius: 1)
                .animation(.spring(), value: selectedStyle)
        }
    }
} 