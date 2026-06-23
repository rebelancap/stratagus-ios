// [stratagus-ios patch] iOS stub for CD audio ripping.
//
// Upstream wartool links rip_music_unix.cpp, which rips Red Book audio from a
// physical CD via cdparanoia -- irrelevant and unavailable on iOS. wartool only
// calls RipMusic() on the non-BNE CD path; for Battle.net/GoG data (Install.mpq
// + Support) the call is guarded out, so this stub is never reached at runtime.
// We provide it only so the symbol resolves at link time.

int RipMusic(int expansion_cd, const char *data_dir, const char *dest_dir);

int RipMusic(int /*expansion_cd*/, const char * /*data_dir*/, const char * /*dest_dir*/)
{
	return -1; // no CD audio ripping on iOS
}
