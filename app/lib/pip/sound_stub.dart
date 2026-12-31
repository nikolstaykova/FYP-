// The installed app: the phone keeps its audio going (nothing to wake).
void wakeSound() {}

bool soundBlocked() => false;

/// The installed app plays voice samples through Pip's player (see VoicePicker); nothing to do here.
void playUrl(String url, void Function(String) report) => report('error');

void stopUrl() {}
