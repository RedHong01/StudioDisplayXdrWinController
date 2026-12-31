// The program that people download. It carries all files of the controller as a ZIP archive, unpacks them into a temporary
// folder, runs StudioDisplaySetup.ps1 there, and deletes the folder afterwards. Built without the archive, it is Uninstall.exe:
// it copies the installed files into a temporary folder first, because the installed ones are deleted while it works.
// Build-Setup.ps1 compiles it with the C# compiler of Windows, which only knows C# 5.
using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

static class StudioDisplaySetup {
    [DllImport("user32.dll")] static extern bool AllowSetForegroundWindow(int process);
    [DllImport("kernel32.dll")] static extern bool SetDefaultDllDirectories(int flags);
    [DllImport("user32.dll")] static extern bool SystemParametersInfo(int action, int parameter, out bool value, int change);


    const string Script = "StudioDisplaySetup.ps1";

    // All other words are in StudioDisplaySetup.strings.json. These are needed before anything is unpacked, or when that fails.
    static string[] Words() {
        string name = System.Globalization.CultureInfo.CurrentUICulture.Name;
        if (name.StartsWith("zh")) {
            if (name.Contains("Hant") || name.EndsWith("TW") || name.EndsWith("HK") || name.EndsWith("MO"))
                return new string[] { "正在開啟…", "安裝程式打不開。", "Windows PowerShell 無法執行（代碼 {0}）。公司或學校的電腦有時不允許它執行指令碼。" };
            return new string[] { "正在打开…", "安装程序打不开。", "Windows PowerShell 不能运行（代码 {0}）。公司或学校的电脑有时不允许它运行脚本。" };
        }
        if (name.StartsWith("ja")) return new string[] { "開いています…", "インストーラーを開けません。", "Windows PowerShell を実行できません（コード {0}）。会社や学校のパソコンでは、スクリプトの実行が禁止されていることがあります。" };
        if (name.StartsWith("ko")) return new string[] { "여는 중…", "설치 프로그램을 열 수 없습니다.", "Windows PowerShell을 실행할 수 없습니다(코드 {0}). 회사나 학교 컴퓨터에서는 스크립트 실행이 막혀 있을 수 있습니다." };
        if (name.StartsWith("de")) return new string[] { "Wird geöffnet …", "Das Installationsprogramm lässt sich nicht öffnen.", "Windows PowerShell läuft nicht (Code {0}). Auf Computern von Firmen und Schulen sind Skripte manchmal gesperrt." };
        if (name.StartsWith("es")) return new string[] { "Abriendo…", "No se puede abrir el instalador.", "Windows PowerShell no se ejecuta (código {0}). Algunas empresas y escuelas no permiten ejecutar scripts." };
        if (name.StartsWith("fr")) return new string[] { "Ouverture…", "Impossible d’ouvrir le programme d’installation.", "Windows PowerShell ne s’exécute pas (code {0}). Certaines entreprises et écoles n’autorisent pas les scripts." };
        return new string[] { "Opening…", "The installer cannot be opened.", "Windows PowerShell does not run (code {0}). Some companies and schools do not let it run scripts." };
    }

    [STAThread]
    static int Main(string[] arguments) {

        SetDefaultDllDirectories(0x800); // Only the libraries of Windows, none that lie beside the download.
        Application.EnableVisualStyles();
        bool first;
        Mutex open;
        using (Mutex one = new Mutex(true, "StudioDisplaySetup", out first)) {
            // The user has clicked twice, or a window of this program is open: that of Uninstall.exe goes on without its program.
            if (!first || Mutex.TryOpenExisting("StudioDisplaySetupWindow", out open)) return 0;
            string folder = Path.Combine(Path.GetTempPath(), "StudioDisplaySetup-" + Guid.NewGuid().ToString("N"));
            Form note = null;
            try {
                bool removes = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip") == null;
                note = ShowNote();
                Directory.CreateDirectory(folder);
                if (removes) Copy(AppDomain.CurrentDomain.BaseDirectory, folder); else Unpack(folder);
                using (Process window = Run(folder, removes, arguments)) {
                    if (removes) { Leave(note, window, folder); return 0; }
                    AllowSetForegroundWindow(window.Id);
                    Wait(note, window);
                    window.WaitForExit();
                    return window.ExitCode;
                }
            }
            catch (Exception problem) {
                if (note != null) note.Close();
                MessageBox.Show(Words()[1] + "\r\n\r\n" + problem.Message, "Studio Display", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                return 1;
            }
            finally { Delete(folder); }
        }
    }

    // PowerShell needs a second or two before the window is there. Until then a small note shows that the click has counted.
    static Form ShowNote() {
        Form form = new Form();
        form.FormBorderStyle = FormBorderStyle.None;
        form.StartPosition = FormStartPosition.CenterScreen;
        form.BackColor = Color.FromArgb(0, 17, 34);
        form.ForeColor = Color.FromArgb(248, 247, 245);
        form.ShowInTaskbar = false;

        form.Text = "Studio Display";
        Label label = new Label();
        label.Text = Words()[0];
        label.Font = new Font(SystemFonts.MessageBoxFont.FontFamily, 11);
        label.AutoSize = true;
        label.Location = new Point(28, 18);
        form.Controls.Add(label);
        form.ClientSize = new Size(label.PreferredWidth + 56, label.PreferredHeight + 36);
        form.Opacity = 0;
        form.Show();
        Fade(form, true);
        return form;
    }

    // Like every window of the controller it can be seen coming and going, unless Windows is set to show no animations.
    static void Fade(Form form, bool comes) {
        bool moves;
        const int animations = 0x1042; // SPI_GETCLIENTAREAANIMATION
        if (!SystemParametersInfo(animations, 0, out moves, 0) || moves) {
            for (int step = 1; step < 10; step++) { form.Opacity = (comes ? step : 10 - step) / 10.0; form.Refresh(); Thread.Sleep(15); }
        }
        form.Opacity = comes ? 1 : 0;
        form.Refresh();
    }

    static void Unpack(string folder) {
        using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
        using (ZipArchive archive = new ZipArchive(stream, ZipArchiveMode.Read)) archive.ExtractToDirectory(folder);
    }

    static void Copy(string from, string to) {
        foreach (string file in Directory.GetFiles(from)) {
            string kind = Path.GetExtension(file).ToLowerInvariant();
            if (kind == ".ps1" || kind == ".xaml" || kind == ".json" || kind == ".ico") File.Copy(file, Path.Combine(to, Path.GetFileName(file)), true);
        }
        if (!Directory.Exists(Path.Combine(from, "fonts"))) return;
        Directory.CreateDirectory(Path.Combine(to, "fonts"));
        foreach (string file in Directory.GetFiles(Path.Combine(from, "fonts"))) File.Copy(file, Path.Combine(to, "fonts", Path.GetFileName(file)), true);
    }

    static Process Run(string folder, bool removes, string[] arguments) {
        string shell = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe");
        // A 32-bit program would see another PowerShell here, but this one is built for any processor and runs as 64 bit.
        ProcessStartInfo start = new ProcessStartInfo(shell, "-NoProfile -Sta -ExecutionPolicy Bypass -File \"" + Path.Combine(folder, Script) + "\"" + (removes ? " -Remove" : "") +
            (arguments.Length > 0 ? " " + string.Join(" ", Array.ConvertAll<string, string>(arguments, delegate(string one) { return one.StartsWith("-") ? one : "\"" + one.Replace("\"", "") + "\""; })) : ""));
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        start.WorkingDirectory = Path.GetTempPath();
        return Process.Start(start);
    }

    // The note goes as soon as the window is there, which the script says with a small file.
    static void Wait(Form note, Process window) {
        string sign = Path.Combine(Path.GetTempPath(), "StudioDisplaySetup-" + window.Id + ".open");
        Stopwatch passed = Stopwatch.StartNew();
        while (passed.Elapsed.TotalSeconds < 30 && !File.Exists(sign)) {
            // Some companies do not let PowerShell run scripts. It ends at once then, and nobody would see why.
            if (window.HasExited) throw new ApplicationException(string.Format(Words()[2], window.ExitCode));
            Application.DoEvents();
            Thread.Sleep(30);
        }
        Fade(note, false);
        note.Close();
    }

    // Uninstall.exe lies in the folder that is to be deleted, so it must not wait. The script deletes what it leaves.
    static void Leave(Form note, Process window, string folder) {
        AllowSetForegroundWindow(window.Id);
        Wait(note, window);
        kept = folder;
    }
    static string kept;

    static void Delete(string folder) {
        if (folder == kept) return;
        for (int i = 0; i < 20 && Directory.Exists(folder); i++) { try { Directory.Delete(folder, true); } catch (Exception) { Thread.Sleep(250); } }
    }
}
