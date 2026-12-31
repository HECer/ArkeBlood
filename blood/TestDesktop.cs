using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

// Keep the test driver and app on the same private desktop. Never switch to it.
public static class ArkeTestDesktop {
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern uint GetLongPathName(string path, StringBuilder value, uint capacity);
    public static string ProfilePath(string path) {
        var full = new StringBuilder(32768);
        uint count = GetLongPathName(path, full, (uint)full.Capacity);
        if (count == 0 || count >= full.Capacity) throw new IOException("Invalid test profile");
        return full.ToString();
    }
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct Startup {
        public int size;
        public string reserved, desktop, title;
        public int x, y, width, height, cols, rows, fill, flags;
        public short show, reservedSize;
        public IntPtr reservedBytes, input, output, error;
    }
    [StructLayout(LayoutKind.Sequential)]
    struct Info { public IntPtr process, thread; public int pid, tid; }

    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern IntPtr CreateDesktop(string name, IntPtr device, IntPtr mode, int flags, uint access, IntPtr security);
    [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr desktop);
    [DllImport("kernel32.dll")] static extern int GetCurrentThreadId();
    [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(int tid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool GetUserObjectInformation(IntPtr handle, int index, StringBuilder value, int size, out int used);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcess(string app, StringBuilder command, IntPtr ps, IntPtr ts, bool inherit,
        uint flags, IntPtr environment, string directory, ref Startup startup, out Info info);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
    delegate bool WindowVisitor(IntPtr window, IntPtr context);
    [DllImport("user32.dll")] static extern bool EnumWindows(WindowVisitor visitor, IntPtr context);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out int pid);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int GetWindowText(IntPtr window, StringBuilder title, int capacity);
    [DllImport("user32.dll")] static extern bool PostMessageW(IntPtr window, uint message, IntPtr w, IntPtr l);

    public static string Caption(int pid, IntPtr window) {
        GetWindowThreadProcessId(window, out int owner);
        if (owner != pid) return "";
        // A Windows component can occupy 255 UTF-16 units before
        // the search prefix and application suffix are added.
        var title = new StringBuilder(512);
        GetWindowText(window, title, title.Capacity);
        return title.ToString();
    }

    public static IntPtr BrowserWindow(int pid) {
        var found = IntPtr.Zero;
        EnumWindows((window, _) => {
            var text = Caption(pid, window);
            if (text != "Arke" && !text.EndsWith(" - Arke", StringComparison.Ordinal)) return true;
            found = window;
            return false;
        }, IntPtr.Zero);
        return found;
    }

    public static bool CloseBrowser(int pid, IntPtr window) {
        return window != IntPtr.Zero && window == BrowserWindow(pid) &&
            PostMessageW(window, 0x0010, IntPtr.Zero, IntPtr.Zero);
    }

    public static bool OnDesktop(string name) {
        var current = new StringBuilder(256);
        return name.StartsWith("ArkeTest-") &&
            GetUserObjectInformation(GetThreadDesktop(GetCurrentThreadId()), 2, current, 512, out _) &&
            current.ToString() == name;
    }

    public static Process Launch(string name, string exe, string args, string diagnosticPath = null) {
        if (!name.StartsWith("ArkeTest-") || !Guid.TryParseExact(name.Substring(9), "N", out _))
            throw new ArgumentException("Expected a private desktop name");
        var startup = new Startup {size = Marshal.SizeOf<Startup>(), desktop = name};
        using var log = diagnosticPath == null ? null : new FileStream(
            diagnosticPath, FileMode.Append, FileAccess.Write, FileShare.ReadWrite | FileShare.Inheritable);
        using var input = diagnosticPath == null ? null : new FileStream(
            diagnosticPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Inheritable);
        if (log != null) {
            startup.flags = 0x100; // STARTF_USESTDHANDLES
            startup.input = input.SafeFileHandle.DangerousGetHandle();
            startup.output = startup.error = log.SafeFileHandle.DangerousGetHandle();
        }
        var cmd = new StringBuilder("\"" + exe + "\" " + args);
        if (!CreateProcess(exe, cmd, IntPtr.Zero, IntPtr.Zero, log != null, 0x08000000,
                           IntPtr.Zero, null, ref startup, out Info info))
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        try {
            var process = Process.GetProcessById(info.pid);
            _ = process.Handle;
            return process;
        } finally {
            CloseHandle(info.thread);
            CloseHandle(info.process);
        }
    }

    public static int Run(string shell, string args, int timeoutMs = 300000) {
        var name = "ArkeTest-" + Guid.NewGuid().ToString("N");
        var desktop = CreateDesktop(name, IntPtr.Zero, IntPtr.Zero, 0, 0x01ff, IntPtr.Zero);
        if (desktop == IntPtr.Zero)
            throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
        try {
            using var driver = Launch(name, shell, args + " -IsolatedDesktop " + name);
            if (!driver.WaitForExit(timeoutMs)) {
                driver.Kill(true);
                driver.WaitForExit(15000);
                throw new TimeoutException("Desktop test exceeded its time limit");
            }
            return driver.ExitCode;
        } finally { CloseDesktop(desktop); }
    }
}
