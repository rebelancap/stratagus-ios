//
//  native_midi_stubs.c
//  Stratagus (iOS)
//
//  SDL2_mixer's native-MIDI dispatcher (music_nativemidi.c) is compiled into our
//  static lib, but iOS has no native-MIDI backend, so the native_midi_* symbols
//  it references are undefined at link time. Stratagus plays OGG audio, not MIDI,
//  so we provide safe no-op stubs. native_midi_detect() returns 0, so SDL_mixer
//  never selects the native-MIDI path and these are effectively dead code.
//
//  (A cleaner alternative is to rebuild SDL2_mixer with the native-MIDI music
//  backend disabled; deferred to a later polish pass.)
//

typedef struct _NativeMidiSong NativeMidiSong;

int native_midi_detect(void) { return 0; }
NativeMidiSong *native_midi_loadsong_RW(void *src, int freesrc) {
    (void)src; (void)freesrc; return 0;
}
void native_midi_freesong(NativeMidiSong *song) { (void)song; }
void native_midi_start(NativeMidiSong *song, int loops) { (void)song; (void)loops; }
void native_midi_pause(void) {}
void native_midi_resume(void) {}
void native_midi_stop(void) {}
int native_midi_active(void) { return 0; }
void native_midi_setvolume(int volume) { (void)volume; }
const char *native_midi_error(void) { return ""; }
