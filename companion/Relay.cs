using System;
using System.IO;
using System.Diagnostics;
using System.Text.RegularExpressions;
using System.Threading;

sealed class Relay : IDisposable {
    readonly string folder = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AzerothRadio");
    readonly ManualResetEvent ready = new ManualResetEvent(false);
    Process tunnel;
    volatile bool stopped;
    public volatile string Address;
    public bool Online { get { return tunnel != null && !tunnel.HasExited; } }

    ProcessStartInfo Command(string command, string args) {
        string exe = Path.Combine(Environment.SystemDirectory, "OpenSSH", command + ".exe");
        if (!File.Exists(exe)) throw new Exception("Install Windows OpenSSH Client first.");
        return new ProcessStartInfo(exe, args) {
            WorkingDirectory = folder, UseShellExecute = false, CreateNoWindow = true,
            RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true
        };
    }

    public void Open(int port) {
        Directory.CreateDirectory(folder);
        if (!File.Exists(Path.Combine(folder, "relaykey"))) {
            using (var key = Process.Start(Command("ssh-keygen", "-q -t ed25519 -N \"\" -C AzerothRadio -f relaykey"))) {
                key.StandardInput.Close();
                if (!key.WaitForExit(8000)) { key.Kill(); throw new Exception("Relay setup timed out."); }
                if (key.ExitCode != 0) throw new Exception("Could not create radio key.");
            }
        }
        lock (this) {
            if (stopped) return;
            tunnel = new Process();
            tunnel.StartInfo = Command("ssh","-F none -T -p 443 -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=pinggy_hosts -o IdentityAgent=none -o IdentitiesOnly=yes -i relaykey -o ConnectTimeout=10 -o ExitOnForwardFailure=yes -o ServerAliveInterval=20 -R0:127.0.0.1:" + port + " tcp@free.pinggy.io");
            tunnel.OutputDataReceived += Read;
            tunnel.ErrorDataReceived += Read;
            tunnel.EnableRaisingEvents = true;
            tunnel.Exited += delegate { ready.Set(); };
            tunnel.Start();
            tunnel.BeginOutputReadLine();
            tunnel.BeginErrorReadLine();
        }
        if (!ready.WaitOne(20000) || Address == null || !Online)
            throw new Exception("Pinggy connection failed. Check internet and retry Host.");
    }

    void Read(object sender, DataReceivedEventArgs line) {
        if (line.Data == null) return;
        var match = Regex.Match(line.Data, @"tcp://([a-z0-9-]+\.run\.pinggy-free\.link:[0-9]{1,5})\b");
        if (match.Success) {
            Address = match.Groups[1].Value;
            ready.Set();
        }
    }

    public void Dispose() {
        lock (this) {
            stopped = true;
            ready.Set();
            try { if (Online) tunnel.Kill(); } catch (InvalidOperationException) {}
        }
    }
}
