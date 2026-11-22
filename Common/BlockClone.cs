using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.ComponentModel;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.Win32.SafeHandles;

// The result of a block sharing pass. The counters are fields, for Interlocked.
public sealed class ReshareStats
{
	public int Directories, BaselineFiles, Missing, SizeDiffers, Small, Unchanged;
	public int AlreadyShared, ContentDiffers, Reshared, Busy, Failed;
	public long ResharedBytes;
	public double EnumerateSeconds, ProcessSeconds;
	public ConcurrentQueue<string> Failures = new();
}

// Makes byte-identical files of a checkout share ReFS blocks with the baseline again, in place.
// PowerShell compiles this file with Add-Type (Import-BlockClone in Baseline.ps1).
public static class BlockClone
{
	const uint FSCTL_GET_RETRIEVAL_POINTERS = 0x00090073;
	const uint FSCTL_DUPLICATE_EXTENTS_TO_FILE = 0x00098344;
	const int ERROR_HANDLE_EOF = 38, ERROR_MORE_DATA = 234;
	const int ERROR_SHARING_VIOLATION = 32, ERROR_LOCK_VIOLATION = 33;

	[StructLayout(LayoutKind.Sequential)]
	struct DUPLICATE_EXTENTS_DATA
	{
		public IntPtr FileHandle;
		public long SourceFileOffset;
		public long TargetFileOffset;
		public long ByteCount;
	}

	[DllImport("kernel32.dll", SetLastError = true)]
	static extern bool DeviceIoControl(SafeFileHandle h, uint code, ref long input, int inputSize, byte[] output, int outputSize, out int returned, IntPtr overlapped);

	[DllImport("kernel32.dll", SetLastError = true)]
	static extern bool DeviceIoControl(SafeFileHandle h, uint code, ref DUPLICATE_EXTENTS_DATA input, int inputSize, IntPtr output, int outputSize, out int returned, IntPtr overlapped);

	[DllImport("kernel32.dll", SetLastError = true)]
	static extern bool GetFileTime(SafeFileHandle h, out long creation, out long access, out long write);

	[DllImport("kernel32.dll", SetLastError = true)]
	static extern bool SetFileTime(SafeFileHandle h, ref long creation, ref long access, ref long write);

	[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
	static extern bool GetDiskFreeSpaceW(string root, out uint sectorsPerCluster, out uint bytesPerSector, out uint freeClusters, out uint totalClusters);

	public static int GetClusterSize(string path)
	{
		if (!GetDiskFreeSpaceW(Path.GetPathRoot(Path.GetFullPath(path)), out uint sectors, out uint bytes, out _, out _))
			throw new Win32Exception(Marshal.GetLastWin32Error());
		return (int)(sectors * bytes);
	}

	static SafeFileHandle OpenRead(string path) =>
		File.OpenHandle(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);

	// Triples of (first VCN, next VCN, LCN). Empty when the file has no allocated clusters.
	static long[] GetExtents(SafeFileHandle h)
	{
		var result = new List<long>();
		long startVcn = 0;
		var buffer = new byte[16 + 16 * 512];
		while (true)
		{
			bool ok = DeviceIoControl(h, FSCTL_GET_RETRIEVAL_POINTERS, ref startVcn, 8, buffer, buffer.Length, out _, IntPtr.Zero);
			int error = ok ? 0 : Marshal.GetLastWin32Error();
			if (!ok && error == ERROR_HANDLE_EOF) break;
			if (!ok && error != ERROR_MORE_DATA) throw new Win32Exception(error);
			int count = BitConverter.ToInt32(buffer, 0);
			long vcn = BitConverter.ToInt64(buffer, 8);
			for (int i = 0; i < count; i++)
			{
				long next = BitConverter.ToInt64(buffer, 16 + i * 16);
				long lcn = BitConverter.ToInt64(buffer, 24 + i * 16);
				result.Add(vcn);
				result.Add(next);
				result.Add(lcn);
				vcn = next;
			}
			if (ok) break;
			startVcn = vcn;
		}
		return [.. result];
	}

	// The LCN of one VCN, or -1 when the cluster is not allocated (delayed allocation, a hole).
	static long LcnOf(long[] extents, long vcn)
	{
		for (int i = 0; i < extents.Length; i += 3)
			if (vcn >= extents[i] && vcn < extents[i + 1])
				return extents[i + 2] < 0 ? -1 : extents[i + 2] + (vcn - extents[i]);
		return -1;
	}

	// ReFS shares whole clusters only: the last partial cluster of a file always has its own copy.
	// Compares the mapping of the whole clusters at each run boundary of both lists.
	static bool SameExtents(long[] a, long[] b, long wholeClusters)
	{
		if (wholeClusters == 0 || a.Length == 0 || b.Length == 0) return false;
		var vcns = new SortedSet<long> { 0, wholeClusters - 1 };
		foreach (var list in new[] { a, b })
			for (int i = 0; i < list.Length; i += 3)
			{
				if (list[i] < wholeClusters) vcns.Add(list[i]);
				if (list[i + 1] - 1 < wholeClusters) vcns.Add(list[i + 1] - 1);
			}
		foreach (long vcn in vcns)
		{
			long lcnA = LcnOf(a, vcn);
			if (lcnA < 0 || lcnA != LcnOf(b, vcn)) return false;
		}
		return true;
	}

	// True when the whole clusters of the two files are the same disk clusters.
	public static bool SharesExtents(string a, string b)
	{
		using var ha = OpenRead(a);
		using var hb = OpenRead(b);
		long size = RandomAccess.GetLength(ha);
		return RandomAccess.GetLength(hb) == size && SameExtents(GetExtents(ha), GetExtents(hb), size / GetClusterSize(a));
	}

	static bool ContentEqual(SafeFileHandle a, SafeFileHandle b, long size)
	{
		var bufferA = new byte[1 << 20];
		var bufferB = new byte[1 << 20];
		for (long offset = 0; offset < size;)
		{
			int want = (int)Math.Min(bufferA.Length, size - offset);
			if (ReadFully(a, bufferA, want, offset) != want || ReadFully(b, bufferB, want, offset) != want) return false;
			if (!bufferA.AsSpan(0, want).SequenceEqual(bufferB.AsSpan(0, want))) return false;
			offset += want;
		}
		return true;
	}

	static int ReadFully(SafeFileHandle h, byte[] buffer, int want, long offset)
	{
		int total = 0;
		while (total < want)
		{
			int read = RandomAccess.Read(h, buffer.AsSpan(total, want - total), offset + total);
			if (read == 0) break;
			total += read;
		}
		return total;
	}

	// Gives the target the creation time of the source, and the access and last write times that it had before
	// the pass. Equal creation times mark a pair of files that share blocks: Git gives each file that it writes
	// a new creation time. MSBuild uses the last write time, which must stay the same.
	static void MarkShared(SafeFileHandle source, SafeFileHandle target, long access, long write)
	{
		if (!GetFileTime(source, out long creation, out _, out _)) throw new Win32Exception(Marshal.GetLastWin32Error());
		if (!SetFileTime(target, ref creation, ref access, ref write)) throw new Win32Exception(Marshal.GetLastWin32Error());
	}

	static void DuplicateExtents(SafeFileHandle source, SafeFileHandle target, long size, int cluster)
	{
		const long Chunk = 1L << 30;
		// Whole clusters only. The bytes of the last partial cluster are equal already.
		long aligned = size / cluster * cluster;
		for (long offset = 0; offset < aligned; offset += Chunk)
		{
			var data = new DUPLICATE_EXTENTS_DATA
			{
				FileHandle = source.DangerousGetHandle(),
				SourceFileOffset = offset,
				TargetFileOffset = offset,
				ByteCount = Math.Min(Chunk, aligned - offset),
			};
			if (!DeviceIoControl(target, FSCTL_DUPLICATE_EXTENTS_TO_FILE, ref data, Marshal.SizeOf<DUPLICATE_EXTENTS_DATA>(), IntPtr.Zero, 0, out _, IntPtr.Zero))
				throw new Win32Exception(Marshal.GetLastWin32Error());
		}
	}

	enum Outcome { Shared, Differs, Reshared }

	// The target stays open without write sharing from the comparison to the end, so that no other
	// process can change it between the comparison and the sharing.
	static Outcome ReshareFile(string source, string target, long size, int cluster)
	{
		using var s = OpenRead(source);
		using var t = File.OpenHandle(target, FileMode.Open, FileAccess.ReadWrite, FileShare.Read);
		if (RandomAccess.GetLength(s) != size || RandomAccess.GetLength(t) != size) return Outcome.Differs;
		// The times before the pass: the file system can change them at the reads and the sharing.
		if (!GetFileTime(t, out _, out long access, out long write)) throw new Win32Exception(Marshal.GetLastWin32Error());
		if (SameExtents(GetExtents(s), GetExtents(t), size / cluster))
		{
			MarkShared(s, t, access, write);
			return Outcome.Shared;
		}
		if (!ContentEqual(s, t, size)) return Outcome.Differs;
		DuplicateExtents(s, t, size, cluster);
		MarkShared(s, t, access, write);
		return Outcome.Reshared;
	}

	sealed class Pair
	{
		public string Source, Target;
		public long Size;
	}

	// Examines each file of the baseline tree and the file at the same path of the target tree.
	// Without verifyAll, a pair with equal creation times counts as shared already.
	public static ReshareStats ReshareTree(string baselineRoot, string targetRoot, string[] excludedTopLevel, bool verifyAll, int threads)
	{
		var stats = new ReshareStats();
		int cluster = GetClusterSize(targetRoot);
		var excluded = new HashSet<string>(excludedTopLevel ?? [], StringComparer.OrdinalIgnoreCase);
		var candidates = new List<Pair>();
		var clock = System.Diagnostics.Stopwatch.StartNew();

		var pending = new Stack<string>();
		pending.Push("");
		while (pending.Count > 0)
		{
			string relative = pending.Pop();
			var targetDir = new DirectoryInfo(Path.Combine(targetRoot, relative));
			stats.Directories++;
			if (!targetDir.Exists) continue;
			var targetFiles = new Dictionary<string, FileInfo>(StringComparer.OrdinalIgnoreCase);
			foreach (var file in targetDir.EnumerateFiles())
				if ((file.Attributes & FileAttributes.ReparsePoint) == 0) targetFiles[file.Name] = file;
			foreach (var entry in new DirectoryInfo(Path.Combine(baselineRoot, relative)).EnumerateFileSystemInfos())
			{
				if ((entry.Attributes & FileAttributes.ReparsePoint) != 0) continue;
				if ((entry.Attributes & FileAttributes.Directory) != 0)
				{
					if (relative.Length == 0 && excluded.Contains(entry.Name)) continue;
					pending.Push(Path.Combine(relative, entry.Name));
					continue;
				}
				var source = (FileInfo)entry;
				stats.BaselineFiles++;
				if (!targetFiles.TryGetValue(source.Name, out var target)) { stats.Missing++; continue; }
				if (target.Length != source.Length) { stats.SizeDiffers++; continue; }
				if (source.Length < cluster) { stats.Small++; continue; }
				if (!verifyAll && target.CreationTimeUtc == source.CreationTimeUtc) { stats.Unchanged++; continue; }
				candidates.Add(new Pair { Source = source.FullName, Target = target.FullName, Size = source.Length });
			}
		}
		stats.EnumerateSeconds = clock.Elapsed.TotalSeconds;
		clock.Restart();

		Parallel.ForEach(candidates, new ParallelOptions { MaxDegreeOfParallelism = threads }, pair =>
		{
			try
			{
				switch (ReshareFile(pair.Source, pair.Target, pair.Size, cluster))
				{
					case Outcome.Shared: Interlocked.Increment(ref stats.AlreadyShared); break;
					case Outcome.Differs: Interlocked.Increment(ref stats.ContentDiffers); break;
					default:
						Interlocked.Increment(ref stats.Reshared);
						Interlocked.Add(ref stats.ResharedBytes, pair.Size);
						break;
				}
			}
			catch (IOException e) when ((e.HResult & 0xFFFF) is ERROR_SHARING_VIOLATION or ERROR_LOCK_VIOLATION)
			{
				// Another process has the file open. A later pass shares it.
				Interlocked.Increment(ref stats.Busy);
			}
			catch (Exception e)
			{
				Interlocked.Increment(ref stats.Failed);
				stats.Failures.Enqueue(pair.Target + ": " + e.Message);
			}
		});
		stats.ProcessSeconds = clock.Elapsed.TotalSeconds;
		return stats;
	}
}
