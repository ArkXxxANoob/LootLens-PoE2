using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.IO.Compression;
using System.Net;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;

namespace BuildTracker {
  // Runs Path of Building's calculator (its own lua51.dll) on one background thread.
  public class Engine {
    [DllImport("kernel32", CharSet = CharSet.Unicode, SetLastError = true)] static extern IntPtr LoadLibrary(string path);
    const CallingConvention C = CallingConvention.Cdecl;
    [DllImport("lua51", CallingConvention = C)] static extern IntPtr luaL_newstate();
    [DllImport("lua51", CallingConvention = C)] static extern void luaL_openlibs(IntPtr L);
    [DllImport("lua51", CallingConvention = C)] static extern int luaL_loadbuffer(IntPtr L, byte[] s, IntPtr n, string name);
    [DllImport("lua51", CallingConvention = C)] static extern int lua_pcall(IntPtr L, int args, int results, int err);
    [DllImport("lua51", CallingConvention = C)] static extern IntPtr lua_tolstring(IntPtr L, int i, out IntPtr len);
    [DllImport("lua51", CallingConvention = C)] static extern void lua_pushlstring(IntPtr L, byte[] s, IntPtr n);
    [DllImport("lua51", CallingConvention = C)] static extern void lua_getfield(IntPtr L, int i, string k);
    [DllImport("lua51", CallingConvention = C)] static extern void lua_setfield(IntPtr L, int i, string k);
    [DllImport("lua51", CallingConvention = C)] static extern void lua_settop(IntPtr L, int i);
    const int GLOBALS = -10002;

    IntPtr L;
    readonly BlockingCollection<Action> work = new BlockingCollection<Action>();
    public static readonly JavaScriptSerializer Json = new JavaScriptSerializer { MaxJsonLength = int.MaxValue };

    public Engine() {
      Thread t = new Thread(delegate() { foreach (Action a in work.GetConsumingEnumerable()) a(); }, 64 * 1024 * 1024);
      t.IsBackground = true; t.Start();
    }
    // done(result, error) runs on the worker thread
    public void Run<T>(Func<T> job, Action<T, Exception> done) {
      work.Add(delegate {
        T r = default(T); Exception err = null;
        try { r = job(); } catch (Exception e) { err = e; }
        done(r, err);
      });
    }

    // Everything below is only called on the worker thread.
    public void Start(string pobDir, string engineDir) {
      if (IntPtr.Size != 8) throw new Exception("This needs 64-bit Windows PowerShell.");
      Directory.SetCurrentDirectory(pobDir);
      if (Environment.OSVersion.Platform == PlatformID.Win32NT && LoadLibrary(Path.Combine(pobDir, "lua51.dll")) == IntPtr.Zero)
        throw new Exception("Could not load lua51.dll from the Path of Building folder (Windows error " + Marshal.GetLastWin32Error() + ").");
      L = luaL_newstate();
      luaL_openlibs(L);
      Push(engineDir.TrimEnd('\\', '/') + Path.DirectorySeparatorChar);
      lua_setfield(L, GLOBALS, "LH_DIR");
      byte[] src = File.ReadAllBytes(Path.Combine(engineDir, "engine.lua"));
      if (luaL_loadbuffer(L, src, (IntPtr)src.Length, "@engine.lua") != 0 || lua_pcall(L, 0, 0, 0) != 0) throw new Exception(Pop());
      Call("LH_boot");
    }
    void Push(string s) { byte[] b = Encoding.UTF8.GetBytes(s); lua_pushlstring(L, b, (IntPtr)b.Length); }
    string Pop() {
      IntPtr n; IntPtr p = lua_tolstring(L, -1, out n);
      byte[] b = new byte[p == IntPtr.Zero ? 0 : (int)n];
      if (b.Length > 0) Marshal.Copy(p, b, 0, b.Length);
      lua_settop(L, 0);
      return Encoding.UTF8.GetString(b);
    }
    public string Call(string fn, params string[] args) {
      lua_getfield(L, GLOBALS, fn);
      foreach (string a in args) Push(a);
      int rc = lua_pcall(L, args.Length, 1, 0);
      string r = Pop();
      if (rc != 0) throw new Exception(Regex.Replace(r, @"\^(x[0-9A-Fa-f]{6}|\d)|^\S*engine\.lua:\d+: ", ""));
      return r;
    }
    public Dictionary<string, object> CallJson(string fn, params string[] args) { return (Dictionary<string, object>)Json.DeserializeObject(Call(fn, args)); }
    public object[] CallList(string fn) { object o = Json.DeserializeObject(Call(fn)); return o as object[] ?? new object[0]; }
  }

  // A guide page the tracker doesn't read itself: the person fetches the build file or code in their browser.
  public class NeedsBrowser : Exception {
    public readonly string Link;
    public NeedsBrowser(string link) : base("Open this page in your browser to get its build file.") { Link = link; }
  }

  // Turns a link, a build code or a file's contents into something the engine can load.
  public class BuildSource {
    public string Kind = "", Text = "";
    public int Act; // 1 to 5 for an act stage worked out from the guide, 0 for a stage the guide really has
    const string ActMark = "LOOTLENS-ACT ";
    public string Saved { get { return Act > 0 ? ActMark + Act + "\n" + Text : Text; } }
    static readonly string[] ActNames = { "Act 1", "Act 2", "Act 3", "Act 4", "Before maps" };
    static readonly int[] ActLevels = { 16, 33, 46, 54, 65 }, ActPoints = { 19, 42, 61, 73, 94 }; // points include ascendancy
    static readonly string[][] Sites = {
      new[] { @"^https?://(?:www\.)?pobb\.in/([\w-]+)", "https://pobb.in/pob/{0}" },
      new[] { @"^https?://(?:www\.)?maxroll\.gg/poe2/pob/([\w-]+)", "https://maxroll.gg/poe2/api/pob/{0}" },
      new[] { @"^https?://pob\.codes/b/([\w-]+)", "https://api.pob.codes/{0}/raw" },
      new[] { @"^https?://poe2?\.ninja/(?:poe2/)?pob/([\w-]+)", "https://poe.ninja/poe2/pob/raw/{0}" },
      new[] { @"^https?://poe2db\.tw/pob/([\w-]+)", "https://poe2db.tw/pob/{0}/raw" },
      new[] { @"^https?://(?:www\.)?pastebin\.com/(\w+)", "https://pastebin.com/raw/{0}" },
      new[] { @"^https?://(?:www\.)?rentry\.co/([\w-]+)", "https://rentry.co/paste/{0}/raw" },
    };

    public static string DownloadAddress(string link) {
      foreach (string[] s in Sites) {
        Match m = Regex.Match(link, s[0], RegexOptions.IgnoreCase);
        if (m.Success) return string.Format(s[1], m.Groups[1].Value);
      }
      return null;
    }

    public static BuildSource From(string input) {
      input = input.Trim().Trim('"');
      if (input == "") throw new Exception("Paste a build link or code first.");
      if (Regex.IsMatch(input, @"^https?://", RegexOptions.IgnoreCase)) {
        string address = DownloadAddress(input);
        if (address == null) throw new NeedsBrowser(input);
        ServicePointManager.SecurityProtocol |= (SecurityProtocolType)3072; // TLS 1.2
        using (WebClient w = new WebClient()) {
          w.Headers[HttpRequestHeader.UserAgent] = "LootLens-PoE2";
          input = w.DownloadString(address).Trim();
        }
      }
      return Decode(input);
    }

    // Every build in a .build, .xml, .txt or .zip file, with its name. Zips (Mobalytics gives one with a file per stage) are read in memory.
    public static List<KeyValuePair<string, BuildSource>> FromFile(string path) {
      List<KeyValuePair<string, BuildSource>> found = new List<KeyValuePair<string, BuildSource>>();
      if (!path.EndsWith(".zip", StringComparison.OrdinalIgnoreCase)) {
        if (new FileInfo(path).Length > 20000000) throw new Exception("That file is too big to be a build.");
        BuildSource one = Decode(File.ReadAllText(path));
        if (one.Empty()) throw new Exception("That page of the guide has no passives or skills in it, so there's nothing to load. Pick another stage.");
        found.Add(new KeyValuePair<string, BuildSource>(Path.GetFileNameWithoutExtension(path), one));
        return found;
      }
      using (ZipArchive z = new ZipArchive(File.OpenRead(path), ZipArchiveMode.Read)) {
        foreach (ZipArchiveEntry e in z.Entries) {
          string ext = Path.GetExtension(e.Name).ToLowerInvariant();
          if ((ext != ".build" && ext != ".xml" && ext != ".txt") || e.Length > 20000000 || found.Count >= 50) continue;
          using (StreamReader r = new StreamReader(e.Open(), Encoding.UTF8)) {
            try { BuildSource b = Decode(r.ReadToEnd()); if (!b.Empty()) found.Add(new KeyValuePair<string, BuildSource>(Path.GetFileNameWithoutExtension(e.Name), b)); }
            catch (Exception) { } // a readme or something else in the zip
          }
        }
      }
      if (found.Count == 0) throw new Exception("There are no builds in that zip file.");
      return found;
    }

    // For a guide with a file per stage: the first stage with enough passives for this level.
    public int Passives() {
      if (Act > 0) return ActPoints[Act - 1];
      try {
        if (Kind == "xml") {
          MatchCollection specs = Regex.Matches(Text, "<Spec [^>]*>");
          int n; if (!int.TryParse(Attr(Regex.Match(Text, "<Tree [^>]*>").Value, "activeSpec"), out n)) n = 1;
          return n < 1 || n > specs.Count ? -1 : new HashSet<string>(Attr(specs[n - 1].Value, "nodes").Split(new[] { ',' }, StringSplitOptions.RemoveEmptyEntries)).Count;
        }
        object v; Dictionary<string, object> o = (Dictionary<string, object>)Engine.Json.DeserializeObject(Text);
        if (!o.TryGetValue("passives", out v) || !(v is object[])) return -1;
        // The same passive can be listed for both weapon sets, and points in the two sets are shared.
        Dictionary<string, int> sets = new Dictionary<string, int>();
        foreach (object p in (object[])v) {
          Dictionary<string, object> d = p as Dictionary<string, object>; object id = p, ws = null; int set, old;
          if (d != null) { if (!d.TryGetValue("id", out id)) continue; d.TryGetValue("weapon_set", out ws); }
          int.TryParse(Convert.ToString(ws), out set);
          string key = Convert.ToString(id); sets[key] = sets.TryGetValue(key, out old) && old != set ? 0 : set;
        }
        int one = 0, two = 0; foreach (int x in sets.Values) if (x == 1) one++; else if (x == 2) two++;
        return sets.Count - Math.Min(one, two);
      } catch (Exception) { return -1; }
    }

    static string Attr(string tag, string name) { return WebUtility.HtmlDecode(Regex.Match(tag, "\\s" + name + "=\"([^\"]*)\"").Groups[1].Value); }
    static string Title(string tag) { return Regex.Replace(Attr(tag, "title"), "\\^(x[0-9A-Fa-f]{6}|\\d)", "").Trim(); }
    static string WithAttr(string xml, string tag, string name, string value) {
      Match m = Regex.Match(xml, "<" + tag + "(\\s[^>]*)?>");
      if (!m.Success) return xml;
      string t = Regex.IsMatch(m.Value, "\\s" + name + "=\"") ? Regex.Replace(m.Value, "(\\s" + name + "=\")[^\"]*", "${1}" + value) : m.Value.Insert(1 + tag.Length, " " + name + "=\"" + value + "\"");
      return xml.Substring(0, m.Index) + t + xml.Substring(m.Index + m.Length);
    }
    // Which gear, gem or settings set goes with passive tree number i: same title, same {id} in the title, the only one, or the same position.
    static string Partner(string xml, string tag, string title, int i, int trees) {
      MatchCollection sets = Regex.Matches(xml, "<" + tag + " [^>]*>");
      foreach (Match m in sets) if (string.Equals(Title(m.Value), title, StringComparison.OrdinalIgnoreCase)) return Attr(m.Value, "id");
      foreach (Match id in Regex.Matches(title, "\\{([^}]*)\\}")) foreach (Match m in sets) foreach (Match other in Regex.Matches(Title(m.Value), "\\{([^}]*)\\}"))
        foreach (string a in id.Groups[1].Value.Split(',')) foreach (string b in other.Groups[1].Value.Split(',')) if (a.Trim() != "" && a.Trim() == b.Trim()) return Attr(m.Value, "id");
      return sets.Count == 1 ? Attr(sets[0].Value, "id") : sets.Count == trees ? Attr(sets[i].Value, "id") : "";
    }
    // Path of Building guides often keep every stage (Act 1, Act 2, Endgame...) in one build. Returns one build per stage, in the guide's order.
    public static List<KeyValuePair<string, BuildSource>> Stages(BuildSource b, string name) {
      List<KeyValuePair<string, BuildSource>> all = new List<KeyValuePair<string, BuildSource>>();
      MatchCollection specs = b.Kind == "xml" ? Regex.Matches(b.Text, "<Spec [^>]*>") : null;
      if (specs == null || specs.Count < 2) { all.Add(new KeyValuePair<string, BuildSource>(name, b)); return all; }
      for (int i = 0; i < specs.Count; i++) {
        string title = Title(specs[i].Value), x = WithAttr(b.Text, "Tree", "activeSpec", (i + 1).ToString());
        foreach (string[] t in new[] { new[] { "SkillSet", "Skills", "activeSkillSet" }, new[] { "ItemSet", "Items", "activeItemSet" }, new[] { "ConfigSet", "Config", "activeConfigSet" } }) {
          string id = Partner(b.Text, t[0], title, i, specs.Count);
          if (id != "") x = WithAttr(x, t[1], t[2], id);
        }
        string shown = Regex.Replace(title, "\\s*\\{[^}]*\\}", "").Trim();
        all.Add(new KeyValuePair<string, BuildSource>((name.Length > 50 ? name.Substring(0, 50).Trim() : name) + " (" + (i + 1).ToString(specs.Count > 9 ? "00" : "0") + " of " + specs.Count + ") " + (shown == "" ? "Tree " + (i + 1) : shown), new BuildSource { Kind = "xml", Text = x }));
      }
      return all;
    }
    // "Acolyte of Chayula 26 Dec 18.09", for a build that came without a file name.
    public string NameFor(DateTime t) {
      string tag = Regex.Match(Text, "<Build [^>]*>").Value, who = Kind == "xml" ? Attr(tag, "ascendClassName") : "";
      if (who == "" || who == "None") who = Kind == "xml" ? Attr(tag, "className") : "";
      return (who == "" ? "Link" : who) + " " + t.ToString("d MMM HH.mm", System.Globalization.CultureInfo.InvariantCulture);
    }
    // Roughly how many passive points a character has: levels, quest rewards by act (Path of Building's figures) and ascendancy.
    static int PointsAt(int level) {
      int n = level - 1;
      foreach (int l in new[] { 16, 33, 46, 54, 61, 65 }) if (level >= l) n += 4;
      foreach (int l in new[] { 22, 38, 60, 75 }) if (level >= l) n += 2;
      return n;
    }
    // A page of the guide with no passives and no skills, such as a shopping list.
    bool Empty() {
      if (Kind != "build") return false;
      try {
        Dictionary<string, object> o = (Dictionary<string, object>)Engine.Json.DeserializeObject(Text);
        foreach (string k in new[] { "passives", "skills" }) { object v; if (o.TryGetValue(k, out v) && v is object[] && ((object[])v).Length > 0) return false; }
        return true;
      } catch (Exception) { return false; }
    }

    public static int BestStage(List<KeyValuePair<string, BuildSource>> l, int level) {
      int best = 0, bestN = -1, biggest = 0, biggestN = -1;
      for (int i = 0; i < l.Count; i++) if (l[i].Value.Act > 0 && ActLevels[l[i].Value.Act - 1] >= level) return i;
      for (int i = 0; i < l.Count; i++) {
        int n = l[i].Value.Passives();
        if (n > biggestN) { biggest = i; biggestN = n; }
        if (l[i].Value.Act == 0 && n >= PointsAt(level) && (bestN < 0 || n < bestN)) { best = i; bestN = n; }
      }
      return bestN < 0 ? biggest : best;
    }

    // Every guide gets act stages. If its earliest stage is already past the campaign, work the missing acts out from that stage.
    public static List<KeyValuePair<string, BuildSource>> WithActs(List<KeyValuePair<string, BuildSource>> real) {
      int first = -1, least = int.MaxValue;
      for (int i = 0; i < real.Count; i++) {
        int n = real[i].Value.Passives();
        if (real[i].Value.Act > 0 || Regex.IsMatch(real[i].Key, "\\bact\\s*(\\d|one|i)", RegexOptions.IgnoreCase) && n <= 60) return real;
        if (n >= 0 && n < least) { least = n; first = i; }
      }
      List<string> names = new List<string>(); List<BuildSource> builds = new List<BuildSource>();
      if (first >= 0 && least > 60) for (int a = 1; a <= ActNames.Length; a++) if (ActPoints[a - 1] + 10 < least) {
        names.Add(ActNames[a - 1] + " (estimate)"); builds.Add(new BuildSource { Kind = real[first].Value.Kind, Text = real[first].Value.Text, Act = a });
      }
      if (builds.Count == 0) return real;
      // Names come as "Guide (1 of 5) Day1" (already split), "Day1 - Guide" (Mobalytics, cut short), or just the guide's name.
      string title = "";
      foreach (KeyValuePair<string, BuildSource> k in real) {
        Match m = Regex.Match(k.Key, "^(.*?) \\(\\d+ of \\d+\\) (.*)$"); int dash = k.Key.LastIndexOf(" - ", StringComparison.Ordinal);
        string guide = m.Success ? m.Groups[1].Value : real.Count > 1 && dash > 0 ? k.Key.Substring(dash + 3) : k.Key;
        if (guide.Length > title.Length) title = guide;
        names.Add(m.Success ? m.Groups[2].Value : real.Count == 1 ? "Full guide" : dash > 0 ? k.Key.Substring(0, dash) : k.Key);
        builds.Add(k.Value);
      }
      if (title.Length > 50) title = title.Substring(0, 50).Trim();
      List<KeyValuePair<string, BuildSource>> all = new List<KeyValuePair<string, BuildSource>>();
      for (int i = 0; i < builds.Count; i++) all.Add(new KeyValuePair<string, BuildSource>(title + " (" + (i + 1).ToString(builds.Count > 9 ? "00" : "0") + " of " + builds.Count + ") " + names[i], builds[i]));
      return all;
    }

    public static BuildSource Decode(string s) {
      s = s.Trim().TrimStart('\uFEFF');
      if (s.StartsWith(ActMark)) {
        int cut = s.IndexOf('\n'), act; if (cut < 0 || !int.TryParse(s.Substring(ActMark.Length, cut - ActMark.Length), out act) || act < 1 || act > ActNames.Length) throw new Exception("That stage file is damaged. Load the guide again.");
        BuildSource b = Decode(s.Substring(cut + 1)); b.Act = act; return b;
      }
      if (s.StartsWith("{")) return new BuildSource { Kind = "build", Text = s };
      if (s.StartsWith("<")) {
        if (s.IndexOf("<PathOfBuilding", StringComparison.Ordinal) < 0) throw new Exception("That page is not a Path of Building build.");
        return new BuildSource { Kind = "xml", Text = s };
      }
      try {
        string b64 = Regex.Replace(s, @"\s", "").Replace('-', '+').Replace('_', '/').TrimEnd('=');
        b64 += new string('=', (4 - b64.Length % 4) % 4);
        byte[] raw = Convert.FromBase64String(b64);
        using (MemoryStream ms = new MemoryStream(raw, 2, raw.Length - 2)) // skip the zlib header
        using (DeflateStream d = new DeflateStream(ms, CompressionMode.Decompress))
        using (StreamReader r = new StreamReader(d, Encoding.UTF8)) {
          string xml = r.ReadToEnd();
          if (xml.IndexOf("<PathOfBuilding", StringComparison.Ordinal) < 0) throw new Exception();
          return new BuildSource { Kind = "xml", Text = xml };
        }
      } catch (Exception) { throw new Exception("That doesn't look like a build link, a Path of Building code or a .build file."); }
    }
  }
}
