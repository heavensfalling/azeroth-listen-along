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
    string folder, request, blocked, key, published;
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
                folder=Path.Combine(root,"Imports");
                Directory.CreateDirectory(folder);
                status.Text="OctoWoW detected. Click Host in the addon.";
                break;
            }
            if(folder==null)return;
        }
        string file=Path.Combine(folder,"ALA3Request.txt");
        string command="";
        try {
            if(File.Exists(file) && (DateTime.UtcNow-File.GetLastWriteTimeUtc(file)).TotalSeconds<30)
                command=File.ReadAllText(file).Trim();
        } catch(IOException) { return; }
        if(command=="stop" && server!=null) { EndStation("Stopped."); return; }
        if(System.Text.RegularExpressions.Regex.IsMatch(command,@"^[0-9]{6,32}$") && command!=blocked) {
            heartbeat=DateTime.UtcNow;
            if(request!=command) {
                EndStation("Connecting...");
                request=command;
                key=Guid.NewGuid().ToString("N");
                server=new StreamServer(key);
                server.Start();
                stop.Enabled=true;
                retry=DateTime.MinValue;
            }
        }
        if(server==null)return;
        if((DateTime.UtcNow-heartbeat).TotalSeconds>10) {EndStation("Game disconnected.");return;}
        if(server.Error!=null) {EndStation(server.Error);return;}
        if(opening)return;
        if(relay!=null && relay.Online) {
            Publish(relay.Address+"/"+key);
            status.Text="Live via Pinggy. Relay reconnects automatically.\r\n"+server.Info;
            return;
        }
        if(DateTime.UtcNow<retry)return;
        Publish("waiting");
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
            File.WriteAllText(Path.Combine(folder,"ALA3Station.txt"),request+" "+value,Encoding.ASCII);
            published=value;
        } catch(IOException) {}
    }
    void EndStation(string message) {
        if(request!=null) {
            blocked=request;
            try { Publish("stopped"); } catch(UnauthorizedAccessException) {}
        }
        if(relay!=null)relay.Dispose();
        if(server!=null)server.Close();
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
    readonly string path;
    readonly TcpListener listener;
    readonly List<TcpClient> clients = new List<TcpClient>();
    readonly Semaphore slots = new Semaphore(40,40);
    volatile bool closed;
    public volatile string Info = "";
    public volatile string Error;

    public StreamServer(string key) {
        path = "/" + key + "/radio.mp3";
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
            client.SendTimeout = 500;
            var stream = client.GetStream();
            var header = new StringBuilder();
            while (header.Length < 4096) {
                int value = stream.ReadByte();
                if (value < 0) return;
                header.Append((char)value);
                int n = header.Length;
                if (n >= 4 && header.ToString(n-4,4) == "\r\n\r\n") break;
            }

            if (!header.ToString().StartsWith("GET "+path+" HTTP/1.") || header.Length >= 4096) return;
            byte[] response = Encoding.ASCII.GetBytes("HTTP/1.0 200 OK\r\nContent-Type: audio/mpeg\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n");
            stream.Write(response,0,response.Length);
            lock (clients) {
                if (closed) return;
                foreach(var block in history)stream.Write(block,0,block.Length);
                clients.Add(client);
                joined = true;
            }
        } catch (Exception) { }
        finally { if (!joined) { client.Close(); slots.Release(); } }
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
