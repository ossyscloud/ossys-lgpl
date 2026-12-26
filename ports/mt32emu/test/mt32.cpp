// The mt32emu port's test (ports/mt32emu/build.sh): the library's version, a context made, a ROM file that is not
// one refused, and the synthesiser refused for want of ROMs (they are Roland's, and the user's to supply). Prints one
// line, which tests/tools.test.ts checks.
#include <cstdio>
#include <mt32emu/c_interface/c_interface.h>

int main() {
	mt32emu_report_handler_i none = { nullptr };
	mt32emu_context ctx = mt32emu_create_context(none, nullptr);
	if (!ctx) { std::puts("mt32emu: no context"); return 1; }
	static const unsigned char junk[64] = { 1, 2, 3 };
	mt32emu_return_code rom = mt32emu_add_rom_data(ctx, junk, sizeof junk, nullptr);
	mt32emu_return_code open = mt32emu_open_synth(ctx);
	std::printf("mt32emu: %s, junk ROM %d, open without ROMs %d\n", mt32emu_get_library_version_string(), (int)rom, (int)open);
	mt32emu_free_context(ctx);
	return rom == MT32EMU_RC_ROM_NOT_IDENTIFIED && open == MT32EMU_RC_MISSING_ROMS ? 0 : 1;
}
