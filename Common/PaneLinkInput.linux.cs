using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

// The mouse and the keys of a pane in Linux, with the members of the class PaneLinkInput of Common\PaneLinks.ps1 for the
// console of Windows. The terminal sends the mouse as text (SGR mouse mode), and the keys as characters: the class gives
// the keys the virtual key codes of Windows, so that the panes have one table of keys.
public static class PaneLinkInput {
	const int Input = 0, SetNow = 0, FlagsOffset = 12, MinimumOffset = 17 + 6, TimeOffset = 17 + 5;
	const uint Signals = 0x1, Canonical = 0x2, Echo = 0x8, Extended = 0x8000;
	const short PollIn = 1;

	[StructLayout(LayoutKind.Sequential)]
	struct PollRequest { public int Handle; public short Events; public short Result; }

	[DllImport("libc", SetLastError = true)] static extern int tcgetattr(int handle, byte[] settings);
	[DllImport("libc", SetLastError = true)] static extern int tcsetattr(int handle, int actions, byte[] settings);
	[DllImport("libc", SetLastError = true)] static extern int poll(ref PollRequest request, ulong count, int milliseconds);
	[DllImport("libc", SetLastError = true)] static extern nint read(int handle, byte[] buffer, nint count);

	// The characters of a Russian keyboard, and the Latin letters of the same keys: a key has one code in any layout.
	const string Russian = "йцукенгшщзфывапролдячсмить", Latin = "qwertyuiopasdfghjklzxcvbnm";

	static byte[] saved;
	static readonly List<byte> pending = new List<byte>();
	static readonly List<int> keys = new List<int>();
	static long lastClickAt = -1000;
	static int lastX = -1, lastY = -1;

	// True after a press of Ctrl+C.
	public static bool Stopped;

	public static int[] TakeKeys() { var taken = keys.ToArray(); keys.Clear(); return taken; }

	static bool Apply() {
		var settings = new byte[256];
		if (tcgetattr(Input, settings) != 0) return false;
		if (saved == null) saved = (byte[])settings.Clone();
		var flags = BitConverter.ToUInt32(settings, FlagsOffset);
		var wanted = flags & ~(Signals | Canonical | Echo | Extended);
		if (flags == wanted && settings[MinimumOffset] == 0 && settings[TimeOffset] == 0) return true;
		BitConverter.GetBytes(wanted).CopyTo(settings, FlagsOffset);
		settings[MinimumOffset] = 0;
		settings[TimeOffset] = 0;
		return tcsetattr(Input, SetNow, settings) == 0;
	}

	public static bool Enable() {
		if (!Apply()) return false;
		Console.Write("\u001b[?1000h\u001b[?1006h");
		return true;
	}

	public static void Restore() {
		if (saved == null) return;
		Console.Write("\u001b[?1006l\u001b[?1000l");
		tcsetattr(Input, SetNow, saved);
		saved = null;
	}

	static bool Wait(int milliseconds) {
		var request = new PollRequest { Handle = Input, Events = PollIn };
		return poll(ref request, 1, milliseconds) > 0 && (request.Result & PollIn) != 0;
	}

	static bool Fill() {
		var buffer = new byte[4096];
		var count = (int)read(Input, buffer, buffer.Length);
		if (count <= 0) return false;
		for (var index = 0; index < count; index++) pending.Add(buffer[index]);
		return true;
	}

	// Waits for input at most the given time, reads all of it, and returns the cells (X, Y) of the presses of the left
	// button. The second press of a double click gives no cell.
	public static int[][] ReadClicks(uint milliseconds) {
		// A child process of the pane can give the terminal its settings of before.
		Apply();
		var clicks = new List<int[]>();
		if (!Wait((int)milliseconds)) return clicks.ToArray();
		// A terminal that closed gives an end of the input at once: without the pause, the caller would run in a circle.
		if (!Fill()) { System.Threading.Thread.Sleep((int)Math.Min(milliseconds, 200)); return clicks.ToArray(); }
		while (Wait(0) && Fill()) { }
		// The rest of a sequence can come a moment later; a single Esc has no rest.
		for (var tries = 0; tries < 3 && !Complete() && Wait(20); tries++) if (!Fill()) break;
		Parse(pending.ToArray(), clicks);
		pending.Clear();
		return clicks.ToArray();
	}

	// Whether the input does not end inside an escape sequence.
	static bool Complete() {
		var start = pending.LastIndexOf(27);
		if (start < 0) return true;
		if (start == pending.Count - 1) return false;
		if (pending[start + 1] != '[' && pending[start + 1] != 'O') return true;
		for (var index = start + 2; index < pending.Count; index++) if (pending[index] >= 0x40 && pending[index] <= 0x7E) return true;
		return false;
	}

	static void AddKey(int code) { if (code != 0 && keys.Count < 32) keys.Add(code); }

	// The input as clicks and keys. It is public for the tests.
	public static void Parse(byte[] input, List<int[]> clicks) {
		var text = Encoding.UTF8.GetString(input);
		for (var index = 0; index < text.Length; index++) {
			var character = text[index];
			if (character != '\u001b') { AddCharacter(character, false); continue; }
			if (index + 1 >= text.Length || text[index + 1] == '\u001b') { AddKey(0x1B); continue; }
			if (text[index + 1] != '[' && text[index + 1] != 'O') { AddCharacter(text[++index], true); continue; }
			var end = index + 2;
			while (end < text.Length && (text[end] < '\u0040' || text[end] > '\u007e')) end++;
			if (end >= text.Length) return;
			AddSequence(text.Substring(index + 2, end - index - 2), text[end], clicks);
			index = end;
		}
	}

	static void AddCharacter(char character, bool alt) {
		var more = alt ? 0x10000 : 0;
		if (character == 3) { Stopped = true; return; }
		if (character == '\r' || character == '\n') { AddKey(0x0D | more); return; }
		if (character == '\t') { AddKey(0x09 | more); return; }
		if (character == 0x7F || character == 8) { AddKey(0x08 | more); return; }
		if (character > 0 && character < 27) { AddKey((character + 'A' - 1) | 0x10000); return; }
		var lower = char.ToLowerInvariant(character);
		var place = Russian.IndexOf(lower);
		if (place >= 0) lower = Latin[place];
		if (lower >= 'a' && lower <= 'z') AddKey((lower - 'a' + 'A') | more);
		else if (character == ' ' || (character >= '0' && character <= '9')) AddKey(character | more);
	}

	static void AddSequence(string value, char end, List<int[]> clicks) {
		if (value.StartsWith("<") && (end == 'M' || end == 'm')) {
			var parts = value.Substring(1).Split(';');
			if (end == 'm' || parts.Length != 3 || !int.TryParse(parts[0], out var button) || !int.TryParse(parts[1], out var x) || !int.TryParse(parts[2], out var y)) return;
			// The bits of the motion, the wheel, and the other buttons; Shift, Alt, and Ctrl have the bits 4, 8, and 16.
			if ((button & ~0x1C) != 0) return;
			var now = Environment.TickCount64;
			var second = now - lastClickAt < 400 && x == lastX && y == lastY;
			lastClickAt = second ? -1000 : now;
			lastX = x;
			lastY = y;
			if (!second) clicks.Add(new int[] { x - 1, y - 1 });
			return;
		}
		var more = value.Contains(";") && !value.EndsWith(";2") ? 0x10000 : 0;
		switch (end) {
			case 'A': AddKey(0x26 | more); break;
			case 'B': AddKey(0x28 | more); break;
			case 'C': AddKey(0x27 | more); break;
			case 'D': AddKey(0x25 | more); break;
			case 'H': AddKey(0x24 | more); break;
			case 'F': AddKey(0x23 | more); break;
			case '~':
				var number = value.Split(';')[0];
				AddKey((number == "3" ? 0x2E : number == "5" ? 0x21 : number == "6" ? 0x22 : 0) is var code && code != 0 ? code | more : 0);
				break;
		}
	}
}
