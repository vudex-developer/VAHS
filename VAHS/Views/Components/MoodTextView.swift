import SwiftUI

struct MoodTextView: View {
    var mood: VAHSCharacterStatus.CharacterMood
    
    var body: some View {
        Text(moodToText(mood))
            .font(.title)
            .foregroundColor(.white)
    }
    
    private func moodToText(_ mood: VAHSCharacterStatus.CharacterMood) -> String {
        switch mood {
        case .sleepy: return "Zzz..."
        case .tired: return "Tired..."
        case .energetic: return "YEAH!"
        case .stressed: return "Argh!"
        case .relaxed: return "Chill~"
        case .normal: return "Good!"
        }
    }
} 