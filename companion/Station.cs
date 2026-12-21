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
    const int Port = 18762;
    readonly TextBox address = new TextBox { Text = "127.0.0.1", Width = 365 };
    readonly TextBox command = new TextBox { ReadOnly = true, Width = 365 };
    readonly Label status = new Label { Width = 365, Height = 50, Text = "Paste a direct HTTP audio URL or host authorized files." };
    readonly Button start = new Button { Text = "Choose MP3s and start", Width = 178 };
    readonly Button stop = new Button { Text = "Stop", Enabled = false };
    readonly Button copy = new Button { Text = "Copy command", Width = 120, Enabled = false };
    StreamServer server;

    Station() {
        Text = "Azeroth Radio";
        ClientSize = new System.Drawing.Size(405, 425);
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        var panel = new FlowLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(12) };
        Controls.Add(panel);
        var live = new TextBox { Width = 365, MaxLength = 165 };
        var useLive = new Button { Text = "Use live stream", Width = 130 };
        panel.Controls.Add(new Label { Text = "Direct live HTTP audio URL", Width = 365 });
        panel.Controls.Add(live);
        panel.Controls.Add(useLive);
        useLive.Click += delegate {
            string url = live.Text.Trim();
            Uri uri;
            if (!Uri.TryCreate(url, UriKind.Absolute, out uri) ||
                !System.Text.RegularExpressions.Regex.IsMatch(url, @"^http://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9._/-]+$") || url.Contains("..")) {
                status.Text = "Use a direct http://host:port/path without credentials or query parameters.";
                return;
            }
            command.Text = "/aradio host " + url;
            copy.Enabled = true;
            status.Text = "Copy the command and paste it into WoW. Listeners connect directly to this source.";
        };
        start.EnabledChanged += delegate { useLive.Enabled = live.Enabled = start.Enabled; };
        panel.Controls.Add(new Label { Text = "Station address reachable by listeners (127.0.0.1 for local test)", Width = 365 });
        panel.Controls.Add(address);
        var capture = new Button {Text="Capture Spotify live on this PC",Width=285,Height=30};
        panel.Controls.Add(capture);
        start.EnabledChanged += delegate {capture.Enabled=start.Enabled;};
        capture.Click += delegate {
            try {
                server=new StreamServer(null,true);
                server.Start();
                command.Text="/aradio local";
                start.Enabled=address.Enabled=false;
                stop.Enabled=copy.Enabled=true;
            } catch(Exception ex){Shutdown();status.Text=ex.Message;}
        };
        panel.Controls.Add(start);
        panel.Controls.Add(stop);
        panel.Controls.Add(command);
        panel.Controls.Add(copy);
        panel.Controls.Add(status);
        start.Click += delegate {
            string host = address.Text.Trim();
            if (Uri.CheckHostName(host) != UriHostNameType.Dns && Uri.CheckHostName(host) != UriHostNameType.IPv4 || host.Length > 90) {
                status.Text = "Enter an IPv4 address or DNS name without a port."; return;
            }
            using (var files = new OpenFileDialog { Filter = "MP3 audio|*.mp3", Multiselect = true }) {
                if (files.ShowDialog() != DialogResult.OK) return;
                try {
                    server = new StreamServer(files.FileNames, host == "127.0.0.1" || host == "localhost");
                    server.Start();
                    command.Text = "/aradio host http://" + host + ":" + Port + "/radio.mp3";
                    start.Enabled = address.Enabled = false;
                    stop.Enabled = copy.Enabled = true;
                } catch (Exception ex) { Shutdown(); status.Text = ex.Message; }
            }
        };
        stop.Click += delegate { Shutdown(); };
        copy.Click += delegate {
            try { Clipboard.SetText(command.Text); }
            catch { command.SelectAll(); command.Focus(); }
        };
        FormClosed += delegate { Shutdown(); };
        var timer = new System.Windows.Forms.Timer { Interval = 500 };
        timer.Tick += delegate {
            if (server == null) return;
            if (server.Error != null) { string error = server.Error; Shutdown(); status.Text = error; return; }
            status.Text = "Streaming on TCP 18762. Paste the command in WoW.\r\n" + server.Info;
        };
        timer.Start();
    }
    void Shutdown() {
        if (server != null) server.Close();
        server = null;
        command.Clear();
        status.Text = "Stopped. Use /aradio leave in WoW.";
        start.Enabled = address.Enabled = true;
        stop.Enabled = copy.Enabled = false;
    }
    [STAThread] static void Main(string[] args) {
        if(args.Length==1 && args[0]=="--local"){
            var local=new StreamServer(null,true);local.Start();
            for(int i=0;i<240;i++){Thread.Sleep(500); Console.WriteLine(local.Error??local.Info);if(local.Error!=null)break;}
            local.Close();return;
        }
        if (args.Length == 2 && args[0] == "--test") {
            var test = new StreamServer(new string[] { args[1] }, true);
            test.Start();
            Thread.Sleep(180000);
            test.Close();
            return;
        }
        Application.EnableVisualStyles();
        Application.Run(new Station());
    }
}

class StreamServer {
    readonly Queue<byte[]> history=new Queue<byte[]>();
    readonly string[] files;
    readonly TcpListener listener;
    readonly List<TcpClient> clients = new List<TcpClient>();
    readonly Semaphore slots = new Semaphore(40,40);
    volatile bool closed;
    public volatile string Info = "";
    public volatile string Error;
    static readonly int[] Rates = {44100,48000,32000};
    static readonly int[] Bitrates = {0,32,40,48,56,64,80,96,112,128,160,192,224,256,320};

    public StreamServer(string[] paths, bool local) {
        files = paths;
        listener = new TcpListener(local ? IPAddress.Loopback : IPAddress.Any,18762);
    }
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
            client.SendTimeout = files==null ? 2000 : 500;
            var stream = client.GetStream();
            var header = new StringBuilder();
            while (header.Length < 4096) {
                int value = stream.ReadByte();
                if (value < 0) return;
                header.Append((char)value);
                int n = header.Length;
                if (n >= 4 && header.ToString(n-4,4) == "\r\n\r\n") break;
            }

            if (!header.ToString().StartsWith("GET /radio.mp3 HTTP/1.") || header.Length >= 4096) return;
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
                    if(frames>=11025){Info="Spotify local | peak "+peak+" | listeners "+clients.Count;frames=peak=0;}
                }
            });
        }
    }
    void Broadcast() {
        if(files==null){try{Capture();}catch(Exception ex){Error=ex.Message;}return;}
        try {
            var clock = Stopwatch.StartNew();
            double due = 0;
            int format = -1;
            byte[] frame = new byte[2048];
            while (!closed) foreach (string file in files) {
                int count = 0;
                using (var input = new BinaryReader(File.OpenRead(file))) {
                    var head = input.ReadBytes(10);
                    if (head.Length == 10 && Encoding.ASCII.GetString(head,0,3) == "ID3") {
                        int size = 0;
                        for (int i=6; i<10; i++) size = size*128 + (head[i]&127);
                        input.BaseStream.Position = 10 + size;
                    } else input.BaseStream.Position = 0;
                    while (!closed && input.BaseStream.Length-input.BaseStream.Position >= 4) {
                        input.Read(frame,0,4);
                        int rate = (frame[2] >> 2) & 3;
                        int index = frame[2] >> 4;
                        if (frame[0]!=255 || (frame[1]&254)!=250 || index==0 || index==15 || rate==3) {
                            if (count > 0) break;
                            throw new InvalidDataException("Use MPEG-1 Layer III MP3 files. Check " + Path.GetFileName(file));
                        }
                        int signature = rate*2 + (frame[3]>=192 ? 1 : 0);
                        if (format >= 0 && signature != format) throw new InvalidDataException("Use matching sample rates and channel counts.");
                        format = signature;
                        int length = 144000*Bitrates[index]/Rates[rate] + ((frame[2]>>1)&1);
                        if (input.Read(frame,4,length-4)!=length-4) break;
                        count++;
                        int wait = (int)(due-clock.ElapsedMilliseconds);
                        if (wait>0) Thread.Sleep(wait);
                        due = Math.Max(due,clock.ElapsedMilliseconds-100) + 1152000.0/Rates[rate];
                        lock (clients) {
                            for (int i=clients.Count-1;i>=0;i--) {
                                try { clients[i].GetStream().Write(frame,0,length); }
                                catch (Exception) { clients[i].Close(); clients.RemoveAt(i); slots.Release(); }
                            }
                            if (count%10 == 1) Info = clients.Count + " connections | " + Path.GetFileName(file);
                        }
                    }
                }
                if (count==0 && !closed) throw new InvalidDataException("Empty MP3 file.");
                if (closed) return;
            }
        } catch (Exception ex) { if (!closed) Error = ex.Message; }
    }
}
