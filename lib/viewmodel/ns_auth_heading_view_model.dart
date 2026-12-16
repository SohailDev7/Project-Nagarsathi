import 'ns_mascot_view_model.dart';
import 'ns_speech_bubble_view_model.dart';

/// Maps the mascot's mood to the matching speech-bubble tone.
class NsAuthHeadingViewModel {
  const NsAuthHeadingViewModel({
    required this.mood,
    required this.mascotOnRight,
  });

  final NsMascotMood mood;
  final bool mascotOnRight;

  NsSpeechTone get tone => switch (mood) {
    NsMascotMood.sad || NsMascotMood.angry => NsSpeechTone.error,
    NsMascotMood.celebrate || NsMascotMood.excited => NsSpeechTone.success,
    NsMascotMood.curious || NsMascotMood.sleepy => NsSpeechTone.info,
    _ => NsSpeechTone.neutral,
  };
}
