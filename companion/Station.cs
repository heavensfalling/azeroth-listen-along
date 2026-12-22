using System;
using System.IO;
using System.Text;
using System.Net;
using System.Net.Sockets;
using System.Diagnostics;
using System.Threading;
using System.Collections.Generic;
using System.Windows.Forms;

class Station : Form {
    readonly Label status = new Label { Dock=DockStyle.Fill, Padding=new Padding(14) };
    readonly Button stop = new Button { Dock=DockStyle.Bottom, Text="Stop", Height=34, Enabled=false };
    readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer {Interval=500};
    string folder, request, blocked, published;
    readonly DateTime launched = DateTime.UtcNow;
    Process gameProcess;
    string[] access = new string[0];
    DateTime heartbeat, retry;
    StreamServer server;
    Relay relay;
    bool opening;

    Station() {
        Text="Azeroth Listen Along";
        ClientSize=new System.Drawing.Size(330,145);
        Controls.Add(status);
        Controls.Add(stop);
        stop.Click += delegate { EndStation("Stopped. Click Host in WoW to start again."); };
        FormClosed += delegate { timer.Stop(); EndStation("Closed"); };
        timer.Tick += delegate {
            try { TickStation(); }
            catch(Exception ex) { EndStation(ex.Message); }
        };
        status.Text="Start OctoWoW, then click Host in the addon.";
        timer.Start();
    }

    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    static extern IntPtr OpenProcess(int access, bool inherit, int id);
    [System.Runtime.InteropServices.DllImport("kernel32.dll",CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
    static extern bool QueryFullProcessImageName(IntPtr process, int flags, StringBuilder path, ref int length);
    [System.Runtime.InteropServices.DllImport("kernel32.dll")]
    static extern bool CloseHandle(IntPtr handle);

    static string GameFolder(int id) {
        IntPtr handle=OpenProcess(0x1000,false,id);
        if(handle!=IntPtr.Zero) {
            try {
                int length=32768;
                var path=new StringBuilder(length);
                if(QueryFullProcessImageName(handle,0,path,ref length))
                    return Path.GetDirectoryName(path.ToString());
            } finally { CloseHandle(handle); }
        }
        return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory),"OctoWow");
    }

    void TickStation() {
        if(folder==null) {
            foreach(var game in Process.GetProcessesByName("WoW")) {
                string root=GameFolder(game.Id);
                if(!File.Exists(Path.Combine(root,"Interface","AddOns","AzerothListenAlong","Radio.lua"))) continue;
                gameProcess=game;
                folder=Path.Combine(root,"Imports");
                Directory.CreateDirectory(folder);
                if ((File.GetAttributes(folder) & FileAttributes.ReparsePoint) != 0) { folder=null; return; }
                status.Text="OctoWoW detected. Click Host in the addon.";
                break;
            }
            if(folder==null)return;
        }
        if (gameProcess == null || gameProcess.HasExited) {
            EndStation("Game closed.");
            folder = null;
            return;
        }
        string file = Path.Combine(folder, "ALA4Request.txt");
        string command = "";
        DateTime written = DateTime.MinValue;
        try {
            var info = new FileInfo(file);
            if (info.Exists && info.Length <= 512 && (info.Attributes & FileAttributes.ReparsePoint) == 0) {
                written = info.LastWriteTimeUtc;
                if (written > launched && written <= DateTime.UtcNow &&
                    (DateTime.UtcNow-written).TotalSeconds <= 12)
                    command = File.ReadAllText(file).Trim();
            }
        } catch (IOException) {
            // A concurrent write must not defer the watchdog.
        }
        if (command == "stop" && server != null) { EndStation("Stopped."); return; }
        if (System.Text.RegularExpressions.Regex.IsMatch(command, @"^[0-9]{6,32}( [0-9]{1,10}){0,16}$")) {
            string[] parts = command.Split(' ');
            string id = parts[0];
            if (id != blocked && written > heartbeat) {
                if (request != id) {
                    EndStation("Connecting...");
                    request = id;
                    server = new StreamServer();
                    server.Start();
                    stop.Enabled = true;
                    retry = DateTime.MinValue;
                }
                heartbeat = written;
                access = new string[parts.Length - 1];
                Array.Copy(parts, 1, access, 0, access.Length);
            }
        }
        if(server==null)return;
        if((DateTime.UtcNow-heartbeat).TotalSeconds>12) {EndStation("Game disconnected.");return;}
        if(server.Error!=null) {EndStation(server.Error);return;}
        if(opening)return;
        if(relay!=null && relay.Online) {
            Publish(server.UpdateAccess(relay.Address,access));
            status.Text="Live via Pinggy. Relay reconnects automatically.\r\n"+server.Info;
            return;
        }
        if(DateTime.UtcNow<retry)return;
        Publish(server.UpdateAccess(null,new string[0]));
        if(relay!=null)relay.Dispose();
        Relay current=relay=new Relay();
        int port=server.Port;
        opening=true;
        status.Text="Connecting to Pinggy...";
        ThreadPool.QueueUserWorkItem(delegate(object state) {
            string error=null;
            try { current.Open(port); } catch(Exception ex){ error=ex.Message; }
            try {
                BeginInvoke(new Action(delegate {
                    if(current!=relay)return;
                    opening=false;
                    if(error!=null) {
                        current.Dispose();
                        relay=null;
                        status.Text=error+" Retrying in 10 seconds.";
                        retry=DateTime.UtcNow.AddSeconds(10);
                    }
                }));
            } catch(InvalidOperationException){current.Dispose();}
        });
    }

    void Publish(string value) {
        if(request==null || value==published)return;
        try {
            string file = Path.Combine(folder, "ALA4Station.txt");
            if (File.Exists(file) && (File.GetAttributes(file) & FileAttributes.ReparsePoint) != 0)
                throw new UnauthorizedAccessException("Unsafe status file.");
            File.WriteAllText(file,request+" "+value,Encoding.ASCII);
            published=value;
        } catch(IOException) {}
    }
    void EndStation(string message) {
        if(request!=null) {
            blocked=request;
            try { Publish("stopped"); } catch(UnauthorizedAccessException) {}
        }
        try { if(server!=null)server.Close(); }
        finally { if(relay!=null)relay.Dispose(); }
        server=null;
        relay=null;
        opening=false;
        request=published=null;
        stop.Enabled=false;
        status.Text=message;
    }
    [STAThread] static void Main(){
        Application.EnableVisualStyles();
        Application.Run(new Station());
    }
}

class StreamServer {
    readonly Queue<byte[]> history=new Queue<byte[]>();

    readonly TcpListener listener;
    readonly List<TcpClient> clients = new List<TcpClient>();
    readonly Semaphore slots = new Semaphore(24,24);
    volatile bool closed;
    public volatile string Info = "";
    public volatile string Error;

    sealed class Ticket {
        public readonly string Token;
        public readonly DateTime Deadline = DateTime.UtcNow.AddSeconds(25);
        public TcpClient Owner;
        public bool Used;
        public Ticket() {
            byte[] data = new byte[16];
            using (var rng = System.Security.Cryptography.RandomNumberGenerator.Create())
                rng.GetBytes(data);
            Token = BitConverter.ToString(data).Replace("-", "").ToLowerInvariant();
        }
    }

    readonly Dictionary<string, Ticket> tickets = new Dictionary<string, Ticket>();
    string relayAddress;

    // IDs are generated by the host addon and never come from the network.
    public string UpdateAccess(string address, string[] ids) {
        lock (clients) {
            var wanted = new HashSet<string>(ids);
            foreach (string id in new List<string>(tickets.Keys)) {
                if (relayAddress == address && wanted.Contains(id)) continue;
                Ticket old = tickets[id];
                if (old.Owner != null) {
                    if (clients.Remove(old.Owner)) slots.Release();
                    old.Owner.Close();
                }
                tickets.Remove(id);
            }
            relayAddress = address;
            if (address == null || closed) return "waiting";
            var result = new StringBuilder(address);
            foreach (string id in wanted) {
                Ticket ticket;
                if (!tickets.TryGetValue(id, out ticket)) {
                    ticket = new Ticket();
                    tickets.Add(id, ticket);
                }
                result.Append(" ").Append(id).Append("=").Append(ticket.Token);
            }
            return result.ToString();
        }
    }

    bool Claim(string token, TcpClient client) {
        lock (clients) {
            if (closed || token.Length != 32) return false;
            foreach (Ticket ticket in tickets.Values) {
                if (ticket.Used || DateTime.UtcNow >= ticket.Deadline || ticket.Token != token) continue;
                ticket.Used = true;
                ticket.Owner = client;
                return true;
            }
            return false;
        }
    }

    public StreamServer() {
        listener = new TcpListener(IPAddress.Loopback,0);
    }
    public int Port {get{return ((IPEndPoint)listener.LocalEndpoint).Port;}}
    public void Start() {
        listener.Start(16);
        new Thread(Accept) { IsBackground = true }.Start();
        new Thread(Broadcast) { IsBackground = true }.Start();
    }
    public void Close() {
        closed = true;
        listener.Stop();
        lock (clients) {
            foreach (var client in clients) client.Close();
            clients.Clear();
            history.Clear();
            tickets.Clear();
        }
    }
    void Accept() {
        try {
            while (!closed) {
                var socket = listener.AcceptTcpClient();
                if (!slots.WaitOne(0)) { socket.Close(); continue; }
                ThreadPool.QueueUserWorkItem(Connect, socket);
            }
        } catch (Exception ex) { if (!closed) Error = ex.Message; }
    }
    void Connect(object state) {
        var client = (TcpClient)state;
        bool joined = false;
        try {
            client.ReceiveTimeout = 4000;
            client.SendTimeout = 120;
            var stream = client.GetStream();
            var header = new StringBuilder();
            var timer = Stopwatch.StartNew();
            byte[] buffer = new byte[4096];
            while (header.Length < buffer.Length) {
                int left = 4000 - (int)timer.ElapsedMilliseconds;
                if (left <= 0) return;
                client.ReceiveTimeout = left;
                int count = stream.Read(buffer, 0, buffer.Length - header.Length);
                if (count == 0) return;
                header.Append(Encoding.ASCII.GetString(buffer, 0, count));
                string request = header.ToString();
                if (!request.EndsWith("\r\n\r\n", StringComparison.Ordinal)) continue;
                var match = System.Text.RegularExpressions.Regex.Match(request,
                    @"\AGET /([0-9a-f]{32})/radio\.mp3 HTTP/1\.[01]\r\n");
                if (!match.Success || !Claim(match.Groups[1].Value, client)) return;
                joined = SendInitialAudio(client, stream);
                return;
            }
        } catch (IOException) {
        } catch (SocketException) {
        } catch (ObjectDisposedException) {
        } finally { if (!joined) { client.Close(); slots.Release(); } }
    }

    bool SendInitialAudio(TcpClient client, NetworkStream stream) {
        byte[] response = Encoding.ASCII.GetBytes("HTTP/1.0 200 OK\r\nContent-Type: audio/mpeg\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n");
        stream.Write(response,0,response.Length);
        lock (clients) {
            if (closed || !client.Connected) return false;
            using (var initial = new MemoryStream()) {
                foreach (var block in history) initial.Write(block,0,block.Length);
                if (initial.Length > 0) stream.Write(initial.GetBuffer(),0,(int)initial.Length);
            }
            clients.Add(client);
            return true;
        }
    }
    void Capture(){
        Process source=Array.Find(Process.GetProcessesByName("Spotify"),p=>p.MainWindowHandle!=IntPtr.Zero);
        if(source==null)throw new Exception("Open Spotify desktop first.");
        using(var encoder=new Encoder()){
            int peak=0,frames=0; double gain=1;
            new Loop().Run(source,()=>closed,delegate(short[] pcm,int n){
                for(int i=0;i<n*2;i++)peak=Math.Max(peak,Math.Abs((int)pcm[i]));
                double target=Math.Max(1,Math.Min(256,4096.0/Math.Max(1,peak)));
                gain=Math.Min(target,gain*Math.Pow(2,n/22050.0));
                for(int j=0;j<n*2;j++)pcm[j]=(short)(pcm[j]*gain);
                int len=encoder.Encode(pcm,n);
                lock(clients){
                    if(len>0){
                        var block=new byte[len];Array.Copy(encoder.buf,block,len);history.Enqueue(block);
                        if(history.Count>55)history.Dequeue();
                    }
                    if(len>0)for(int i=clients.Count-1;i>=0;i--){
                        try{clients[i].GetStream().Write(encoder.buf,0,len);}
                        catch(Exception){clients[i].Close();clients.RemoveAt(i);slots.Release();}
                    }
                    frames+=n;
                    if(frames>=11025){Info="Spotify | listeners "+clients.Count;frames=peak=0;}
                }
            });
        }
    }
    void Broadcast(){
        try { Capture(); } catch(Exception ex){ if(!closed) Error=ex.Message; }
    }
}
