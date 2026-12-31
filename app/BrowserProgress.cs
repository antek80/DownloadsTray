using System;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading.Tasks;

namespace DownloadsTray
{
    // Read only the recent LevelDB journal. Never open the history database,
    // copy a profile, decode URLs or return data about unmatched paths.
    public static class BrowserProgress
    {
        const int Block = 32768;
        static readonly byte[] DownloadKey = Encoding.ASCII.GetBytes("_download,");

        static long Varint(byte[] data, ref int pos, int end)
        {
            long n = 0;
            for (int shift = 0; shift < 64 && pos < end; shift += 7)
            {
                byte b = data[pos++];
                n |= (long)(b & 127) << shift;
                if (b < 128) return n;
            }
            throw new InvalidDataException();
        }

        static int Limit(byte[] data, ref int pos, int end)
        {
            long size = Varint(data, ref pos, end);
            if (size < 0 || size > end - pos) throw new InvalidDataException();
            return pos + (int)size;
        }

        static bool Equal(byte[] data, int pos, byte[] match)
        {
            for (int i = 0; i < match.Length; i++)
                if (data[pos + i] != match[i]) return false;
            return true;
        }

        // Chromium components/download/database/proto/download_entry.proto:
        // DownloadDBEntry.download_info (1) -> DownloadInfo.in_progress_info (4).
        static void Parse(byte[] data, int pos, int end, int depth, Dictionary<string,byte[]> paths,
                          Dictionary<string,long[]> results)
        {
            long total = 0, received = 0, state = -1, started = 0;
            string path = null;
            while (pos < end)
            {
                long key = Varint(data, ref pos, end);
                int field = (int)(key >> 3);
                switch (key & 7)
                {
                    case 0:
                        long value = Varint(data, ref pos, end);
                        if (field == 10) total = value;
                        if (field == 15) received = value;
                        if (field == 16) started = value;
                        if (field == 21) state = value;
                        break;
                    case 1: pos += 8; break;
                    case 5: pos += 4; break;
                    case 2:
                        int next = Limit(data, ref pos, end);
                        if ((depth == 0 && field == 1) || (depth == 1 && field == 4))
                            Parse(data, pos, next, depth + 1, paths, results);
                        else if (depth == 2 && field == 13 && next - pos >= 8)
                        {
                            // Pickle header, UTF-16 character count, path and alignment padding.
                            int chars = BitConverter.ToInt32(data, pos + 4);
                            foreach (var pair in paths)
                                if (chars == pair.Value.Length / 2 && next - pos >= 8 + pair.Value.Length &&
                                    Equal(data, pos + 8, pair.Value)) path = pair.Key;
                            if (path == null) return;
                        }
                        pos = next;
                        break;
                    default: return;
                }
            }
            if (depth != 2 || path == null || pos != end || state != 0 || total <= 0 ||
                received < 0 || received > total || started <= 0) return;
            long[] previous;
            if (!results.TryGetValue(path, out previous) || started >= previous[2])
                results[path] = new[] { total, received, started };
        }

        static void Batch(byte[] data, int pos, int end, Dictionary<string,byte[]> paths,
                          Dictionary<string,long[]> results)
        {
            // LevelDB WriteBatch has a 12-byte sequence/count header.
            pos += 12;
            while (pos < end)
            {
                int type = data[pos++];
                int keyEnd = Limit(data, ref pos, end);
                if (type == 0) { pos = keyEnd; continue; }
                if (type != 1) return;
                int prefix = pos;
                while (prefix < keyEnd && data[prefix] >= '0' && data[prefix] <= '9') prefix++;
                bool download = keyEnd - prefix == DownloadKey.Length + 36 && Equal(data, prefix, DownloadKey);
                pos = keyEnd;
                int next = Limit(data, ref pos, end);
                if (download) Parse(data, pos, next, 0, paths, results);
                pos = next;
            }
        }

        static void ReadLog(string file, Dictionary<string,byte[]> paths, Dictionary<string,long[]> results)
        {
            using (var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
            {
                long size = stream.Length;
                stream.Position = Math.Max(0, (size / Block - 32) * Block);
                var buffer = new byte[Block];
                while (stream.Position < size)
                {
                    int length = stream.Read(buffer, 0, (int)Math.Min(Block, size - stream.Position));
                    for (int i = 0; i + 7 <= length; )
                    {
                        int end = i + 7 + BitConverter.ToUInt16(buffer, i + 4);
                        if (end > length || buffer[i + 6] == 0) break;
                        // Skip fragments or incomplete writes. A later update can supply the size.
                        if (buffer[i + 6] == 1)
                        {
                            try { Batch(buffer, i + 7, end, paths, results); }
                            catch (InvalidDataException) {}
                        }
                        i = end;
                    }
                    if (length < Block) break;
                }
            }
        }

        public static Task<Dictionary<string,long[]>> ReadAsync(string local, string[] paths)
        {
            return Task.Run(() => {
                var results = new Dictionary<string,long[]>(StringComparer.OrdinalIgnoreCase);
                var wanted = new Dictionary<string,byte[]>();
                foreach (string path in paths)
                    if (path.EndsWith(".crdownload", StringComparison.OrdinalIgnoreCase))
                        wanted[path] = Encoding.Unicode.GetBytes(path);
                foreach (string browser in new[] { @"Vivaldi", @"Google\Chrome", @"Microsoft\Edge", @"BraveSoftware\Brave-Browser" })
                {
                    try
                    {
                        string root = Path.Combine(local, browser, "User Data");
                        if (!Directory.Exists(root)) continue;
                        var profiles = new List<string> { Path.Combine(root, "Default") };
                        profiles.AddRange(Directory.GetDirectories(root, "Profile *"));
                        foreach (string profile in profiles)
                        {
                            string dir = Path.Combine(profile, "shared_proto_db");
                            if (!Directory.Exists(dir)) continue;
                            string[] logs = Directory.GetFiles(dir, "*.log");
                            Array.Sort(logs, StringComparer.Ordinal);
                            for (int i = Math.Max(0, logs.Length - 2); i < logs.Length; i++)
                                if (File.GetLastWriteTimeUtc(logs[i]) >= DateTime.UtcNow.AddDays(-1))
                                    ReadLog(logs[i], wanted, results);
                            if (results.Count == wanted.Count) return results;
                        }
                    }
                    catch (IOException) {}
                    catch (UnauthorizedAccessException) {}
                }
                return results;
            });
        }
    }
}
