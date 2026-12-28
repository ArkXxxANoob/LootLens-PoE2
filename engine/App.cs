using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Windows.Forms;

namespace BuildTracker {
  using Obj = Dictionary<string, object>;

  static class J {
    public static string S(Obj o, string k) { object v; return o != null && o.TryGetValue(k, out v) && v != null ? Convert.ToString(v, CultureInfo.InvariantCulture) : ""; }
    public static double N(Obj o, string k) { object v; return o != null && o.TryGetValue(k, out v) && v != null ? Convert.ToDouble(v, CultureInfo.InvariantCulture) : 0; }
    public static Obj O(Obj o, string k) { object v; return o != null && o.TryGetValue(k, out v) ? v as Obj : null; }
    public static object[] A(Obj o, string k) { object v; return (o != null && o.TryGetValue(k, out v) ? v as object[] : null) ?? new object[0]; }
    public static string Pct(double d) { return (d > 0 ? "+" : "") + d.ToString("0.#", CultureInfo.InvariantCulture) + "%"; }
  }

  // WHAT THIS APP TOUCHES
  //  - Reads the clipboard once each time you copy (Ctrl+C), and only uses text that starts like a PoE item.
  //  - Reads and writes its own folder, and reads the Path of Building folder.
  //  - Goes online only when you press Load on a build link. Guide pages open in your own browser; for up to
  //    10 minutes after that it watches the Downloads folder for a new .build or .zip file.
  // It never sends keys or clicks, never reads the game's screen or memory, never changes its files, and never talks to it.
  //  - Reads the game's log (Client.txt) only when you press Check my level, once per press, for level-ups only.
  public class MainForm : Form {
    [DllImport("user32.dll")] static extern bool AddClipboardFormatListener(IntPtr hwnd);
    [DllImport("user32.dll")] static extern bool RemoveClipboardFormatListener(IntPtr hwnd);

    readonly string home, engineDir, gearDir, buildsDir, dataDir;
    readonly Engine engine = new Engine();
    readonly TextBox link = new TextBox();
    readonly NumericUpDown level = new NumericUpDown();
    readonly ComboBox stages = new ComboBox(), skills = new ComboBox();
    readonly Label status = new Label(), summary = new Label();
    readonly ListView finds = new ListView(), plan = new ListView(), gear = new ListView(), history = new ListView();
    readonly RichTextBox planText = new RichTextBox(), about = new RichTextBox();
    readonly CheckBox pause = new CheckBox(), showSkips = new CheckBox(), sync = new CheckBox();
    readonly List<Control> needsEngine = new List<Control>();
    BuildSource current;
    string currentName = "";
    Popup popup;
    bool filling;
    DateTime lastRead = DateTime.MinValue;

    public static readonly string[] Slots = { "Weapon 1", "Weapon 2", "Weapon 1 Swap", "Weapon 2 Swap", "Helmet", "Body Armour", "Gloves", "Boots", "Belt", "Amulet", "Ring 1", "Ring 2", "Flask 1", "Flask 2", "Charm 1", "Charm 2", "Charm 3" };
    static string Nice(string slot) {
      switch (slot) {
        case "Weapon 1": return "Main weapon"; case "Weapon 2": return "Off hand";
        case "Weapon 1 Swap": return "2nd set weapon"; case "Weapon 2 Swap": return "2nd set off hand";
        case "Flask 1": return "Life flask"; case "Flask 2": return "Mana flask";
      }
      return slot;
    }

    public MainForm(string homeDir) {
      home = homeDir; engineDir = Path.Combine(home, "engine"); gearDir = Path.Combine(home, "gear");
      buildsDir = Path.Combine(home, "builds"); dataDir = Path.Combine(home, "data");
      Directory.CreateDirectory(gearDir); Directory.CreateDirectory(buildsDir); Directory.CreateDirectory(dataDir);
      Text = Setting("title") == "" ? "LootLens PoE2" : Setting("title"); ClientSize = new Size(1060, 690); MinimumSize = new Size(980, 600);
      Font = new Font("Segoe UI", 9.5f); BackColor = Color.FromArgb(28, 28, 33); ForeColor = Color.Gainsboro;
      StartPosition = FormStartPosition.CenterScreen;
      BuildWindow(); LoadHistory(); LoadFinds();
    }

    // ---------------- window ----------------
    static Label Cap(string text) { return new Label { Text = text, AutoSize = true, Margin = new Padding(3, 8, 3, 3) }; }
    Button Btn(string text, Action click) {
      Button b = new Button { Text = text, AutoSize = true, FlatStyle = FlatStyle.Flat, ForeColor = Color.White, Margin = new Padding(3) };
      b.Click += delegate { click(); }; needsEngine.Add(b); return b;
    }
    static void Dark(Control c) { c.BackColor = Color.FromArgb(40, 40, 47); c.ForeColor = Color.White; }
    static ListView List(ListView v, params object[] cols) {
      v.View = View.Details; v.FullRowSelect = true; v.HideSelection = false; v.MultiSelect = false; v.Dock = DockStyle.Fill; v.BorderStyle = BorderStyle.None; v.ShowItemToolTips = true; Dark(v);
      for (int i = 0; i < cols.Length; i += 2) v.Columns.Add((string)cols[i], (int)cols[i + 1]);
      return v;
    }
    static RichTextBox Rich(RichTextBox r) {
      r.ReadOnly = true; r.Dock = DockStyle.Fill; r.BorderStyle = BorderStyle.None; r.Font = new Font("Segoe UI", 10.5f); r.DetectUrls = false; Dark(r); return r;
    }
    static TabPage Page(string title, Control body, params Control[] bar) {
      TabPage t = new TabPage(title) { BackColor = Color.FromArgb(34, 34, 40), ForeColor = Color.Gainsboro };
      TableLayoutPanel g = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 2 };
      g.RowStyles.Add(new RowStyle(SizeType.AutoSize)); g.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
      FlowLayoutPanel f = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true };
      f.Controls.AddRange(bar);
      g.Controls.Add(f, 0, 0); g.Controls.Add(body, 0, 1); t.Controls.Add(g); return t;
    }
    static void Check(CheckBox c, string text) { c.Text = text; c.AutoSize = true; c.Margin = new Padding(6, 7, 6, 3); }

    void BuildWindow() {
      TableLayoutPanel root = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 5, Padding = new Padding(10) };
      for (int i = 0; i < 3; i++) root.RowStyles.Add(new RowStyle(SizeType.AutoSize));
      root.RowStyles.Add(new RowStyle(SizeType.Percent, 100)); root.RowStyles.Add(new RowStyle(SizeType.AutoSize));

      FlowLayoutPanel a = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true };
      link.Width = 430; Dark(link); link.Margin = new Padding(3, 6, 3, 3); needsEngine.Add(link);
      Check(pause, "Pause (ignore Ctrl+C)");
      a.Controls.AddRange(new Control[] { Cap("Build link or code:"), link, Btn("Load", LoadLink), Btn("Open build file...", OpenFile), Btn("Reset build", AskReset), pause });

      FlowLayoutPanel b = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true };
      stages.Width = 360; stages.DropDownWidth = 520; stages.DropDownStyle = ComboBoxStyle.DropDownList; stages.Margin = new Padding(3, 5, 3, 3); needsEngine.Add(stages);
      skills.Width = 170; skills.DropDownStyle = ComboBoxStyle.DropDownList; skills.Margin = new Padding(3, 5, 3, 3); needsEngine.Add(skills);
      level.Minimum = 1; level.Maximum = 100; level.Value = 52; level.Width = 55; Dark(level); level.Margin = new Padding(3, 6, 3, 3); needsEngine.Add(level);
      b.Controls.AddRange(new Control[] { Cap("Build:"), stages, Cap("My level:"), level, Btn("Set", Reload), Btn("Check my level", CheckLevel), Cap("Main skill:"), skills });
      stages.SelectedIndexChanged += delegate { if (!filling && stages.SelectedItem != null) LoadSaved(stages.SelectedItem.ToString()); };
      skills.SelectedIndexChanged += delegate { if (!filling && skills.SelectedItem != null) PickSkill(((SkillItem)skills.SelectedItem).Index); };

      summary.AutoSize = true; summary.ForeColor = Color.White; summary.Font = new Font("Segoe UI", 10.5f, FontStyle.Bold); summary.Margin = new Padding(3, 8, 3, 2);
      status.AutoSize = true; status.MaximumSize = new Size(1010, 0); status.ForeColor = Color.DeepSkyBlue; status.Margin = new Padding(3, 0, 3, 8);
      FlowLayoutPanel c = new FlowLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, FlowDirection = FlowDirection.TopDown, WrapContents = false };
      c.Controls.Add(summary); c.Controls.Add(status);

      TabControl tabs = new TabControl { Dock = DockStyle.Fill };
      Check(showSkips, "Show skipped items too"); showSkips.CheckedChanged += delegate { ShowFinds(); };
      tabs.TabPages.Add(Page("My finds", List(finds, "Verdict", 130, "Item", 270, "Slot", 105, "Damage", 75, "Survival", 75, "Instead of", 240, "Found", 95),
        Cap("Re-scored against what you wear now, best first."), showSkips, Btn("I equipped the selected one", EquipSelected), Btn("Remove selected", RemoveSelected), Btn("Re-check all", Rescore)));

      SplitContainer split = new SplitContainer { Dock = DockStyle.Fill, SplitterWidth = 6 };
      split.Panel1.Controls.Add(List(plan, "Slot", 105, "You wear", 190, "Guide uses", 135));
      split.Panel2.Controls.Add(Rich(planText));
      split.HandleCreated += delegate { try { split.SplitterDistance = 440; } catch (InvalidOperationException) { } };
      plan.SelectedIndexChanged += delegate { if (plan.SelectedItems.Count > 0) ShowPlan((string)plan.SelectedItems[0].Tag); };
      tabs.TabPages.Add(Page("Upgrade plan", split, Cap("Pick a slot to see the guide's version, what you can realistically find, and the best runes.")));

      Check(sync, "UPDATE MY GEAR: tick this, then Ctrl+C each thing you're wearing, then untick"); sync.Font = new Font("Segoe UI", 9.5f, FontStyle.Bold);
      sync.CheckedChanged += delegate { SyncChanged(); }; needsEngine.Add(sync);
      tabs.TabPages.Add(Page("My gear", List(gear, "Slot", 130, "Wearing", 300, "Runes in it (counted)", 370, "Last updated", 200), sync, Btn("Import my character", ImportMine), Btn("Undo last change", Undo)));
      tabs.TabPages.Add(Page("History", List(history, "Time", 95, "Verdict", 125, "Item", 270, "Damage", 75, "Survival", 75, "Instead of", 230, "Build", 230)));
      Rich(about); about.Text = AboutText;
      tabs.TabPages.Add(Page("How it decides + safety", about));

      root.Controls.Add(a, 0, 0); root.Controls.Add(b, 0, 1); root.Controls.Add(c, 0, 2); root.Controls.Add(tabs, 0, 3);
      root.Controls.Add(new Label { Text = "This product isn't affiliated with or endorsed by Grinding Gear Games in any way.", AutoSize = true, ForeColor = Color.Gray, Margin = new Padding(3, 6, 3, 0) }, 0, 4);
      Controls.Add(root);
      // A name bar, so a personal copy (data/title.txt) can't be mistaken for the public one.
      bool personal = Setting("title") != "";
      Controls.Add(new Label { Dock = DockStyle.Top, Height = 34, TextAlign = ContentAlignment.MiddleLeft, Padding = new Padding(10, 0, 0, 0), ForeColor = Color.White, Font = new Font("Segoe UI", 12f, FontStyle.Bold),
        BackColor = personal ? Color.FromArgb(24, 110, 62) : Color.FromArgb(92, 58, 150), Text = personal ? Setting("title").ToUpperInvariant() : "LootLens PoE2" });
      foreach (Control x in needsEngine) x.Enabled = false;
    }

    const string AboutText = @"HOW IT DECIDES
Every item is put on your character inside Path of Building's calculator, and the result is compared with what you wear now.
  Damage = DPS of the main skill chosen at the top.   Survival = how much damage you can take before dying.

  EQUIP  -  a clear upgrade.
  SLIGHTLY BETTER  -  an upgrade, but a small one.
  YOUR CALL  -  a trade: more damage but easier to kill, much safer but less damage, or it costs you Spirit.
  KEEP  -  useful later: you can't use it yet, it needs a socket or runes first, or it's a jewel this build wants.
  SKIP  -  no real gain.
  CAN'T READ  -  Path of Building doesn't know the item. The app never guesses.

RUNES, SOUL CORES AND IDOLS
  Each one is tried in every item you wear that can hold it, and the best place is shown with what it adds there.
  SOCKET IT  -  there's an empty socket and it helps.   SWAP IN  -  better than one you have. Swapping destroys the old one.
  KEEP  -  it would help, but the item needs a socket first.   The runes in your gear are listed in the My gear tab.

GEMS
  Skill gems are compared with the level you'd normally have. Support gems are tried on every skill in the build, and as a swap for
  each support on your main skill. Uncut gems show what they can make. IN USE  -  the build has it, with what it adds.
  The app knows the build's gems, not the ones in your bag.

CHARMS, TABLETS AND RELICS
  Charms are rated by what they protect you from, how much that matters for you, and how often they work. Path of Building has no number
  for being frozen or stunned, so this is a rule of thumb. So are tablets (loot in maps) and relics (Trial of the Sekhemas only).

WAYSTONES
  A waystone opens one endgame map. The app adds up risk: monster level above yours, your low resistances, and each dangerous modifier.
  GOOD TO RUN  -  risk 0 to 3.   RISKY  -  4 to 7.   NOT YET  -  8 or more.
  This is a rule of thumb, not a calculation. Path of Building can't simulate PoE2 maps.

  The exact rule for gear: score = damage change + 40% of the survival change + 30% of the movement speed change.
  3 or more is EQUIP, 0.75 or more is SLIGHTLY BETTER. Losing over 10% survival, or over 3% damage, is never an automatic EQUIP.

WHAT IT CAN'T KNOW
  - Your real passive tree and gems, unless you load your own character from Path of Building. Until then it uses the guide's.
  - Item rarity is shown but not scored. Special effects Path of Building can't calculate are listed as not counted.

SAFETY
  What it does: reads the clipboard once each time you press Ctrl+C, and shows you information.
  Check my level reads the game's log file (Client.txt) once each time you press it, and uses only the level-up lines.
  What it never does: press keys or click for you, read the game's screen or memory, change the game or its files, or do anything in the game on a timer.
  It goes online only when you press Load on a build link. For guide pages like Mobalytics it opens your browser, then watches
  your Downloads folder for the build file for up to 10 minutes.
  Grinding Gear Games allows separate tools like this but doesn't encourage them. Nobody outside GGG can promise what they'll decide.

This product isn't affiliated with or endorsed by Grinding Gear Games in any way.
Calculations by Path of Building Community (PoE2), MIT licence.";

    // ---------------- start-up ----------------
    protected override void OnShown(EventArgs e) {
      base.OnShown(e);
      string pob = FindPob();
      if (pob == null) { status.Text = "Path of Building folder not found. Close and reopen this to choose it."; return; }
      Busy("Starting Path of Building's calculator (about 5-20 seconds)...");
      engine.Run<bool>(delegate { engine.Start(pob, engineDir); return true; }, Ui<bool>(delegate {
        foreach (Control x in needsEngine) x.Enabled = true;
        AddClipboardFormatListener(Handle);
        decimal lv; if (decimal.TryParse(Setting("level"), out lv) && lv >= 1 && lv <= 100) level.Value = lv;
        FillStages();
        string last = Setting("build");
        if (last == "" || !File.Exists(Path.Combine(buildsDir, last))) last = stages.Items.Count > 0 ? stages.Items[0].ToString() : "";
        if (last != "") LoadSaved(last); else Done("Welcome! 1) Set your level.  2) Paste a guide or Path of Building link and press Load.  3) Go to My gear and copy what you're wearing.");
      }));
    }

    string FindPob() {
      List<string> tries = new List<string> { Setting("pob") };
      DirectoryInfo up = Directory.GetParent(home);
      if (up != null) { tries.Add(Path.Combine(up.FullName, "PathOfBuildingCommunity-PoE2-Portable")); tries.Add(Path.Combine(up.FullName, "PathOfBuildingCommunity-PoE2-Portable", "PathOfBuildingCommunity-PoE2-Portable")); }
      tries.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Path of Building Community (PoE2)"));
      foreach (string t in tries) if (IsPob(t)) return t;
      using (FolderBrowserDialog d = new FolderBrowserDialog { Description = "Choose your Path of Building (PoE2) folder - the one with Launch.lua in it" })
        if (d.ShowDialog(this) == DialogResult.OK && IsPob(d.SelectedPath)) { Setting("pob", d.SelectedPath); return d.SelectedPath; }
      return null;
    }
    static bool IsPob(string d) { return d != "" && File.Exists(Path.Combine(d, "Launch.lua")) && File.Exists(Path.Combine(d, "Modules", "BuildExportPoE2.lua")); }

    // ---------------- helpers ----------------
    string Setting(string k) { string f = Path.Combine(dataDir, k + ".txt"); return File.Exists(f) ? File.ReadAllText(f).Trim() : ""; }
    void Setting(string k, string v) { File.WriteAllText(Path.Combine(dataDir, k + ".txt"), v); }
    void Busy(string s) { status.ForeColor = Color.Gold; status.Text = s; }
    void Done(string s) { status.ForeColor = Color.DeepSkyBlue; status.Text = s; }
    void Fail(Exception err) {
      status.ForeColor = Color.Tomato; status.Text = "Something went wrong: " + err.Message.Split('\n')[0];
      try { File.AppendAllText(Path.Combine(dataDir, "errors.txt"), DateTime.Now + "  " + err + Environment.NewLine); } catch (IOException) { }
    }
    Action<T, Exception> Ui<T>(Action<T> ok) { return Ui<T>(ok, true); }
    Action<T, Exception> Ui<T>(Action<T> ok, bool box) {
      return delegate(T r, Exception err) {
        if (IsDisposed || !IsHandleCreated) return;
        BeginInvoke((Action)delegate {
          if (err == null) { ok(r); return; }
          Fail(err);
          if (box) MessageBox.Show(this, err.Message, "LootLens PoE2", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        });
      };
    }
    class SkillItem { public int Index; public string Name; public override string ToString() { return Name; } }
    static string Clean(string text) { return text.Replace("\r", "").Trim(); }
    string GearFile(string slot) { return Path.Combine(gearDir, slot + ".txt"); }

    // ---------------- builds ----------------
    const string Mine = "My character";
    void FillStages() {
      filling = true; stages.Items.Clear();
      foreach (string f in Directory.GetFiles(buildsDir).OrderBy(delegate(string x) { return x; }, StringComparer.OrdinalIgnoreCase)) stages.Items.Add(Path.GetFileName(f));
      stages.SelectedItem = currentName; filling = false;
    }
    void LoadLink() {
      string text = link.Text;
      Busy("Reading the build...");
      engine.Run<BuildSource>(delegate { return BuildSource.From(text); }, delegate(BuildSource b, Exception err) {
        NeedsBrowser page = err as NeedsBrowser;
        if (page == null) { Ui<BuildSource>(delegate(BuildSource x) { AddGuide(BuildSource.Stages(x, x.NameFor(DateTime.Now))); })(b, err); return; }
        if (!IsDisposed) BeginInvoke((Action)delegate { AskBrowser(page.Link); });
      });
    }
    void OpenFile() {
      using (OpenFileDialog d = new OpenFileDialog { Filter = "Builds (*.build;*.zip;*.xml;*.txt)|*.build;*.zip;*.xml;*.txt|All files|*.*", Multiselect = true })
        if (d.ShowDialog(this) == DialogResult.OK) OpenFiles(d.FileNames);
    }
    void OpenFiles(string[] files) {
      try {
        List<KeyValuePair<string, BuildSource>> all = new List<KeyValuePair<string, BuildSource>>();
        foreach (string f in files) foreach (KeyValuePair<string, BuildSource> k in BuildSource.FromFile(f)) all.AddRange(BuildSource.Stages(k.Value, k.Key));
        StopWaiting(); AddGuide(all);
      } catch (Exception e) { Fail(e); MessageBox.Show(this, e.Message, "LootLens PoE2"); }
    }
    string loadedNote = "";
    static string Safe(string name) {
      foreach (char c in Path.GetInvalidFileNameChars()) name = name.Replace(c, ' ');
      name = name.Trim(' ', '.'); return name == "" ? "Build" : name.Length > 100 ? name.Substring(0, 100) : name;
    }

    // ---- guide pages: the person downloads the build in their own browser, and the tracker picks it up ----
    [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SHGetKnownFolderPath([MarshalAs(UnmanagedType.LPStruct)] Guid id, uint flags, IntPtr token, out IntPtr path);
    static string DownloadsFolder() {
      try {
        IntPtr p;
        if (SHGetKnownFolderPath(new Guid("374DE290-123F-4565-9164-39C4925E467B"), 0, IntPtr.Zero, out p) == 0) { string s = Marshal.PtrToStringUni(p); Marshal.FreeCoTaskMem(p); if (Directory.Exists(s)) return s; }
      } catch (Exception) { }
      return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Downloads");
    }
    FileSystemWatcher watcher; Timer waitLimit; readonly HashSet<string> tried = new HashSet<string>();
    bool Waiting { get { return watcher != null; } }

    void AskBrowser(string page) {
      Uri u;
      if (!Uri.TryCreate(page, UriKind.Absolute, out u) || (u.Scheme != "http" && u.Scheme != "https")) { Done("That isn't a web link."); return; }
      bool moba = u.Host.EndsWith("mobalytics.gg", StringComparison.OrdinalIgnoreCase);
      string how = moba ? "On the page, find 'Build Planner Export' and click 'Download Build File'."
        : "On the page, look for a build file download (.build), or a Path of Building link or code to copy.";
      if (MessageBox.Show(this, "I'll open this guide in your browser.\n\n" + how + "\n\nI'll load it by itself: I'll watch your Downloads folder for a new build file, and your clipboard for a build code, for the next 10 minutes.",
        "Get the build from " + u.Host, MessageBoxButtons.OKCancel, MessageBoxIcon.Information) != DialogResult.OK) { Done("Cancelled."); return; }
      StartWaiting(DownloadsFolder());
      try { System.Diagnostics.Process.Start(new System.Diagnostics.ProcessStartInfo(u.AbsoluteUri) { UseShellExecute = true }); }
      catch (Exception e) { Fail(e); return; }
      Busy("Waiting for the build. " + how);
    }
    void StartWaiting(string folder) {
      StopWaiting(); tried.Clear();
      if (!Directory.Exists(folder)) { Fail(new Exception("I can't find your Downloads folder. Use Open build file instead.")); return; }
      watcher = new FileSystemWatcher(folder) { NotifyFilter = NotifyFilters.FileName | NotifyFilters.LastWrite | NotifyFilters.Size, SynchronizingObject = this };
      watcher.Created += delegate(object o, FileSystemEventArgs e) { Arrived(e.FullPath); };
      watcher.Changed += delegate(object o, FileSystemEventArgs e) { Arrived(e.FullPath); };
      watcher.Renamed += delegate(object o, RenamedEventArgs e) { Arrived(e.FullPath); }; // browsers rename when a download finishes
      watcher.EnableRaisingEvents = true;
      waitLimit = new Timer { Interval = 10 * 60 * 1000 };
      waitLimit.Tick += delegate { StopWaiting(); Done("I stopped waiting for a build file. Press Load to try again, or use Open build file."); };
      waitLimit.Start();
    }
    void StopWaiting() {
      if (watcher != null) { watcher.EnableRaisingEvents = false; watcher.Dispose(); watcher = null; }
      if (waitLimit != null) { waitLimit.Stop(); waitLimit.Dispose(); waitLimit = null; }
    }
    void Arrived(string file) {
      string ext = Path.GetExtension(file).ToLowerInvariant();
      if (!Waiting || (ext != ".build" && ext != ".zip") || !tried.Add(file)) return;
      Timer settle = new Timer { Interval = 1200 }; // let the browser finish writing
      settle.Tick += delegate {
        settle.Dispose();
        if (!Waiting) return;
        try { BuildSource.FromFile(file); } catch (Exception) { tried.Remove(file); return; } // not a build, or not finished yet
        OpenFiles(new[] { file }); Activate();
      };
      settle.Start();
    }

    // Anything you load is a guide. Only "Import my character" may change My gear.
    readonly List<string> toDelete = new List<string>(); // files the new ones replace
    readonly Dictionary<string, string> toSave = new Dictionary<string, string>(); // new builds, written only once the one being opened has loaded
    void AddGuide(List<KeyValuePair<string, BuildSource>> all) {
      all = BuildSource.WithActs(all);
      int pick = BuildSource.BestStage(all, (int)level.Value);
      string load = ""; toSave.Clear(); toDelete.Clear();
      for (int i = 0; i < all.Count; i++) {
        string name = Safe(all[i].Key); if (name.StartsWith(Mine)) name = "Guide - " + name;
        if (i == pick) load = name; else toSave[Path.Combine(buildsDir, name + "." + all[i].Value.Kind)] = all[i].Value.Saved;
      }
      loadedNote = all.Count > 1 ? "This guide has " + all.Count + " stages. I picked the closest for level " + level.Value + "; switch stages in the Build list" : "";
      Keep(all[pick].Value, load, false);
    }
    void Keep(BuildSource b, string name, bool mine) {
      string file = name + "." + b.Kind;
      toSave[Path.Combine(buildsDir, file)] = b.Saved;
      LoadBuild(b, file, mine);
    }
    void ImportMine() {
      string text = link.Text.Trim();
      if (text == "") using (OpenFileDialog d = new OpenFileDialog { Title = "Your character, exported from Path of Building", Filter = "Path of Building (*.xml;*.txt)|*.xml;*.txt" }) {
        if (d.ShowDialog(this) != DialogResult.OK) { Done("To import your character, paste its Path of Building code in the box at the top, then press Import my character."); return; }
        try { text = File.ReadAllText(d.FileName); } catch (Exception e) { Fail(e); return; }
      }
      Busy("Reading your character...");
      engine.Run<BuildSource>(delegate { return BuildSource.From(text); }, Ui<BuildSource>(delegate(BuildSource b) {
        if (b.Kind != "xml") { Done("That's a guide file, not a character from Path of Building. My gear wasn't changed."); return; }
        if (MessageBox.Show(this, "Only do this with YOUR OWN character, not someone's guide.\n\nIt replaces everything in My gear with the items in this build, and uses its passive tree and gems. Your last guide stays as the target.\n\nUndo last change brings your old gear back.",
          "Replace My gear?", MessageBoxButtons.OKCancel, MessageBoxIcon.Warning, MessageBoxDefaultButton.Button2) != DialogResult.OK) { Done("Cancelled. My gear wasn't changed."); return; }
        Keep(b, Mine, true);
      }));
    }
    void LoadSaved(string file) {
      try {
        string path = Path.Combine(buildsDir, file); BuildSource b = BuildSource.Decode(File.ReadAllText(path));
        // Files from an older version may hold several stages, or stages without the act ones. Split them again, once.
        if (!file.StartsWith(Mine) && b.Kind == "xml" && b.Act == 0) {
          System.Text.RegularExpressions.Match m = System.Text.RegularExpressions.Regex.Match(file, "^(.*?) \\(\\d+ of (\\d+)\\) ");
          string name = m.Success ? m.Groups[1].Value : file.StartsWith("Link ") ? b.NameFor(File.GetLastWriteTime(path)) : Path.GetFileNameWithoutExtension(file);
          List<KeyValuePair<string, BuildSource>> all = BuildSource.Stages(b, name);
          int before = all.Count; all = BuildSource.WithActs(all);
          if (all.Count > 1 && (!m.Success || m.Groups[2].Value == before.ToString() && all.Count > before)) {
            string[] outdated = m.Success ? Directory.GetFiles(buildsDir, name + " (* of " + before + ") *.xml") : new[] { path };
            AddGuide(all); toDelete.AddRange(outdated); return;
          }
        }
        LoadBuild(b, file, false);
      } catch (Exception e) { Fail(e); }
    }
    // ---- "Reset build": takes everything about the current build away, and can bring the last reset back ----
    string ResetDir { get { return Path.Combine(dataDir, "last reset"); } }
    int resets; // work started before a reset must not put the old build back
    static string[] FilesIn(string dir, string pattern) { return Directory.Exists(dir) ? Directory.GetFiles(dir, pattern) : new string[0]; }
    // Moves files into one part of the last-reset copy, replacing what that part held. Leaves the copy alone if there is nothing to move.
    void SetAside(string part, IEnumerable<string> files) {
      string[] list = files.Where(File.Exists).ToArray(); if (list.Length == 0) return;
      string to = Path.Combine(ResetDir, part);
      if (Directory.Exists(to)) Directory.Delete(to, true);
      Directory.CreateDirectory(to);
      foreach (string f in list) File.Move(f, Path.Combine(to, Path.GetFileName(f)));
    }
    void AskReset() {
      using (Form d = new Form { Text = "Reset build", ClientSize = new Size(500, 240), FormBorderStyle = FormBorderStyle.FixedDialog, MaximizeBox = false, MinimizeBox = false, StartPosition = FormStartPosition.CenterParent, BackColor = BackColor, ForeColor = ForeColor, Font = Font }) {
        bool saved = Directory.Exists(ResetDir) && Directory.GetFiles(ResetDir, "*", SearchOption.AllDirectories).Length > 0;
        d.Controls.Add(new Label { Location = new Point(16, 14), Size = new Size(468, 92), Text = "This removes the guide, all its stages and your main skill choice, so you can load a different build.\n\nMy gear and My finds stay, unless you tick this:" });
        CheckBox all = new CheckBox { Location = new Point(18, 110), AutoSize = true, Text = "New character: clear My gear, My finds and History too" };
        Label note = new Label { Location = new Point(16, 142), Size = new Size(468, 36), ForeColor = Color.Silver, Text = "If you change your mind, open this again and press Bring back last reset. Only the last reset is kept." };
        Button go = Btn("Reset", delegate { d.DialogResult = DialogResult.Yes; }), back = Btn("Bring back last reset", delegate { d.DialogResult = DialogResult.Retry; }), no = Btn("Cancel", delegate { d.DialogResult = DialogResult.Cancel; });
        needsEngine.Remove(go); needsEngine.Remove(back); needsEngine.Remove(no);
        go.Enabled = no.Enabled = true; back.Enabled = saved;
        FlowLayoutPanel row = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 48, Padding = new Padding(10, 4, 10, 4) };
        row.Controls.AddRange(new Control[] { go, back, no });
        d.Controls.AddRange(new Control[] { all, note, row }); d.CancelButton = no; d.ActiveControl = no;
        DialogResult a = d.ShowDialog(this);
        try { if (a == DialogResult.Yes) ResetBuild(all.Checked); else if (a == DialogResult.Retry) BringBack(); } catch (Exception e) { Fail(e); }
      }
    }
    void ResetBuild(bool character) {
      resets++; generation++; StopWaiting();
      string[] builds = FilesIn(buildsDir, "*");
      SetAside("builds", builds);
      if (builds.Length > 0) SetAside("data", FilesIn(dataDir, "skill *.txt").Concat(new[] { Path.Combine(dataDir, "build.txt"), Path.Combine(dataDir, "guide.txt") }));
      if (character) {
        sync.Checked = false;
        SetAside("gear", FilesIn(gearDir, "*.txt"));
        SetAside("character", new[] { FindsFile, LogFile, Path.Combine(dataDir, "character.txt"), Path.Combine(dataDir, "not me.txt") });
        store.Clear(); finds.Items.Clear(); history.Items.Clear(); gear.Items.Clear();
      }
      current = null; currentName = ""; loadedNote = ""; link.Text = "";
      filling = true; stages.Items.Clear(); skills.Items.Clear(); filling = false;
      guide.Clear(); plans.Clear(); plan.Items.Clear(); planText.Clear(); summary.Text = "";
      Done("Build removed. Paste a new guide link and press Load, or use Open build file." + (character ? " Then copy your new character's gear in My gear." : " Your gear is still saved."));
    }
    void BringBack() {
      resets++; generation++; StopWaiting();
      string b = Path.Combine(ResetDir, "builds"), g = Path.Combine(ResetDir, "gear");
      if (Directory.Exists(g)) { Backup(); foreach (string f in FilesIn(gearDir, "*.txt")) File.Delete(f); }
      foreach (KeyValuePair<string, string> part in new Dictionary<string, string> { { b, buildsDir }, { g, gearDir }, { Path.Combine(ResetDir, "data"), dataDir }, { Path.Combine(ResetDir, "character"), dataDir } })
        foreach (string f in FilesIn(part.Key, "*")) File.Copy(f, Path.Combine(part.Value, Path.GetFileName(f)), true);
      if (Directory.Exists(Path.Combine(ResetDir, "character"))) { store.Clear(); LoadFinds(); history.Items.Clear(); LoadHistory(); }
      Directory.Delete(ResetDir, true);
      FillStages();
      string last = Setting("build");
      if (last == "" || !File.Exists(Path.Combine(buildsDir, last))) last = stages.Items.Count > 0 ? stages.Items[0].ToString() : "";
      if (last != "") LoadSaved(last); else Done("Brought back. Now load a build.");
    }

    // ---- "Check my level": reads the game's own log (Client.txt) once per press, only for "X is now level N" lines ----
    public class LevelUp { public string Name, Class; public int Level; }
    static readonly System.Text.RegularExpressions.Regex LevelLine = new System.Text.RegularExpressions.Regex(@"\] : (\S+) \(([^()]+)\) is now level (\d{1,3})\s*$");
    // The newest level-up of each character, newest first. Chat lines never match: they have a name before the colon.
    public static List<LevelUp> LevelUps(string file) {
      List<LevelUp> found = new List<LevelUp>();
      using (FileStream f = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
        if (f.Length > 60000000) f.Seek(-60000000, SeekOrigin.End);
        using (StreamReader r = new StreamReader(f, System.Text.Encoding.UTF8)) {
          string line;
          while ((line = r.ReadLine()) != null) {
            if (line.IndexOf(" is now level ", StringComparison.Ordinal) < 0) continue;
            System.Text.RegularExpressions.Match m = LevelLine.Match(line);
            if (!m.Success) continue;
            string name = m.Groups[1].Value;
            found.RemoveAll(delegate(LevelUp u) { return u.Name == name; });
            found.Insert(0, new LevelUp { Name = name, Class = m.Groups[2].Value, Level = int.Parse(m.Groups[3].Value) });
          }
        }
      }
      return found;
    }
    static string FindLog() {
      List<string> roots = new List<string>();
      try {
        string steam = Microsoft.Win32.Registry.GetValue("HKEY_CURRENT_USER\\Software\\Valve\\Steam", "SteamPath", "") as string;
        if (!string.IsNullOrEmpty(steam)) {
          roots.Add(Path.Combine(steam, "steamapps", "common"));
          string libs = Path.Combine(steam, "steamapps", "libraryfolders.vdf");
          if (File.Exists(libs)) foreach (System.Text.RegularExpressions.Match m in System.Text.RegularExpressions.Regex.Matches(File.ReadAllText(libs), "\"path\"\\s+\"([^\"]+)\""))
            roots.Add(Path.Combine(m.Groups[1].Value.Replace("\\\\", "\\"), "steamapps", "common"));
        }
      } catch (Exception) { }
      foreach (DriveInfo d in DriveInfo.GetDrives()) {
        if (d.DriveType != DriveType.Fixed) continue;
        foreach (string r in new[] { "Program Files (x86)\\Steam\\steamapps\\common", "SteamLibrary\\steamapps\\common", "Steam\\steamapps\\common", "Program Files (x86)\\Grinding Gear Games", "Program Files\\Grinding Gear Games", "Program Files\\Epic Games", "Epic Games" })
          roots.Add(Path.Combine(d.Name, r));
      }
      string best = "";
      foreach (string r in roots) foreach (string g in new[] { "Path of Exile 2", "PathOfExile2" }) {
        string f = Path.Combine(r, g, "logs", "Client.txt");
        try { if (File.Exists(f) && (best == "" || File.GetLastWriteTime(f) > File.GetLastWriteTime(best))) best = f; } catch (Exception) { }
      }
      return best;
    }
    void CheckLevel() {
      try {
        string file = Setting("log");
        if (!File.Exists(file)) file = FindLog();
        if (file == "") using (OpenFileDialog d = new OpenFileDialog { Title = "Find Client.txt in your Path of Exile 2 folder, inside 'logs'", Filter = "Client.txt|Client.txt" }) {
          if (d.ShowDialog(this) != DialogResult.OK) { Done("I couldn't find the game's log. Type your level instead and press Set."); return; }
          file = d.FileName;
        }
        List<LevelUp> ups = LevelUps(file);
        Setting("log", file);
        if (ups.Count == 0) { Done("The game's log has no level-ups in it (it must be in English). Type your level instead and press Set."); return; }
        string me = Setting("character");
        List<string> others = new List<string>(Setting("not me").Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries));
        LevelUp mine = null;
        foreach (LevelUp u in ups) {
          if (u.Name == me) { mine = u; break; }
          if (others.Contains(u.Name)) continue;
          DialogResult a = MessageBox.Show(this, u.Name + " (" + u.Class + ") is now level " + u.Level + ".\n\nIs this the character you're playing?", "Check my level", MessageBoxButtons.YesNoCancel, MessageBoxIcon.Question);
          if (a == DialogResult.Cancel) { Done("Cancelled. Your level wasn't changed."); return; }
          if (a == DialogResult.Yes) { mine = u; break; }
          others.Add(u.Name);
        }
        if (mine == null) { Setting("not me", ""); Setting("character", ""); Done("None of those was yours. Type your level instead and press Set."); return; }
        if (me != "" && me != mine.Name) others.Clear(); // changed character: ask again about the old one if it levels
        Setting("character", mine.Name); Setting("not me", string.Join(" ", others.ToArray()));
        UseLevel(mine);
      } catch (Exception e) { Fail(e); }
    }
    void UseLevel(LevelUp u) {
      if (level.Value == u.Level) { Done(u.Name + " is still level " + u.Level + "."); return; }
      level.Value = Math.Max(1, Math.Min(100, u.Level));
      Setting("level", level.Value.ToString(CultureInfo.InvariantCulture));
      if (current == null) { Done(u.Name + " is level " + u.Level + "."); return; }
      loadedNote = u.Name + " is level " + u.Level + ". Check the Build list for the stage that fits";
      Reload();
    }
    void Reload() { if (current != null) LoadBuild(current, currentName, false); }

    void LoadBuild(BuildSource b, string file, bool takeGear) {
      Busy("Working out this build...");
      int started = resets;
      string lv = level.Value.ToString(CultureInfo.InvariantCulture);
      bool own = file.StartsWith(Mine + ".");
      string guideFile = Path.Combine(buildsDir, Setting("guide") == "" ? "?none" : Setting("guide"));
      engine.Run<Obj>(delegate {
        if (own && File.Exists(guideFile)) { BuildSource g = BuildSource.Decode(File.ReadAllText(guideFile)); engine.Call("LH_load", g.Kind, g.Text, lv, "0", g.Act.ToString()); }
        engine.Call("LH_load", b.Kind, b.Text, takeGear ? "" : lv, own ? "1" : "0", b.Act.ToString());
        if (takeGear) {
          object[] items = engine.CallList("LH_export");
          if (items.Length > 0) {
            Backup();
            foreach (string s in Slots) File.Delete(GearFile(s));
            foreach (Obj it in items) File.WriteAllText(GearFile(J.S(it, "slot")), J.S(it, "text"));
          }
        }
        Obj worn = WearAll();
        // Go back to the main skill you chose last time for this build.
        string want = Setting("skill " + file);
        foreach (Obj s in J.A(worn, "skills")) if (want != "" && J.S(s, "name") == want && J.S(s, "index") != J.S(worn, "main")) {
          string bad = J.S(worn, "bad"); worn = engine.CallJson("LH_main", J.S(s, "index")); worn["bad"] = bad; break;
        }
        return worn;
      }, delegate(Obj info, Exception err) {
        if (err != null) { KeepOld(err, b); return; }
        Ui<Obj>(delegate(Obj ok) { Loaded(ok, b, file, takeGear, own, started); })(info, null);
      });
    }
    // The new build wouldn't load. Save nothing, and put the build you had back, because the calculator has let go of it.
    void KeepOld(Exception err, BuildSource failed) {
      if (IsDisposed || !IsHandleCreated) return;
      BeginInvoke((Action)delegate {
        toSave.Clear(); toDelete.Clear(); loadedNote = ""; Fail(err); FillStages();
        MessageBox.Show(this, err.Message + (current != null && current != failed ? "\n\nYour current build is still loaded." : ""), "LootLens PoE2", MessageBoxButtons.OK, MessageBoxIcon.Warning);
        if (current != null && current != failed) { loadedNote = "The other build couldn't be loaded, so I kept this one"; LoadBuild(current, currentName, false); }
      });
    }
    void Loaded(Obj info, BuildSource b, string file, bool takeGear, bool own, int started) {
        if (started != resets) { toSave.Clear(); toDelete.Clear(); return; }
        foreach (string f in toDelete) File.Delete(f);
        foreach (KeyValuePair<string, string> f in toSave) File.WriteAllText(f.Key, f.Value);
        toSave.Clear(); toDelete.Clear();
        if (!own) Setting("guide", file);
        current = b; currentName = file; Setting("build", file);
        if (takeGear) level.Value = Math.Max(1, Math.Min(100, (decimal)J.N(info, "level")));
        Setting("level", level.Value.ToString(CultureInfo.InvariantCulture));
        FillStages(); ShowInfo(info); AfterChange();
    }

    // worker thread
    Obj WearAll() {
      List<string> bad = new List<string>();
      foreach (string s in Slots) if (engine.Call("LH_wear", s, File.Exists(GearFile(s)) ? File.ReadAllText(GearFile(s)) : "") != "ok") bad.Add(Nice(s));
      Obj info = engine.CallJson("LH_ready");
      info["bad"] = string.Join(", ", bad.ToArray());
      return info;
    }
    void PickSkill(int index) {
      Busy("Switching main skill...");
      if (skills.SelectedItem != null) Setting("skill " + currentName, skills.SelectedItem.ToString());
      engine.Run<Obj>(delegate { return engine.CallJson("LH_main", index.ToString()); }, Ui<Obj>(delegate(Obj i) { ShowInfo(i); AfterChange(); }));
    }
    void Rewear() {
      if (current == null) { Done("Saved. Load a build to see how your gear scores."); return; }
      Busy("Updating your gear...");
      engine.Run<Obj>(WearAll, Ui<Obj>(delegate(Obj i) { ShowInfo(i); AfterChange(); }));
    }

    void ShowInfo(Obj info) {
      if (current == null) return; // the build was reset while this was being worked out
      filling = true; skills.Items.Clear();
      foreach (Obj s in J.A(info, "skills")) {
        SkillItem it = new SkillItem { Index = (int)J.N(s, "index"), Name = J.S(s, "name") };
        skills.Items.Add(it); if (it.Index == (int)J.N(info, "main")) skills.SelectedItem = it;
      }
      filling = false;
      Obj now = J.O(info, "now"), res = J.O(now, "res");
      summary.Text = string.Format("{0}, level {1}:  {2:N0} {9}   |   {3:N0} life, {4:N0} shield   |   Fire {5}%  Cold {6}%  Lightning {7}%  Chaos {8}%",
        J.S(info, "class"), J.S(info, "level"), J.N(now, "dps"), J.N(now, "life"), J.N(now, "es"), J.N(res, "Fire"), J.N(res, "Cold"), J.N(res, "Lightning"), J.N(res, "Chaos"), J.S(info, "perHit") == "True" ? "damage per hit" : "DPS");

      Dictionary<string, string> worn = new Dictionary<string, string>(), runes = new Dictionary<string, string>();
      foreach (Obj g in J.A(info, "gear")) {
        worn[J.S(g, "slot")] = J.S(g, "name");
        double free = J.N(g, "free"); string r = J.S(g, "runes");
        runes[J.S(g, "slot")] = r + (free > 0 ? (r == "" ? "" : ", ") + free + (free == 1 ? " empty socket" : " empty sockets") : "");
      }
      gear.Items.Clear(); int old = 0;
      foreach (string s in Slots) {
        if (s == "Weapon 2 Swap" && !worn.ContainsKey(s)) continue;
        string when = "not saved yet - copy it with Update my gear"; bool fresh = false;
        if (File.Exists(GearFile(s))) {
          { string t = File.ReadAllText(GearFile(s)); fresh = t.Contains("Item Level:") || !t.StartsWith("Item Class:"); }
          when = fresh ? File.GetLastWriteTime(GearFile(s)).ToString("dd MMM, HH:mm") : "old copy (not from Ctrl+C) - please update";
          if (!fresh) old++;
        }
        string name; if (!worn.TryGetValue(s, out name)) name = File.Exists(GearFile(s)) ? "(not used with your current weapon)" : "";
        string inside; runes.TryGetValue(s, out inside);
        gear.Items.Add(new ListViewItem(new[] { Nice(s), name, inside ?? "", when }) { ForeColor = fresh ? Color.White : Color.Gold });
      }
      List<string> warn = new List<string>();
      if (loadedNote != "") { warn.Add(loadedNote); loadedNote = ""; }
      foreach (object x in J.A(info, "warnings")) warn.Add(x.ToString());
      if (J.S(info, "bad") != "") warn.Add("could not read your saved: " + J.S(info, "bad"));
      if (J.A(info, "gear").Length == 0) warn.Add("My gear is empty, so numbers are low. Open the My gear tab, tick Update my gear, and copy what you're wearing");
      else if (J.N(now, "dps") <= 0) warn.Add("this main skill shows no damage, pick another");
      if (old > 0) warn.Add(old + " of your saved items are old copies, so update them in My gear");
      if (!currentName.StartsWith(Mine + ".")) warn.Add("DPS uses the guide's tree and gems, not yours");
      Done("Ready - hover an item in the game and press Ctrl+C." + (warn.Count > 0 ? "\nNote: " + string.Join("; ", warn.ToArray()) + "." : ""));
    }

    // Gear, build, level or skill changed: every stored find and the plan are out of date.
    int generation;
    void AfterChange() { generation++; Rescore(); LoadPlan(); }

    // ---------------- clipboard ----------------
    protected override void WndProc(ref Message m) { if (m.Msg == 0x031D) OnCopy(); base.WndProc(ref m); }
    void OnCopy() {
      if (pause.Checked) return;
      if ((DateTime.Now - lastRead).TotalMilliseconds < 200) return; // Windows can announce one copy twice
      lastRead = DateTime.Now;
      string text;
      try { if (!Clipboard.ContainsText()) return; text = Clipboard.GetText(); }
      catch (ExternalException) { status.ForeColor = Color.Tomato; status.Text = "Windows was busy and I missed that copy. Press Ctrl+C on the item again."; Say("TRY AGAIN", "Windows was busy and I missed that copy. Press Ctrl+C on the item again."); return; }
      if (Waiting && !text.TrimStart().StartsWith("Item Class:")) {
        // Only while waiting for a guide: a Path of Building link or code you copied from its page.
        string t = text.Trim();
        bool useful = BuildSource.DownloadAddress(t) != null;
        if (!useful && t.Length > 200) try { BuildSource.Decode(t); useful = true; } catch (Exception) { }
        if (useful) { StopWaiting(); link.Text = t; LoadLink(); }
        return;
      }
      Judge(text);
    }
    void Pop(Popup p) { if (popup != null && !popup.IsDisposed) popup.Close(); popup = p; popup.Show(); }

    public void Judge(string raw) {
      if (!raw.TrimStart().StartsWith("Item Class:")) return;
      if (current == null) { Busy("I saw that item, but there's no build loaded yet. Paste a build link or open a .build file first."); Say("NO BUILD YET", "Load a build in the tracker first, then copy the item again."); return; }
      string text = Clean(raw);
      if (sync.Checked) { Place(text); return; }
      engine.Run<Obj>(delegate { return engine.CallJson("LH_judge", text); }, Ui<Obj>(delegate(Obj v) {
        string call = J.S(v, "call"), slot = J.S(v, "slot");
        if (call == "WEARING") {
          // Same item, but it may have new runes or quality since it was saved.
          if (Clean(File.Exists(GearFile(slot)) ? File.ReadAllText(GearFile(slot)) : "") != text) { File.WriteAllText(GearFile(slot), text); Rewear(); }
        } else if (Array.IndexOf(new[] { "NOT GEAR", "CAN'T READ", "CAN'T SCORE", "IDENTIFY" }, call) < 0) { Log(v); if (!Loose(v)) AddFind(text, v); }
        Pop(new Popup(v, Choices(v, text)));
      }, false));
    }
    // Runes, gems, tablets and relics aren't worn, so they get an answer and a line in History but no "I equipped this".
    static bool Loose(Obj v) { string k = J.S(v, "kind"); return k != "" && k != "charm"; }
    void Say(string call, string note) { Obj v = new Obj(); v["call"] = call; v["notes"] = new object[] { note }; Pop(new Popup(v, null)); }
    List<KeyValuePair<string, Action>> Choices(Obj v, string text) {
      List<KeyValuePair<string, Action>> c = new List<KeyValuePair<string, Action>>();
      string call = J.S(v, "call");
      if (call == "WEARING" || call == "NOT GEAR" || call == "CAN'T READ" || call == "CAN'T SCORE" || call == "IDENTIFY" || J.S(v, "class") == "Jewels" || J.S(v, "class") == "Waystones" || Loose(v)) return c;
      object[] options = J.A(v, "options");
      if (options.Length > 1) foreach (Obj o in options) { string s = J.S(o, "slot"); c.Add(new KeyValuePair<string, Action>("Equipped, replacing " + J.S(o, "replaces"), delegate { Equip(s, text); })); }
      else { string s = SlotOf(v); if (s != "") c.Add(new KeyValuePair<string, Action>("I equipped this", delegate { Equip(s, text); })); }
      return c;
    }
    string SlotOf(Obj v) {
      if (J.S(v, "slot") != "" || J.S(v, "class") != "Charms") return J.S(v, "slot");
      foreach (string s in new[] { "Charm 1", "Charm 2", "Charm 3" }) if (!File.Exists(GearFile(s))) return s;
      return "Charm 1";
    }

    // ---------------- my gear ----------------
    string BackupDir { get { return Path.Combine(dataDir, "previous gear"); } }
    void Backup() {
      Directory.CreateDirectory(BackupDir);
      foreach (string f in Directory.GetFiles(BackupDir)) File.Delete(f);
      foreach (string f in Directory.GetFiles(gearDir, "*.txt")) File.Copy(f, Path.Combine(BackupDir, Path.GetFileName(f)));
    }
    void Undo() {
      if (!Directory.Exists(BackupDir)) { Done("Nothing to undo."); return; }
      foreach (string f in Directory.GetFiles(gearDir, "*.txt")) File.Delete(f);
      foreach (string f in Directory.GetFiles(BackupDir)) File.Copy(f, Path.Combine(gearDir, Path.GetFileName(f)));
      Rewear();
    }
    void Equip(string slot, string text) {
      Backup();
      if (File.Exists(GearFile(slot))) { string was = Clean(File.ReadAllText(GearFile(slot))); if (was.Contains("Item Level:")) store.Insert(0, new Find { Text = was, Time = DateTime.Now }); }
      store.RemoveAll(delegate(Find f) { return f.Text == text; }); SaveFinds();
      File.WriteAllText(GearFile(slot), text);
      Rewear();
    }
    readonly HashSet<string> synced = new HashSet<string>();
    void SyncChanged() {
      if (sync.Checked) { synced.Clear(); Backup(); Busy("Updating your gear: hover each thing you're WEARING in the game and press Ctrl+C. Rings, flasks and charms too. Untick when done."); }
      else if (synced.Count > 0) { Setting("level", level.Value.ToString(CultureInfo.InvariantCulture)); Rewear(); }
      else Done("Gear update cancelled, nothing changed.");
    }
    string Missing() {
      string[] left = Slots.Where(delegate(string s) { return !synced.Contains(s) && !s.Contains("Swap"); }).Select(Nice).ToArray();
      return left.Length == 0 ? "nothing" : string.Join(", ", left);
    }
    void Place(string text) {
      engine.Run<Obj>(delegate { return engine.CallJson("LH_place", text); }, Ui<Obj>(delegate(Obj p) {
        string[] slots = Array.ConvertAll(J.A(p, "slots"), Convert.ToString);
        Obj v = new Obj(); v["name"] = J.S(p, "name");
        if (slots.Length == 0) { v["call"] = "NOT SAVED"; v["notes"] = new object[] { "That isn't something you wear. Untick Update my gear first if you want a verdict on it." }; Pop(new Popup(v, null)); return; }
        // An item already saved goes back to its own slot; otherwise the first slot not yet updated.
        string slot = J.S(p, "worn");
        if (slot == "") slot = slots.FirstOrDefault(delegate(string s) { return !synced.Contains(s); }) ?? slots[slots.Length - 1];
        // Extra weapons belong to weapon set 2; so does one the game says is not usable right now.
        if (slot.StartsWith("Weapon") && J.S(p, "worn") == "" && (synced.Contains(slot) || text.Contains("You cannot use this item")))
          slot = slots.Select(delegate(string s) { return s + " Swap"; }).FirstOrDefault(delegate(string s) { return !synced.Contains(s); }) ?? slots[0] + " Swap";
        File.WriteAllText(GearFile(slot), text); synced.Add(slot);
        decimal need = (decimal)J.N(p, "level");
        if (need > level.Value && need <= 100) level.Value = need; // you're wearing it, so you're at least this level
        v["call"] = "SAVED"; v["notes"] = new object[] { Nice(slot) + " updated. " + synced.Count + " done so far." };
        Pop(new Popup(v, null));
        // Show it straight away; the plan and finds are redone once, when the box is unticked.
        engine.Run<Obj>(WearAll, Ui<Obj>(delegate(Obj i) {
          ShowInfo(i);
          if (sync.Checked) Busy(synced.Count + " saved: " + string.Join(", ", synced.Select(Nice).ToArray()) + ".\nStill to copy: " + Missing() + ". Untick the box when you're done.");
        }, false));
      }, false));
    }

    // ---------------- finds ----------------
    class Find { public string Text; public DateTime Time; public Obj V; }
    readonly List<Find> store = new List<Find>();
    string FindsFile { get { return Path.Combine(dataDir, "finds.json"); } }
    void LoadFinds() {
      if (!File.Exists(FindsFile)) return;
      try { foreach (Obj o in (object[])Engine.Json.DeserializeObject(File.ReadAllText(FindsFile))) store.Add(new Find { Text = J.S(o, "text"), Time = new DateTime(long.Parse(J.S(o, "time"))) }); }
      catch (Exception e) { Fail(e); }
    }
    void SaveFinds() {
      List<Obj> l = new List<Obj>();
      foreach (Find f in store) { Obj o = new Obj(); o["text"] = f.Text; o["time"] = f.Time.Ticks.ToString(); l.Add(o); }
      File.WriteAllText(FindsFile, Engine.Json.Serialize(l));
    }
    void AddFind(string text, Obj v) {
      store.RemoveAll(delegate(Find f) { return f.Text == text; });
      store.Insert(0, new Find { Text = text, Time = DateTime.Now, V = v });
      while (store.Count > 200) { int i = store.FindLastIndex(delegate(Find f) { return f.V != null && J.S(f.V, "call") == "SKIP"; }); store.RemoveAt(i < 0 ? store.Count - 1 : i); }
      SaveFinds(); ShowFinds();
    }
    // One at a time, so a fresh Ctrl+C never waits behind the whole list.
    void Rescore() { RescoreNext(generation, new Queue<Find>(store)); }
    void RescoreNext(int gen, Queue<Find> q) {
      if (gen != generation) return;
      if (q.Count == 0) { ShowFinds(); return; }
      Find f = q.Dequeue();
      engine.Run<Obj>(delegate { return engine.CallJson("LH_judge", f.Text); }, delegate(Obj v, Exception err) {
        if (IsDisposed || !IsHandleCreated) return;
        BeginInvoke((Action)delegate { if (gen == generation) f.V = v; RescoreNext(gen, q); });
      });
    }
    static int Rank(string call) { int i = Array.IndexOf(new[] { "EQUIP", "SLIGHTLY BETTER", "YOUR CALL", "KEEP", "GOOD TO RUN", "RISKY", "NOT YET" }, call); return i < 0 ? 9 : i; }
    void ShowFinds() {
      finds.BeginUpdate(); finds.Items.Clear();
      foreach (Find f in store.Where(delegate(Find x) { return x.V != null; }).OrderBy(delegate(Find x) { return Rank(J.S(x.V, "call")); }).ThenByDescending(delegate(Find x) { return J.N(x.V, "score"); })) {
        string call = J.S(f.V, "call");
        if (call == "WEARING" || (call == "SKIP" && !showSkips.Checked)) continue;
        bool scored = f.V.ContainsKey("dDps");
        finds.Items.Add(new ListViewItem(new[] { call, J.S(f.V, "name"), J.S(f.V, "slot") == "" ? J.S(f.V, "class").TrimEnd('s') : Nice(J.S(f.V, "slot")), scored ? J.Pct(J.N(f.V, "dDps")) : "", scored ? J.Pct(J.N(f.V, "dEhp")) : "", J.S(f.V, "replaces"), f.Time.ToString("dd MMM HH:mm") })
          { ForeColor = Popup.Colour(call), Tag = f, ToolTipText = string.Join("\n", Array.ConvertAll(J.A(f.V, "notes"), Convert.ToString)) });
      }
      finds.EndUpdate();
    }
    Find Selected() { if (finds.SelectedItems.Count == 0) { Done("Click an item in the list first."); return null; } return (Find)finds.SelectedItems[0].Tag; }
    void EquipSelected() { Find f = Selected(); if (f == null) return; string s = SlotOf(f.V); if (s != "" && J.S(f.V, "class") != "Jewels") Equip(s, f.Text); else Done("That one isn't worn. When you've used it, choose Remove selected."); }
    void RemoveSelected() { Find f = Selected(); if (f == null) return; store.Remove(f); SaveFinds(); ShowFinds(); }

    // ---------------- upgrade plan ----------------
    readonly Dictionary<string, Obj> guide = new Dictionary<string, Obj>(), plans = new Dictionary<string, Obj>();
    void LoadPlan() {
      int gen = generation; plans.Clear();
      engine.Run<object[]>(delegate { return engine.CallList("LH_guide"); }, Ui<object[]>(delegate(object[] rows) {
        if (gen != generation) return;
        guide.Clear(); foreach (Obj g in rows) guide[J.S(g, "slot")] = g;
        string keep = plan.SelectedItems.Count > 0 ? (string)plan.SelectedItems[0].Tag : "";
        plan.Items.Clear();
        plan.Items.Add(new ListViewItem(new[] { "OVERVIEW", "what to upgrade first", "" }) { Tag = "", ForeColor = Color.Gold });
        foreach (string s in Slots) {
          Obj g; bool has = guide.TryGetValue(s, out g);
          if (!has && !File.Exists(GearFile(s))) continue;
          plan.Items.Add(new ListViewItem(new[] { Nice(s), has ? J.S(g, "wear") : "", has ? J.S(g, "guide") : "" }) { Tag = s });
        }
        foreach (ListViewItem i in plan.Items) if ((string)i.Tag == keep) i.Selected = true;
        PlanNext(gen, new Queue<string>(Slots.Where(delegate(string s) { return !s.Contains("Swap") && !s.StartsWith("Flask") && !s.StartsWith("Charm") && File.Exists(GearFile(s)); })));
      }, false));
    }
    void PlanNext(int gen, Queue<string> q) {
      if (gen != generation) return;
      ShowPlan(plan.SelectedItems.Count > 0 ? (string)plan.SelectedItems[0].Tag : "");
      if (q.Count == 0) return;
      string s = q.Dequeue();
      engine.Run<Obj>(delegate { return engine.CallJson("LH_plan", s); }, delegate(Obj p, Exception err) {
        if (IsDisposed || !IsHandleCreated) return;
        BeginInvoke((Action)delegate { if (gen == generation && err == null) plans[s] = p; PlanNext(gen, q); });
      });
    }
    void W(string t, Color c, bool bold) { planText.SelectionStart = planText.TextLength; planText.SelectionColor = c; planText.SelectionFont = new Font("Segoe UI", bold ? 11.5f : 10.5f, bold ? FontStyle.Bold : FontStyle.Regular); planText.AppendText(t + "\n"); }
    static string Gain(Obj r) {
      List<string> l = new List<string>(); double d = J.N(r, "dDps"), e = J.N(r, "dEhp");
      if (Math.Abs(d) >= 0.3) l.Add(J.Pct(d) + " damage"); if (Math.Abs(e) >= 0.3) l.Add(J.Pct(e) + " survival");
      if (Math.Abs(J.N(r, "dMove")) >= 1) l.Add(J.Pct(J.N(r, "dMove")) + " movement speed");
      return l.Count == 0 ? "small extra" : string.Join(", ", l.ToArray());
    }
    static double Score(Obj r) { return J.N(r, "score"); }

    void ShowPlan(string slot) {
      planText.Clear();
      if (slot == "") { Overview(); return; }
      Obj g, p; guide.TryGetValue(slot, out g); plans.TryGetValue(slot, out p);
      W(Nice(slot).ToUpperInvariant(), Color.White, true);
      if (g != null) {
        W("You wear: " + J.S(g, "wear"), Color.Gainsboro, false);
        W("\nTHE GUIDE'S VERSION: " + J.S(g, "guide") + (J.N(g, "from") > (double)level.Value ? "   (meant for level " + J.S(g, "from") + "+)" : ""), Color.Gold, true);
        if (g.ContainsKey("dDps")) W("Putting it on would change: " + Gain(g), Color.Gainsboro, false);
        foreach (Obj s in J.A(g, "stats")) {
          object have; s.TryGetValue("have", out have); bool got = have != null && !(have is bool);
          bool enough = got && s.ContainsKey("goal") && J.N(s, "have") >= J.N(s, "goal");
          W((enough ? "   have it:   " : got ? "   part way (" + J.S(s, "have") + "):   " : "   missing:   ") + J.S(s, "want"), enough ? Color.LimeGreen : got ? Color.Khaki : Color.Silver, false);
        }
        if (J.S(g, "unique") == "True") W("   This is a unique item. If you never find it, use the list below.", Color.Silver, false);
      }
      if (slot.StartsWith("Flask") || slot.StartsWith("Charm")) { W("\nCopy any flask or charm with Ctrl+C to compare it.", Color.Gainsboro, false); return; }
      if (slot.Contains("Swap")) return;
      if (p == null) { W("\nWorking out what you can find...", Color.Gold, false); return; }
      W("\nWHAT TO LOOK FOR AT YOUR LEVEL", Color.Gold, true);
      W("Measured on your character: what each stat adds to what you wear now.", Color.Silver, false);
      foreach (Obj r in J.A(p, "stats")) W("   " + Gain(r) + ":   " + J.S(r, "line"), J.N(r, "dDps") >= 0.3 ? Color.LimeGreen : Color.LightSkyBlue, false);
      if (J.N(p, "maxSockets") > 0) {
        W("\nBEST RUNES FOR THIS SLOT", Color.Gold, true);
        string now = string.Join("; ", Array.ConvertAll(J.A(p, "runesNow"), Convert.ToString));
        W("In it now: " + (now == "" ? "nothing" : now) + ".   Sockets seen: " + (J.N(p, "sockets") > 0 ? J.S(p, "sockets") : "none on your saved copy"), Color.Silver, false);
        foreach (Obj r in J.A(p, "runes")) W("   " + Gain(r) + ":   " + J.S(r, "name") + "  (" + J.S(r, "line") + ")", J.N(r, "dDps") >= 0.3 ? Color.LimeGreen : Color.LightSkyBlue, false);
        W("Gains are for one rune in an empty socket.", Color.Silver, false);
      }
      planText.SelectionStart = 0; planText.ScrollToCaret();
    }
    void Overview() {
      W("WHAT TO UPGRADE FIRST", Color.White, true);
      W("The single best stat you could realistically find for each slot at your level, biggest gain first.\n", Color.Silver, false);
      List<KeyValuePair<string, Obj>> best = new List<KeyValuePair<string, Obj>>(), runes = new List<KeyValuePair<string, Obj>>();
      foreach (KeyValuePair<string, Obj> p in plans) {
        object[] s = J.A(p.Value, "stats"), r = J.A(p.Value, "runes");
        if (s.Length > 0) best.Add(new KeyValuePair<string, Obj>(p.Key, (Obj)s[0]));
        if (r.Length > 0) runes.Add(new KeyValuePair<string, Obj>(p.Key, (Obj)r[0]));
      }
      if (best.Count == 0) { W("Working it out...", Color.Gold, false); return; }
      int n = 1;
      foreach (KeyValuePair<string, Obj> b in best.OrderByDescending(delegate(KeyValuePair<string, Obj> x) { return Score(x.Value); }))
        W(n++ + ".  " + Nice(b.Key) + ":  " + Gain(b.Value) + "  from  " + J.S(b.Value, "line"), J.N(b.Value, "dDps") >= 0.3 ? Color.LimeGreen : Color.LightSkyBlue, false);
      W("\nBEST RUNE PER SLOT", Color.White, true);
      foreach (KeyValuePair<string, Obj> b in runes.OrderByDescending(delegate(KeyValuePair<string, Obj> x) { return Score(x.Value); }))
        W("   " + Nice(b.Key) + ":  " + J.S(b.Value, "name") + "  (" + Gain(b.Value) + ")", J.N(b.Value, "dDps") >= 0.3 ? Color.LimeGreen : Color.LightSkyBlue, false);
      W("\nGreen raises damage, blue keeps you alive.", Color.Silver, false);
      planText.SelectionStart = 0; planText.ScrollToCaret();
    }

    // ---------------- history ----------------
    string LogFile { get { return Path.Combine(dataDir, "loot-log.tsv"); } }
    static string Cell(string s) { return s.Replace("\t", " ").Replace("\n", " "); }
    string lastLogged = "";
    void Log(Obj v) {
      bool scored = v.ContainsKey("dDps");
      string[] row = { DateTime.Now.ToString("dd MMM HH:mm"), J.S(v, "call"), Cell(J.S(v, "name")), scored ? J.Pct(J.N(v, "dDps")) : "", scored ? J.Pct(J.N(v, "dEhp")) : "", Cell(J.S(v, "replaces")), Cell(currentName) };
      string key = string.Join("|", row.Skip(1).ToArray());
      if (key == lastLogged) return; // the same item copied twice in a row
      lastLogged = key;
      File.AppendAllText(LogFile, string.Join("\t", row) + Environment.NewLine);
      AddRow(row);
    }
    void AddRow(string[] row) { history.Items.Insert(0, new ListViewItem(row) { ForeColor = Popup.Colour(row[1]) }); }
    void LoadHistory() {
      if (!File.Exists(LogFile)) return;
      string[] all = File.ReadAllLines(LogFile);
      for (int i = Math.Max(0, all.Length - 500); i < all.Length; i++) { string[] r = all[i].Split('\t'); if (r.Length == 7) AddRow(r); }
    }
    protected override void OnFormClosed(FormClosedEventArgs e) { StopWaiting(); RemoveClipboardFormatListener(Handle); base.OnFormClosed(e); }
  }

  // Sits on top of the game without taking keyboard focus from it.
  public class Popup : Form {
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams { get { CreateParams p = base.CreateParams; p.ExStyle |= 0x08000000 | 0x00000008 | 0x00000080; return p; } }
    public static Color Colour(string call) {
      switch (call) {
        case "EQUIP": case "GOOD TO RUN": case "SOCKET IT": case "SWAP IN": case "USE IT": return Color.LimeGreen; case "SLIGHTLY BETTER": return Color.YellowGreen; case "SKIP": case "NOT YET": return Color.Tomato;
        case "WEARING": case "SAVED": case "IN USE": return Color.DeepSkyBlue; case "KEEP": return Color.Orchid; case "NOT GEAR": return Color.Silver;
      }
      return Color.Gold;
    }
    public Popup(Obj v, List<KeyValuePair<string, Action>> choices) {
      FormBorderStyle = FormBorderStyle.None; StartPosition = FormStartPosition.Manual; Location = new Point(40, 160);
      TopMost = true; ShowInTaskbar = false; BackColor = Color.FromArgb(22, 22, 26); Padding = new Padding(16);
      AutoSize = true; AutoSizeMode = AutoSizeMode.GrowAndShrink;
      FlowLayoutPanel box = new FlowLayoutPanel { FlowDirection = FlowDirection.TopDown, WrapContents = false, AutoSize = true, Location = new Point(16, 16) };
      string call = J.S(v, "call");
      box.Controls.Add(Line(call, 26, Colour(call), true));
      box.Controls.Add(Line(J.S(v, "name"), 13, Color.White, true));
      if (v.ContainsKey("dDps")) {
        Obj a = J.O(v, "base"), b = J.O(v, "now");
        double d = J.N(v, "dDps"), e = J.N(v, "dEhp");
        box.Controls.Add(Line(string.Format("Damage  {0}   ({1:N0} to {2:N0} {3})", J.Pct(d), J.N(a, "dps"), J.N(b, "dps"), J.S(v, "perHit") == "True" ? "per hit" : "DPS"), 13, Good(d), true));
        box.Controls.Add(Line("Survival  " + J.Pct(e), 13, Good(e), true));
      }
      if (J.S(v, "replaces") != "") box.Controls.Add(Line("Compared with: " + J.S(v, "replaces"), 11, Color.Gainsboro, false));
      if (J.A(v, "good").Length > 0) box.Controls.Add(Line((J.S(v, "class") == "Waystones" ? "Reward:  " : J.S(v, "kind") == "tablet" || J.S(v, "kind") == "relic" ? "Adds:  " : "Gain:  ") + Join(v, "good"), 11, Color.LightGreen, false));
      if (J.A(v, "bad").Length > 0) box.Controls.Add(Line((J.S(v, "class") == "Waystones" ? "Danger:  " : "Lose:  ") + Join(v, "bad"), 11, Color.LightSalmon, false));
      if (v.ContainsKey("rDps")) box.Controls.Add(Line("With your current runes in it: damage " + J.Pct(J.N(v, "rDps")) + ", survival " + J.Pct(J.N(v, "rEhp")), 11, Color.Orchid, false));
      foreach (object n in J.A(v, "notes")) box.Controls.Add(Line(n.ToString(), 11, Color.Gainsboro, false));
      if (J.A(v, "unread").Length > 0) box.Controls.Add(Line("Not counted: " + Join(v, "unread"), 10, Color.Gold, false));
      FlowLayoutPanel buttons = new FlowLayoutPanel { AutoSize = true, WrapContents = false, Margin = new Padding(0, 10, 0, 0), FlowDirection = choices != null && choices.Count > 1 ? FlowDirection.TopDown : FlowDirection.LeftToRight };
      if (choices != null) foreach (KeyValuePair<string, Action> c in choices) { Action act = c.Value; buttons.Controls.Add(Btn(c.Key, delegate { Close(); act(); })); }
      buttons.Controls.Add(Btn("Close", delegate { Close(); }));
      box.Controls.Add(buttons); Controls.Add(box);
      int lines = J.A(v, "notes").Length;
      bool brief = call == "NOT GEAR" || call == "SAVED" || call == "WEARING";
      Timer hide = new Timer { Interval = !brief ? 15000 : lines > 1 ? 8000 : 4000 };
      hide.Tick += delegate { Close(); };
      FormClosed += delegate { hide.Stop(); hide.Dispose(); };
      hide.Start();
    }
    static string Join(Obj v, string k) { return string.Join(", ", Array.ConvertAll(J.A(v, k), Convert.ToString)); }
    static Color Good(double d) { return d >= 0.5 ? Color.LimeGreen : d <= -0.5 ? Color.Tomato : Color.Gainsboro; }
    static Label Line(string t, float size, Color c, bool bold) {
      return new Label { Text = t, AutoSize = true, MaximumSize = new Size(560, 0), UseMnemonic = false, ForeColor = c, Font = new Font("Segoe UI", size, bold ? FontStyle.Bold : FontStyle.Regular) };
    }
    static Button Btn(string t, EventHandler click) {
      Button b = new Button { Text = t, AutoSize = true, FlatStyle = FlatStyle.Flat, ForeColor = Color.White, UseMnemonic = false, Font = new Font("Segoe UI", 10) };
      b.Click += click; return b;
    }
  }

  public static class App {
    public static void Run(string home) {
      bool first;
      // Same name as the earlier Loot Helper, so the two never run together.
      using (System.Threading.Mutex one = new System.Threading.Mutex(true, "PoE2LootHelper", out first)) {
        if (!first) { MessageBox.Show("The tracker (or the older Loot Helper) is already running. Close that one first."); return; }
        Application.EnableVisualStyles();
        Application.Run(new MainForm(home));
      }
    }
  }
}
