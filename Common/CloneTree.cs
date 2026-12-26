using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Enumeration;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;

// Copies a folder tree as robocopy does with /E /COPY:DAT /DCOPY:DAT: the data, the attributes, and the creation and
// last write times. Windows shares the whole clusters of the files on a ReFS volume (block cloning).
// Start the assembly with dotnet.exe, not as an .exe file of its own: on this computer, the copy is faster than that of
// robocopy only in dotnet.exe.
//
// Arguments: <source> <destination>, and these options of robocopy: /XO, /XD <name or path>..., /XF <pattern>...,
// and /NJS. Exit codes: 0 all files are there, 1 an error or a failed file, 2 not supported: another option, or a link
// in the source. With exit code 2, the program changed nothing. After 1 and 2, robocopy can do the rest
// (Invoke-BaselineCopy in Baseline.ps1).
static class CloneTree
{
	const int Threads = 16, ShownFailures = 10;

	sealed record Folder(DirectoryInfo Source, string Target);
	sealed record Item(FileInfo Source, string Target, bool TargetFolderIsNew);

	static readonly ParallelOptions Parallelism = new() { MaxDegreeOfParallelism = Threads };
	static readonly EnumerationOptions AllEntries = new() { AttributesToSkip = 0, IgnoreInaccessible = false };
	static readonly List<string> ExcludedFolders = [], ExcludedFiles = [];
	static readonly ConcurrentQueue<string> Failures = new();
	static bool skipOlder, quiet;
	static int copied, same, older;
	static long copiedBytes;

	static int Main(string[] args)
	{
		try
		{
			if (args.Length < 2 || !ReadOptions(args[2..])) return NotSupported("an option of the copy");
			var clock = Stopwatch.StartNew();
			string source = Path.TrimEndingDirectorySeparator(Path.GetFullPath(args[0]));
			string target = Path.TrimEndingDirectorySeparator(Path.GetFullPath(args[1]));
			var levels = new List<Folder[]>();
			var files = new ConcurrentBag<Item>();
			if (FindEntries(new Folder(new DirectoryInfo(source), target), levels, files) is { } link) return NotSupported($"the link '{link}'");

			// A level has the parents of the next one.
			foreach (var level in levels) Parallel.ForEach(level, Parallelism, folder => Directory.CreateDirectory(folder.Target));
			Parallel.ForEach(files, Parallelism, item => Try(item.Target, () => CopyFile(item)));
			// After the files: each new file changes the last write time of its folder.
			Parallel.ForEach(levels.SelectMany(level => level), Parallelism, folder => Try(folder.Target, () => CopyFolderProperties(folder)));

			if (!quiet)
				Console.WriteLine($"Copied {copied} files ({copiedBytes / 1048576.0:n0} MB) in {clock.Elapsed.TotalSeconds:n1} s. Not copied: {same} same, {older} older.");
			foreach (string failure in Failures.Take(ShownFailures)) Console.WriteLine($"Not copied: {failure}");
			if (Failures.Count > ShownFailures) Console.WriteLine($"Not copied: {Failures.Count - ShownFailures} more files.");
			return Failures.IsEmpty ? 0 : 1;
		}
		catch (Exception e)
		{
			Console.WriteLine($"The copy stopped: {(e is AggregateException all ? all.Flatten().InnerExceptions[0] : e).Message}");
			return 1;
		}
	}

	static int NotSupported(string what)
	{
		Console.WriteLine($"CloneTree does not copy {what}.");
		return 2;
	}

	static bool ReadOptions(string[] options)
	{
		List<string> values = null;
		foreach (string option in options)
		{
			if (!option.StartsWith('/'))
			{
				if (values is null) return false;
				values.Add(option);
				continue;
			}
			values = null;
			switch (option.ToUpperInvariant())
			{
				case "/XO": skipOlder = true; break;
				case "/NJS": quiet = true; break;
				case "/XD": values = ExcludedFolders; break;
				case "/XF": values = ExcludedFiles; break;
				default: return false;
			}
		}
		return true;
	}

	static bool IsExcluded(FileSystemInfo entry, List<string> patterns) => patterns.Any(pattern =>
		pattern.Contains('\\')
			? string.Equals(Path.TrimEndingDirectorySeparator(pattern), entry.FullName, StringComparison.OrdinalIgnoreCase)
			: FileSystemName.MatchesSimpleExpression(pattern, entry.Name, ignoreCase: true));

	// Finds the folders, by their depth, and the files. Returns the path of a link, if the source has one.
	static string FindEntries(Folder root, List<Folder[]> levels, ConcurrentBag<Item> files)
	{
		string link = null;
		for (Folder[] level = [root]; level.Length > 0 && link is null;)
		{
			levels.Add(level);
			var next = new ConcurrentBag<Folder>();
			Parallel.ForEach(level, Parallelism, folder =>
			{
				bool isNew = !Directory.Exists(folder.Target);
				foreach (var entry in folder.Source.EnumerateFileSystemInfos("*", AllEntries))
				{
					if (IsExcluded(entry, entry is DirectoryInfo ? ExcludedFolders : ExcludedFiles)) continue;
					if ((entry.Attributes & FileAttributes.ReparsePoint) != 0) Volatile.Write(ref link, entry.FullName);
					string target = Path.Join(folder.Target, entry.Name);
					if (entry is FileInfo file) files.Add(new Item(file, target, isNew));
					else next.Add(new Folder((DirectoryInfo)entry, target));
				}
			});
			level = [.. next];
		}
		return link;
	}

	static void Try(string target, Action action)
	{
		try { action(); }
		catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Failures.Enqueue($"{target}: {e.Message}"); }
	}

	static void CopyFile(Item item)
	{
		var source = item.Source;
		if (!item.TargetFolderIsNew && new FileInfo(item.Target) is { Exists: true } existing)
		{
			if (existing.Length == source.Length && existing.LastWriteTimeUtc == source.LastWriteTimeUtc)
			{
				Interlocked.Increment(ref same);
				return;
			}
			if (skipOlder && source.LastWriteTimeUtc < existing.LastWriteTimeUtc)
			{
				Interlocked.Increment(ref older);
				return;
			}
			// Windows does not replace a read-only or a hidden file.
			existing.Attributes = FileAttributes.Normal;
		}
		source.CopyTo(item.Target, overwrite: true);
		File.SetCreationTimeUtc(item.Target, source.CreationTimeUtc);
		// Windows adds the archive attribute to a copy.
		if ((source.Attributes & FileAttributes.Archive) == 0) File.SetAttributes(item.Target, source.Attributes);
		Interlocked.Increment(ref copied);
		Interlocked.Add(ref copiedBytes, source.Length);
	}

	static void CopyFolderProperties(Folder folder)
	{
		var target = new DirectoryInfo(folder.Target);
		target.CreationTimeUtc = folder.Source.CreationTimeUtc;
		target.LastWriteTimeUtc = folder.Source.LastWriteTimeUtc;
		target.Attributes = folder.Source.Attributes;
	}
}
