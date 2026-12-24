```
                            _   _
 _ __   __ _  __ _  ___| |_| |
| '_ \ / _` |/ _` |/ __| __| |
| |_) | (_| | (_| | (__| |_| |
| .__/ \__,_|\__, |\___|\__|_|
|_|             |_|
```

[![Version](https://img.shields.io/badge/version-1.4.5-blue.svg)](https://github.com/SamNet-dev/paqctl/releases)
[![License](https://img.shields.io/badge/license-AGPL--3.0-green.svg)](LICENSE)
[![Server](https://img.shields.io/badge/server-Linux-lightgrey.svg)](https://github.com/SamNet-dev/paqctl)
[![Client](https://img.shields.io/badge/client-Windows%20%7C%20macOS%20%7C%20Linux-green.svg)](https://github.com/SamNet-dev/paqctl)

**Bypass firewall restrictions and access the free internet**

[نسخه فارسی](#نسخه-فارسی)

---

## What is this?

paqctl is a unified management tool for bypass proxies. It helps you connect to a server outside restricted networks (like behind the Great Firewall) and access the internet freely. You run the **server** component on a VPS, and the **client** on your Windows/Mac/Linux machine.

---

## Two Methods

This tool supports **two different bypass methods**. Choose based on your situation:

| | **Paqet** | **GFW-Knocker (GFK)** |
|---|---|---|
| **Difficulty** | Easy ⭐ | Advanced ⭐⭐⭐ |
| **Best for** | Most situations | Heavy censorship (GFW) |
| **Your proxy** | `127.0.0.1:1080` | `127.0.0.1:14000` |
| **Technology** | KCP over raw sockets | Violated TCP + QUIC tunnel |
| **Server needs** | Just paqet | GFK + Xray |

### Which should I use?

```
START HERE
     |
     v
+----------------------------------+
| Is your network heavily censored |
| (like Iran or China's GFW)?      |
+----------------------------------+
     |                |
    YES               NO
     |                |
     v                v
+-----------+    +-----------+
| Try GFK   |    | Use Paqet |
| first     |    |           |
+-----------+    +-----------+
```

> **Tip:** You can install BOTH and have a backup! They use different ports.

### Linux paqet client firewall

Paqet's raw packets also reach the Linux client's TCP stack, which can send resets and disrupt NAT/firewall state. paqctl currently manages paqet firewall rules on the server only; Linux clients need local rules too. GFK has separate client firewall handling.

On the Linux paqet client, replace the placeholders with your paqet server's IP and port:

```bash
sudo iptables -t raw -A PREROUTING -p tcp -s <SERVER_IP> --sport <SERVER_PORT> -j NOTRACK
sudo iptables -t raw -A OUTPUT -p tcp -d <SERVER_IP> --dport <SERVER_PORT> -j NOTRACK
sudo iptables -t mangle -A OUTPUT -p tcp -d <SERVER_IP> --dport <SERVER_PORT> --tcp-flags RST RST -j DROP
```

These rules cover random local ports and multiple paqet connections. Use `ip6tables` with the server's IPv6 address for IPv6, and persist the rules with your firewall manager. Scope them to an endpoint used for paqet only. Ordinary ACCEPT rules do not suppress kernel resets.

---

## How It Works

### Paqet (Simple)

```
YOUR COMPUTER                YOUR VPS                   INTERNET
+--------------+            +--------------+           +----------+
|  Browser     |            |    Paqet     |           |  Google  |
|      |       |            |    Server    |           |  YouTube |
|      v       |  ---KCP--> |      |       |  -------> |  etc.    |
|  Paqet       | (random    |      v       |           |          |
|  Client      |    UDP)    |    SOCKS5    |           |          |
+--------------+            +--------------+           +----------+
  127.0.0.1:1080              your.vps.ip
```

**How Paqet bypasses firewalls:**
1. Uses KCP protocol over raw TCP packets with custom TCP flags
2. Sends packets via raw sockets, making them hard to fingerprint
3. DPI systems can't easily identify it as proxy traffic

---

### GFW-Knocker (Advanced)

```
YOUR COMPUTER                YOUR VPS                   INTERNET
+--------------+            +--------------+           +----------+
|  Browser     |            |  GFK Server  |           |  Google  |
|      |       | "Violated  |      |       |           |  YouTube |
|      v       |    TCP"    |      v       |           |  etc.    |
|  GFK Client  | ---------> | QUIC Tunnel  |  -------> |          |
|  (VIO+QUIC)  | (malformed |      |       |           |          |
|      |       |  +QUIC)    |      v       |           |          |
|  Port 14000  |            |    Xray      |           |          |
+--------------+            +--------------+           +----------+
  127.0.0.1:14000             your.vps.ip
```

**How GFK bypasses firewalls:**
1. **Violated TCP**: Sends TCP packets that are intentionally "broken" - they have wrong flags, no proper handshake. Firewalls expect normal TCP and often pass these through.
2. **QUIC Tunnel**: Inside these violated packets, there's a QUIC connection carrying your actual data.
3. **Xray Backend**: On the server, Xray provides the actual SOCKS5 proxy service.

---

<details>
<summary><strong>Click here if you want to set up GFK alongside an Xray panel (3x-ui, Marzban, etc.) — includes server-to-server bridge setup</strong></summary>

If your foreign server already has an Xray panel (3x-ui, Marzban, etc.), paqctl detects it and works alongside it. Your panel stays untouched — paqctl only adds what's needed.

**What paqctl does when it detects Xray:**

| Scenario | What paqctl does |
|---|---|
| **No Xray installed** | Installs Xray with SOCKS5 proxy automatically (nothing to configure) |
| **Xray panel running** | Keeps your panel, adds a SOCKS5 inbound on a free port (e.g. 10443), appends an extra port mapping automatically |
| **Xray installed but not running** | Installs its own SOCKS5 (same as fresh install) |

When a panel is detected, paqctl gives you **two connections** automatically:
- **Panel mapping** (`14000:443`) — for server-to-server panel traffic (vmess/vless)
- **SOCKS5 mapping** (`14001:10443`) — for direct proxy use from Windows/Mac (no v2rayN needed)

---

### Setup A: Server-to-Server (Iran panel to Foreign panel)

This is for when you have a panel on **both** servers (Iran + foreign) and want to route the Iran panel's outbound through the GFK tunnel instead of a direct connection.

**1. Install paqctl on the foreign server (server role):**
```bash
curl -fsSL https://raw.githubusercontent.com/4H1R/paqctl/main/paqctl.sh | sudo bash
```
- Choose **server** role
- Set port mapping: `14000:443` (where `443` is your panel's inbound port)
- paqctl detects Xray and adds SOCKS5 alongside your panel (e.g. `14001:10443`)

**2. Install paqctl on the Iran server (client role):**
```bash
curl -fsSL https://raw.githubusercontent.com/4H1R/paqctl/main/paqctl.sh | sudo bash
```
- Choose **client** role
- Use the **exact same** port mappings shown in the server output (e.g. `14000:443,14001:10443`)
- Use the same auth code from the server setup

**3. Update your Iran panel outbound to route through GFK:**

In your Iran panel (3x-ui, Marzban, etc.), change the outbound that connects to the foreign server:

**Before** (direct connection — blocked by DPI):
```json
{
  "tag": "vmess_out",
  "protocol": "vmess",
  "settings": {
    "vnext": [{
      "address": "FOREIGN_SERVER_IP",
      "port": 443,
      "users": [{"id": "your-uuid", "security": "auto"}]
    }]
  }
}
```

**After** (routed through GFK tunnel):
```json
{
  "tag": "vmess_out",
  "protocol": "vmess",
  "settings": {
    "vnext": [{
      "address": "127.0.0.1",
      "port": 14000,
      "users": [{"id": "your-uuid", "security": "auto"}]
    }]
  }
}
```

In 3x-ui: go to **Xray Configs → Outbounds → Add Outbound** (or edit existing), and fill in:
- **Address**: `127.0.0.1`
- **Port**: `14000` (the VIO port, NOT the original server port)
- **Protocol/ID/encryption**: keep the same as before (from your foreign panel's inbound)
- **Security**: None (traffic is already encrypted inside the GFK tunnel)

> **Where do I get the UUID?** From your foreign server's panel — go to **Inbounds**, find the inbound you're connecting to, and copy its UUID/ID. If you already had a working outbound before, just change the address and port — everything else stays the same.

**Traffic flow:**
```
End user --> Iran panel inbound --> Iran panel outbound (127.0.0.1:14000)
  --> GFK client (VIO port) --> QUIC tunnel over violated TCP
  --> Foreign GFK server --> 127.0.0.1:443 (foreign panel inbound) --> Internet
```

---

### Setup B: Direct Client (Windows/Mac to Foreign server)

This is for when you **don't have an Iran server** — you connect directly from your Windows or Mac to the foreign server through GFK. paqctl auto-adds a SOCKS5 proxy so you can use it as a simple browser proxy.

**1. Install paqctl on the foreign server** (same as above)

**2. On your Windows/Mac**, install the GFK client and use the SOCKS5 mapping:
- The server output will show something like: `Mappings: 14000:443,14001:10443`
- Use `14001` as your proxy port — this is the direct SOCKS5 (no panel/v2rayN needed)
- Configure your browser or system proxy to `SOCKS5 127.0.0.1:14001`

**Traffic flow:**
```
Browser (SOCKS5 127.0.0.1:14001) --> GFK client
  --> QUIC tunnel over violated TCP
  --> Foreign GFK server --> 127.0.0.1:10443 (SOCKS5 proxy) --> Internet
```

---

**Multiple ports:** If your panel uses multiple ports, map them all:
```
14000:443,14001:8080,14002:2020
```
paqctl will add SOCKS5 on the next available port and append it automatically.

> **Note:** The "Firewall: VIO port blocked" status message (shown in green) is **normal and correct**. It means the firewall is properly configured for GFK's raw socket to work.

</details>

---

## 👥 What's New in v1.4.0: Users and Per-User Exits

Share one paqet server with family and friends: everyone gets their own key, and you choose where each person's traffic leaves the server. Your own traffic can go out directly while friends exit through a VPN such as Proton, so the server's IP is not the one sites see for them.

- **🔑 One key per person**: `sudo paqctl user add sadra --outbound proton` creates a key and prints the client string to send them. Clients need no update; they only use their own key. The server key keeps working as the user `default` (direct), so existing clients are unaffected.
- **🌐 VPN exits**: `sudo paqctl vpn add proton ~/wg-proton.conf` brings up a WireGuard config (e.g. from Proton) with `Table = off`: the server's own traffic is untouched and only the users you send into it use it. If the VPN drops, their connections fail instead of leaking out from the server's IP.
- **🧭 Rules**: `sudo paqctl access edit` opens `routing.yaml` for your own outbounds (SOCKS5, HTTP, a second IP) and rules by user, domain, IP, port and TCP/UDP, including redirects ([reference](https://github.com/4H1R/paqet/blob/master/example/access.yaml.example)).
- **⚡ Live changes**: adding, removing or moving users reloads paqet without disconnecting anyone else; a removed user's session is closed at once. Only the first switch to multi-user mode restarts paqet (about 10-15 seconds).
- **🔒 Requires the `aes-128-gcm` cipher** on the server and clients (`sudo paqctl config set KCP_BLOCK=aes-128-gcm`), the only one that authenticates every packet, which is how users are told apart. It also needs a paqet build with multi-user support (v1.0.0-alpha.22 or newer); `paqctl update` refuses to install an older one while users exist.

---

## 🔒 What's New in v1.3.0: Egress Guard

A paqet server connects to whatever address a client asks for. Until now that included the server's own private side: services listening on `127.0.0.1`, Docker and other private networks, and the cloud provider's metadata service (`169.254.169.254`), which can hand out instance details and setup data such as initial passwords. Anyone holding the client key could reach them.

- **🛡️ Blocked by default on paqet servers**: connections from paqet to loopback, private (RFC 1918), CGNAT, link-local/metadata, multicast and reserved addresses (IPv4 and IPv6) are rejected immediately. Normal internet traffic, DNS lookups, ports you publish (e.g. Docker `-p`) and the server's own public IP are unaffected, and so is every other program on the server.
- **✅ Allow what you need**: if a client uses forward mode with a target on the server itself (e.g. a local Xray panel), allow exactly that: `sudo paqctl config set EGRESS_ALLOW="127.0.0.1:80"`. Changes apply instantly, without a restart.
- **🩺 Visible**: `paqctl status`, `health` and the firewall menu show the guard; `paqctl doctor` proves it works and lists the private destinations it rejected in the last 24 hours.
- **🔁 Updating installs it without a restart**; existing client sessions keep running.

---

## 🧰 What's New in v1.2.0: A Better Command Line

- **🩺 `paqctl doctor`**: health checks plus a concrete fix for every problem (changed interface/IP/gateway MAC, MTU, port conflicts, missing firewall rules, config drift). `doctor --fix` applies the safe fixes for you.
- **🧪 `paqctl test`**: sends a real request through the tunnel from a client and shows the exit IP, location and timing.
- **⚙️ `paqctl config show | set | edit`**: view settings with secrets masked, change them non-interactively (`config set LISTEN_PORT=9443`), or edit `config.yaml` with validation. Changing settings no longer resets your KCP tuning.
- **🤖 Scriptable everywhere**: `-y` for confirmations, `--json` output, `--no-color`, meaningful exit codes, and a lock so concurrent commands (e.g. `update` and the watchdog) never collide.
- **🛡️ Reliable IP bans**: IPv4, IPv6 and CIDR ranges; tagged rules that survive restarts and reboots; `ban list` shows only paqctl's bans; warns before you ban your own SSH session.
- **🔑 Safer key rotation**: backs up first, now actually updates `config.yaml` (the key was previously left unchanged there), restarts, and prints the new client string.
- **📤 Export / import**: `export --ip` and `--qr`, a warning that the string is a secret, `import '<string>'` or `import -` from stdin, with every field validated.
- **💾 Backup & restore**: includes GFK certificates and bans, keeps the newest 10, `restore latest` without prompts, and makes a safety backup before restoring.
- **🧹 Cleanup only touches paqctl's files**: no more system-wide cache drops; vacuuming the shared journal is opt-in (`--journal`).
- **❓ Help that matches the tool**: every command is in `paqctl help`, `paqctl help <command>` shows options and examples, typos get a "did you mean", and bash completion is installed.
- **🔁 `enable`/`disable` on OpenRC and SysVinit**, `logs -n/--since/--errors/--backend/--no-follow`, and `self-update` for just the management script.

---

## 🚀 What's New in v1.1.0: Simple Setup, Universal Performance Tuning & OS Turbo Mode

paqctl v1.1.0 introduces powerful automated optimizations while making installation simpler than ever:

- **⚡ Simple 2-Option Setup Wizard**: During setup on Linux and Windows, choose between **SOCKS5 Proxy Mode** (default all-in-one browser proxy) or **Direct Port Forwarding Mode** (advanced raw TCP/UDP forwarding without SOCKS overhead) with clear explanations.
- **🎛️ Universal Performance Profiles**: Match your connection quality with 4 curated KCP profiles:
  - **Standard / Balanced**: Smart defaults for everyday browsing and general internet uplinks.
  - **High-Loss / Restricted Uplink**: Optimized for severe censorship, packet loss, or heavy DPI.
  - **High-Throughput / CDN Tunnel**: Maximized concurrency and window buffers for multi-layer CDN routing or Gigabit fiber.
  - **Low-Latency / Gaming & VOIP**: KCP mode `fast3` (fastest retransmits) and small windows for real-time applications; uses more CPU and bandwidth.
- **🚀 OS-Level Kernel Turbo Mode**: One-click Linux and Windows optimization (`sudo paqctl turbo` or client menu `o`/`3`). Automatically enables **TCP BBR congestion control**, expands OS socket buffers to **32MB**, optimizes TCP window scaling, and increases file descriptor limits.
- **🛡️ Self-Healing Watchdog & Auto-Recovery**: Zero-downtime monitoring (`sudo paqctl watchdog` or client menu `w`/`4`). Deploys background timers (systemd on Linux, Task Scheduler on Windows) to continuously check connection health and auto-recover stalled tunnels.
- **⚡ Smart MTU Auto-Discovery & Auto-Sync Safeguard**: Automatically calculates optimal path MTU with a safe 150-byte KCP header/crypto headroom. When exporting shareable `paqet://` strings, the server's MTU is embedded; during client/bridge import, our intelligent **`Min-MTU Safeguard` (`min(Local_MTU, Server_MTU)`)** prevents local network link overflow, `Message too large` (`EMSGSIZE`) kernel errors, and connection crashes.
- **🖥️ Windows Desktop Shortcuts & Auto-Reconnect**: Create instant desktop shortcuts and persistent auto-reconnect loops directly from the Windows client menu.

---

## Quick Start

### 1. Server Setup (Linux VPS)

Run this on your VPS (requires root):

```bash
curl -fsSL https://raw.githubusercontent.com/4H1R/paqctl/main/paqctl.sh | sudo bash
```

> The installer automatically downloads the latest paqet release from GitHub.

Then open the interactive menu:

```bash
sudo paqctl menu
```

After setup, get your connection info:

```bash
sudo paqctl info
```

This will show you the **Server IP**, **Port**, and **Key/Auth Code** you need for the client.

---

### 2. Client Setup

<details>
<summary><h3>🪟 Windows Client Setup (Click to expand)</h3></summary>

## Windows Client - Complete Guide

### Prerequisites

- Windows 10 or 11
- Administrator access
- Your server's connection info (from `paqctl info` on server)

---

## 🚀 Easy Method (Recommended) - Using .bat Files

The simplest way to get started - just download, double-click, and connect!

### Step 1: Download

1. Go to: https://github.com/4H1R/paqctl
2. Click the green **"Code"** button → **"Download ZIP"**
3. Extract the ZIP file anywhere (e.g., Desktop)
4. Open the `windows` folder inside

### Step 2: Install Protocol

You'll see two `.bat` files:
- `Paqet-Client.bat` - For Paqet protocol (simple, recommended)
- `GFK-Client.bat` - For GFW-knocker protocol (advanced)

**Right-click** your chosen `.bat` file → **"Run as administrator"**

First run will install Npcap (required for raw sockets). Follow the installer prompts.

### Step 3: Configure & Connect

After installation, the script will ask for your server info:
- **Paqet:** Server address (e.g., `1.2.3.4:8443`) and encryption key
- **GFK:** Server IP and auth code

Enter the values from your server (shown after server setup or via `paqctl info`).

Once configured, press **Connect** and you're done!

### Step 4: Use the Proxy

Configure your browser to use SOCKS5 proxy:
- **Paqet:** `127.0.0.1:1080`
- **GFK:** `127.0.0.1:14000`

To disconnect, press `Ctrl+C` in the window.

---

## 💻 Advanced Method - PowerShell Script

For more control, use the interactive PowerShell menu.

### Step 1: Open PowerShell as Administrator

1. Press `Win + S`, type `PowerShell`
2. Right-click "Windows PowerShell" → **"Run as administrator"**
3. Click "Yes" on the UAC prompt

### Step 2: Run the Script

**Option A: One-liner (downloads and runs automatically)**
```powershell
irm https://raw.githubusercontent.com/4H1R/paqctl/main/windows/paqet-client.ps1 | iex
```

**Option B: Download first, then run**
```powershell
git clone https://github.com/4H1R/paqctl.git
cd paqctl\windows
.\paqet-client.ps1
```

### Step 3: Use the Menu

The interactive menu lets you:
1. Install paqet or GFK
2. Configure connection
3. Start/stop client
4. Check status

---

### Step 4: Allow Script Execution

Windows blocks scripts by default. Run this once:

```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```

Type `Y` and press Enter when prompted.

---

### Step 5: Run the Client

**Option 1: Double-click (Easiest)**
- Double-click `Paqet-Client.bat`
- It will automatically run as Administrator

**Option 2: From PowerShell**
```powershell
.\paqet-client.ps1
```

You'll see an interactive menu:

```
===============================================
  PAQET/GFK CLIENT MANAGER (v1.1.0)
===============================================

  No backend installed yet

  1. Install paqet        (simple, all-in-one SOCKS5)
  2. Install GFW-knocker  (advanced, for heavy DPI)
  3. Configure connection
  4. Start client
  5. Stop client
  6. Show status
  7. Test server connection (Ping)
  8. Update paqet
  9. About (how it works)
  10. Test DNS Leak & Proxy Routing
  11. Speed & Bandwidth Test
  12. Export / Import Config String
  13. System Cleanup & Cache Flush
  14. Performance & KCP Tuning Menu (v1.1.0)
  15. Desktop Shortcut & Auto-Reconnect Setup
  0. Exit

  Select option:
```

---

### Step 6: Install Your Chosen Backend

> **Tip:** For a smoother experience, download and install [Npcap](https://npcap.com/#download) separately first.

#### For Paqet (Recommended for most users):

1. Press `1` and Enter
2. The script will:
   - Download and install **Npcap** (network capture driver)
   - Download the **paqet binary**
3. When Npcap installer opens:
   - Click "I Agree"
   - Keep default options checked
   - Click "Install"
   - Click "Finish"

#### For GFK (If Paqet is blocked):

1. Press `2` and Enter
2. The script will:
   - Install **Npcap**
   - Install **Python 3.10+** (if not present)
   - Install Python packages: `scapy`, `aioquic`
   - Copy GFK client scripts

---

### Step 7: Configure Connection

1. Press `3` and Enter
2. Enter the info from your server:

**For Paqet:**
```
Server address (e.g., 1.2.3.4:8443): <your server IP:port>
Encryption key (16+ chars): <your key from server>
```

**For GFK:**
```
Server IP (e.g., 1.2.3.4): <your server IP>
Auth code (from server setup): <your auth code from server>
```

---

### Step 8: Start the Client

1. Press `4` and Enter
2. The client will start and show logs
3. Keep this window open while using the proxy

---

### Step 9: Configure Your Browser

Now you need to tell your browser to use the proxy.

**Your proxy address is:**
- **Paqet:** `127.0.0.1:1080` (SOCKS5)
- **GFK:** `127.0.0.1:14000` (SOCKS5)

#### Firefox (Recommended):
1. Open Firefox
2. Go to Settings → General → Network Settings → Settings...
3. Select "Manual proxy configuration"
4. In "SOCKS Host": `127.0.0.1`
5. Port: `1080` (for Paqet) or `14000` (for GFK)
6. Select "SOCKS v5"
7. Check "Proxy DNS when using SOCKS v5" ← **Important!**
8. Click OK

#### Chrome (via extension):
Chrome uses Windows proxy settings. Use a browser extension instead:
1. Install "SwitchyOmega" extension
2. Create a new profile
3. Set SOCKS5 proxy: `127.0.0.1:1080` or `127.0.0.1:14000`
4. Activate the profile

---

### Step 10: Test Your Connection

1. Open your browser (with proxy configured)
2. Go to: https://whatismyipaddress.com
3. Your IP should show your **VPS IP**, not your real IP
4. Try accessing blocked sites

---

### Stopping the Client

- Press `Ctrl+C` in the PowerShell window, OR
- Run the script again and choose option `5` (Stop client)

---

### Troubleshooting Windows

<details>
<summary><strong>"Running scripts is disabled" error</strong></summary>

Run this command first:
```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```
</details>

<details>
<summary><strong>"Administrator privileges required"</strong></summary>

You must run PowerShell as Administrator. Right-click PowerShell and select "Run as administrator".
</details>

<details>
<summary><strong>Npcap installation fails</strong></summary>

1. Download manually from https://npcap.com
2. Run the installer as Administrator
3. Make sure "WinPcap API-compatible Mode" is checked
4. Restart your computer after installation
</details>

<details>
<summary><strong>Connection times out</strong></summary>

1. Make sure your server is running (`paqctl status` on server)
2. Check if your VPS firewall allows the port (8443 for Paqet, 45000 for GFK)
3. Try the other method (if Paqet fails, try GFK)
</details>

<details>
<summary><strong>GFK: "Gateway MAC not found"</strong></summary>

The script couldn't detect your router's MAC address. You'll need to enter it manually:

1. Open Command Prompt
2. Run: `arp -a`
3. Find your gateway IP (usually 192.168.1.1 or 192.168.0.1)
4. Copy the MAC address next to it (format: aa-bb-cc-dd-ee-ff)
5. Enter it when the script asks
</details>

</details>

---

<details>
<summary><h3>🍎 macOS Client Setup (Click to expand)</h3></summary>

## macOS Client - Complete Guide

macOS requires manual setup since there's no automated script yet.

### Prerequisites

- macOS 10.15 (Catalina) or newer
- Administrator access (for sudo)
- Homebrew (recommended)
- Your server's connection info

---

### Option A: Paqet on macOS

#### Step 1: Install Homebrew (if not installed)

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

#### Step 2: Download Paqet Binary

```bash
# Create directory
mkdir -p ~/paqet && cd ~/paqet

# Download latest release (Intel Mac)
curl -LO https://github.com/4H1R/paqet/releases/download/v1.0.0-alpha.21-a1/paqet-darwin-amd64-v1.0.0-alpha.21-a1.tar.gz
tar -xzf paqet-darwin-amd64-v1.0.0-alpha.20.tar.gz

# For Apple Silicon (M1/M2/M3):
# curl -LO https://github.com/4H1R/paqet/releases/download/v1.0.0-alpha.21-a1/paqet-darwin-arm64-v1.0.0-alpha.21-a1.tar.gz
# tar -xzf paqet-darwin-arm64-v1.0.0-alpha.20.tar.gz

# Make executable
chmod +x paqet_darwin_amd64
```

#### Step 3: Create Config File

```bash
cat > ~/paqet/config.yaml << 'EOF'
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "en0"  # Your network interface (en0 for macOS, eth0 for Linux)
  ipv4:
    addr: "YOUR_LOCAL_IP:0"  # Your local IP, e.g., 192.168.1.100:0
    router_mac: "YOUR_ROUTER_MAC"  # Gateway MAC, e.g., aa:bb:cc:dd:ee:ff

server:
  addr: "YOUR_SERVER_IP:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "YOUR_SECRET_KEY"
EOF
```

Replace the placeholders:
- `YOUR_LOCAL_IP`: Run `ifconfig en0 | grep inet` to find your IP
- `YOUR_ROUTER_MAC`: Run `arp -n | grep gateway` or check your router
- `YOUR_SERVER_IP` and `YOUR_SECRET_KEY`: Get from your server admin

> **Tip:** Use `paqctl` for automatic configuration - it detects these values for you.

#### Step 4: Run Paqet

```bash
# Requires sudo for raw socket access
sudo ~/paqet/paqet_darwin_amd64 run -c ~/paqet/config.yaml
```

For Apple Silicon:
```bash
sudo ~/paqet/paqet_darwin_arm64 run -c ~/paqet/config.yaml
```

Your SOCKS5 proxy is now at `127.0.0.1:1080`

---

### Option B: GFK on macOS

GFK requires Python and some setup:

#### Step 1: Install Python 3.10+

```bash
brew install python@3.11
```

#### Step 2: Clone the Repository

```bash
git clone https://github.com/4H1R/paqctl.git
cd paqctl/gfk/client
```

#### Step 3: Install Python Dependencies

```bash
pip3 install scapy aioquic
```

#### Step 4: Create parameters.py

```bash
cat > parameters.py << 'EOF'
# GFW-knocker client configuration
from scapy.all import conf

# Server settings
vps_ip = "YOUR_SERVER_IP"
xray_server_ip = "127.0.0.1"

# Port mappings (local_port: remote_port)
tcp_port_mapping = {14000: 443}
udp_port_mapping = {}

# VIO (raw socket) ports
vio_tcp_server_port = 45000
vio_tcp_client_port = 40000
vio_udp_server_port = 35000
vio_udp_client_port = 30000

# QUIC tunnel ports
quic_server_port = 25000
quic_client_port = 20000
quic_local_ip = "127.0.0.1"

# QUIC settings
quic_verify_cert = False
quic_idle_timeout = 86400
udp_timeout = 300
quic_mtu = 1420
quic_max_data = 1073741824
quic_max_stream_data = 1073741824
quic_auth_code = "YOUR_AUTH_CODE"
quic_certificate = "cert.pem"
quic_private_key = "key.pem"

# SOCKS proxy
socks_port = 14000
EOF
```

Replace `YOUR_SERVER_IP` and `YOUR_AUTH_CODE` with your actual values.

#### Step 5: Run GFK Client

```bash
# Requires sudo for raw socket access
sudo python3 mainclient.py
```

Your SOCKS5 proxy is now at `127.0.0.1:14000`

---

### Configure macOS to Use Proxy

#### System-wide (all apps):

1. Open **System Preferences** → **Network**
2. Select your connection (Wi-Fi or Ethernet)
3. Click **Advanced** → **Proxies**
4. Check **SOCKS Proxy**
5. Server: `127.0.0.1`
6. Port: `1080` (Paqet) or `14000` (GFK)
7. Click **OK** → **Apply**

#### Firefox only:

Same as Windows - go to Firefox Settings → Network Settings → Manual proxy.

---

### Troubleshooting macOS

<details>
<summary><strong>"Operation not permitted" error</strong></summary>

macOS requires special permissions for raw sockets:

1. Run with `sudo`
2. If still failing, you may need to disable SIP (not recommended) or use a different method
</details>

<details>
<summary><strong>Python package installation fails</strong></summary>

Try using a virtual environment:

```bash
python3 -m venv ~/paqet-venv
source ~/paqet-venv/bin/activate
pip install scapy aioquic
```

Then run GFK from within the venv.
</details>

</details>

---

<details>
<summary><h3>🐧 Linux Client Setup (Click to expand)</h3></summary>

## Linux Client - Complete Guide

### Option A: Paqet

```bash
# Download paqet
mkdir -p ~/paqet && cd ~/paqet
curl -LO https://github.com/4H1R/paqet/releases/download/v1.0.0-alpha.21-a1/paqet-linux-amd64-v1.0.0-alpha.21-a1.tar.gz
tar -xzf paqet-linux-amd64-v1.0.0-alpha.20.tar.gz
chmod +x paqet_linux_amd64

# Create config
cat > config.yaml << 'EOF'
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "eth0"  # Your network interface (ip link show)
  ipv4:
    addr: "YOUR_LOCAL_IP:0"  # Your local IP, e.g., 192.168.1.100:0
    router_mac: "YOUR_ROUTER_MAC"  # Gateway MAC (ip neigh | grep default)

server:
  addr: "YOUR_SERVER_IP:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "YOUR_SECRET_KEY"
EOF

# Run (requires root for raw sockets)
sudo ./paqet_linux_amd64 run -c config.yaml
```

> **Tip:** Use `paqctl` for automatic configuration - it detects network values for you.

### Option B: GFK

```bash
# Install dependencies
sudo apt install python3 python3-pip  # Debian/Ubuntu
# or: sudo dnf install python3 python3-pip  # Fedora

pip3 install scapy aioquic

# Clone and configure
git clone https://github.com/4H1R/paqctl.git
cd paqctl/gfk/client

# Create parameters.py (same as macOS section above)
# Then run:
sudo python3 mainclient.py
```

### Configure Browser

Firefox: Settings → Network Settings → Manual proxy → SOCKS5 `127.0.0.1:1080` or `127.0.0.1:14000`

Or use system-wide proxy via environment variables:

```bash
export ALL_PROXY=socks5://127.0.0.1:1080
```

</details>

---

<details>
<summary><h3>📦 Offline/Manual Installation - If GitHub is Blocked (Click to expand)</h3></summary>

## Offline/Manual Installation

Can't download from GitHub? (e.g., behind DPI/firewall in Iran, China, etc.)

No problem! Paqet is just **one small file** (~8MB). Download it somewhere else and copy it over.

---

### Step 1: Get your server info first

On your **server** (VPS), run:
```bash
sudo paqctl info
```

Write down these 3 things:
```
Server IP:    _______________  (e.g., 185.1.2.3)
Port:         _______________  (e.g., 8443)
Key:          _______________  (e.g., mySecretKey123)
```

---

### Step 2: Download paqet binary

Do this on a machine that CAN access GitHub (your VPS, a friend's computer, VPN, etc.)

**Go to:** https://github.com/4H1R/paqet/releases

> **Note:** Check for the latest version. Examples below use v1.0.0-alpha.20 - use newer if available.

**Click to download the right file for your CLIENT machine:**

| Your Client OS | Download this file |
|----------------|-------------------|
| Windows | `paqet-windows-amd64-v1.0.0-alpha.20.zip` |
| Linux (most computers) | `paqet-linux-amd64-v1.0.0-alpha.20.tar.gz` |
| Linux (Raspberry Pi 3/4/5, ARM 64-bit) | `paqet-linux-arm64-v1.0.0-alpha.20.tar.gz` |
| Linux (Raspberry Pi 2, ARM 32-bit) | `paqet-linux-arm32-v1.0.0-alpha.20.tar.gz` |
| macOS (Intel) | `paqet-darwin-amd64-v1.0.0-alpha.20.tar.gz` |
| macOS (M1/M2/M3) | `paqet-darwin-arm64-v1.0.0-alpha.20.tar.gz` |

---

### Step 3: Extract the binary

**On Linux/macOS:**
```bash
tar -xzf paqet-linux-amd64-v1.0.0-alpha.20.tar.gz
mv paqet_linux_amd64 paqet
chmod +x paqet
```

**On Windows:**
- Right-click the ZIP file → "Extract All"
- You'll get `paqet.exe`

---

### Step 4: Transfer to your client machine

Pick ONE method:

**Method A - SCP (if you downloaded on your VPS):**
```bash
# Run this FROM your VPS
scp paqet user@CLIENT_IP:/home/user/paqet
```

**Method B - USB Drive:**
1. Copy `paqet` (or `paqet.exe`) to USB
2. Plug USB into client machine
3. Copy file to a folder (e.g., `C:\paqet\` on Windows or `~/paqet/` on Linux)

**Method C - SFTP/FileZilla:**
1. Connect to your client machine
2. Upload the `paqet` file

---

### Step 5: Create config file

On your **client machine**, create a file called `config.yaml` in the same folder as paqet.

**First, find your network info:**

| OS | Find Local IP | Find Router MAC |
|----|---------------|-----------------|
| Linux | `ip addr` or `hostname -I` | `ip neigh \| grep default` |
| macOS | `ifconfig en0 \| grep inet` | `arp -a \| grep gateway` |
| Windows | `ipconfig` | `arp -a` (look for your gateway IP) |

**Copy this and fill in your values:**

```yaml
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "eth0"  # Linux: eth0/wlan0, macOS: en0, Windows: see note below
  ipv4:
    addr: "YOUR_LOCAL_IP:0"       # e.g., 192.168.1.100:0
    router_mac: "YOUR_ROUTER_MAC" # e.g., aa:bb:cc:dd:ee:ff

server:
  addr: "YOUR_SERVER_IP:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "YOUR_SECRET_KEY"
```

> **Windows note:** Leave `interface: ""` empty - paqet will auto-detect. Or find your interface name in Network Connections.

**Example with real values:**
```yaml
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "eth0"
  ipv4:
    addr: "192.168.1.100:0"
    router_mac: "aa:bb:cc:dd:ee:ff"

server:
  addr: "185.1.2.3:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "mySecretKey123"
```

---

### Step 6: Run paqet

**Linux/macOS:**
```bash
cd ~/paqet              # Go to the folder with paqet
sudo ./paqet run -c config.yaml
```

**Windows (must run as Administrator):**
1. Open Command Prompt as Administrator
2. Run:
```cmd
cd C:\paqet
paqet.exe run -c config.yaml
```

You should see:
```
[INFO] Starting paqet client...
[INFO] Connecting to server...
[INFO] SOCKS5 proxy listening on 127.0.0.1:1080
```

---

### Step 7: Configure your browser

**Firefox:**
1. Settings → Network Settings → Settings...
2. Select "Manual proxy configuration"
3. SOCKS Host: `127.0.0.1`  Port: `1080`
4. Select "SOCKS v5"
5. Check "Proxy DNS when using SOCKS v5"
6. Click OK

**Chrome (use system proxy or extension like SwitchyOmega)**

---

### Step 8: Test it!

1. Go to https://whatismyipaddress.com
2. Your IP should show your **VPS IP**, not your real IP
3. Try accessing blocked sites

---

### Troubleshooting

**"Connection refused" or timeout:**
- Check server is running: `sudo paqctl status` on VPS
- Check IP/port/key are correct in config.yaml
- Check firewall allows the port on VPS

**"Permission denied":**
- Linux/macOS: Must run with `sudo`
- Windows: Must run as Administrator

**To stop paqet:**
- Press `Ctrl+C` in the terminal

### Notes

- You don't need `paqctl` script for basic usage - paqet runs standalone
- Server and client versions should match
- For GFK, the process is more complex (needs Python) - use paqet if possible

</details>

---

## Server Management

After installing on your VPS, use these commands. Run `paqctl help` for the full list and `paqctl help <command>` for options and examples. Tab completion for bash is installed automatically.

```bash
# Interactive menu
sudo paqctl menu

# Service
sudo paqctl status            # Is it running? (add --json for scripts)
sudo paqctl start | stop | restart
sudo paqctl start-all         # Start every installed backend (stop-all to stop)
sudo paqctl enable            # Auto-start on boot (systemd, OpenRC or SysVinit); disable to turn off
sudo paqctl watchdog enable   # Self-healing watchdog (disable | status)
sudo paqctl info              # Connection info + shareable client string

# Diagnostics
sudo paqctl health            # Health checks (exit code 1 if anything fails)
sudo paqctl doctor            # Health checks plus a suggested fix for each problem
sudo paqctl doctor --fix      # ...and apply the safe fixes (firewall rules, config, start, boot)
sudo paqctl test              # On a client: real request through the tunnel, shows the exit IP
sudo paqctl logs              # Follow logs; -n 200 --no-follow --errors --since "1 hour ago" --backend gfk
sudo paqctl monitor           # Active client monitor (live connections & unique IPs)
sudo paqctl speedtest         # Speed & bandwidth test
sudo paqctl routing           # DNS leak & proxy routing check

# Configuration
sudo paqctl config            # Interactive wizard
sudo paqctl config show       # Current settings (secrets masked; --reveal to show)
sudo paqctl config set LISTEN_PORT=9443 KCP_MTU=1200   # Change settings, regenerate config, restart
sudo paqctl config set KCP_BLOCK=aes-128-gcm KCP_SNDWND=8192 KCP_RCVWND=8192 KCP_SMUXBUF=67108864 KCP_STREAMBUF=8388608 KCP_SOCKBUF=16777216 LOG_LEVEL=warn
sudo paqctl config edit       # Edit config.yaml in $EDITOR (validated before it is applied)
sudo paqctl export            # Shareable paqet://... or gfk://... string (--ip ADDR, --qr)
sudo paqctl import '<string>' # Import a client string (or: paqctl import - < file)
sudo paqctl rotate-key        # New key / auth code, restart, print the new client string
sudo paqctl tune              # KCP performance profiles (Standard, High-Loss, CDN, Gaming)
sudo paqctl turbo             # Kernel turbo mode (BBR, larger buffers); turbo-off to undo

# Security
sudo paqctl ban 203.0.113.7   # Block an IP or range (IPv4/IPv6/CIDR); survives restarts and reboots
sudo paqctl unban 203.0.113.7
sudo paqctl ban list
sudo paqctl firewall          # Show / re-apply paqctl's firewall rules
sudo paqctl config set EGRESS_ALLOW="127.0.0.1:80"   # Let clients reach one local service (egress guard)

# Users (server, multi-user mode)
sudo paqctl user add sadra --outbound proton   # New user with their own key; prints their client string
sudo paqctl user list         # Users and where they exit (user show NAME | set NAME outbound=OUT | rekey NAME | del NAME)
sudo paqctl vpn add proton ~/wg-proton.conf    # WireGuard exit for chosen users (vpn list | test NAME | del NAME)
sudo paqctl access edit       # Your own outbounds and rules (routing.yaml); access show; reload

# Maintenance
sudo paqctl backup            # Back up config, settings, bans and GFK certificates (keeps the newest 10)
sudo paqctl restore latest    # Restore (or a file name / number); current config is backed up first
sudo paqctl update            # Update the backend and the management script
sudo paqctl self-update       # Update only the management script
sudo paqctl cleanup           # Remove paqctl's old logs, temp files and backups (--journal to vacuum the journal)
sudo paqctl uninstall
```

`KCP_BLOCK` must match the peer's cipher. When unset, regeneration preserves the cipher already in `config.yaml`; new installs use `aes`. Profiles keep the cipher and log level. The Gaming profile switches `KCP_MODE` to `fast3` and choosing another profile brings the previous mode back; the other profiles never change the mode. Regenerating the config (`config set`, `rotate-key`, `import`) keeps the mode too. The Gaming profile uses windows of 512 packets and a 2 MiB stream buffer; the other profiles use 8192 packets and 8 MiB. `KCP_SMUXBUF` (default 64 MiB) is shared by all streams of a connection: keep it at least 8 times `KCP_STREAMBUF`, or a few paused downloads freeze every other stream on that connection. `KCP_SOCKBUF`, `KCP_SMUXBUF` and `KCP_STREAMBUF` are bytes (minimum 1024); KCP windows accept 1–32768 packets. Windows above 2048 need paqet v1.0.0-alpha.25 or newer on both ends: older versions send them in bursts and lose packets. An update keeps the values you already have, so to get the new speed run `sudo paqctl config set KCP_SNDWND=8192 KCP_RCVWND=8192 KCP_STREAMBUF=8388608 KCP_SMUXBUF=67108864` on both ends afterwards. For fast long-distance links with enough memory, `KCP_STREAMBUF=16777216 KCP_SMUXBUF=134217728` makes single downloads faster still. Keep MTU unchanged for the first test. `LOG_LEVEL` accepts `none`, `debug`, `info`, `warn`, `error` or `fatal`.

### Scripting & automation

Every command can run without a terminal:

- `-y` / `--yes` answers confirmation prompts (`rotate-key`, `restore`, `uninstall`, `update`, …).
- `--json` gives machine-readable output for `status`, `info`, `health`, `doctor`, `export`, `config show` and `ban list`.
- `--no-color` (or `NO_COLOR=1`) turns colours off; they are also off automatically when output is piped.
- Exit codes are meaningful: `0` success, `1` failure, `2` invalid usage. `health` and `doctor` exit `1` while any check fails.
- Commands that change state take a lock, so a running `update` and the watchdog never collide.

```bash
# Alert if the service is down
sudo paqctl status --json | jq -e .running >/dev/null || echo "paqctl is down"

# Rotate the key unattended and capture the new client string
sudo paqctl -y rotate-key && sudo paqctl export --json | jq -r .uri

# Configure a client from a string kept in a file
sudo paqctl import - < client-string.txt
```

> **Tip:** if something is not working, start with `sudo paqctl doctor`. It checks for drift (changed interface, IP or gateway MAC), MTU problems, port conflicts and missing firewall rules, and tells you the exact command to fix each one.

---

## Security Notes

- **Change default keys/auth codes** - Never use example values in production
- **Keep your VPS IP private** - Don't share it publicly
- **Use strong encryption keys** - At least 16 characters for Paqet
- **Keep software updated** - Run `sudo paqctl update` periodically
- **Keep the egress guard on** - It stops clients from reaching the server's own private networks and cloud metadata. Allow single services with `EGRESS_ALLOW` instead of turning it off (`EGRESS_GUARD=false`)

---

## FAQ

<details>
<summary><strong>Can I run both Paqet and GFK at the same time?</strong></summary>

**Yes!** They use different ports:
- Paqet: `127.0.0.1:1080`
- GFK: `127.0.0.1:14000`

This is useful as a backup - if one method gets blocked, switch to the other.
</details>

<details>
<summary><strong>Which VPS provider should I use?</strong></summary>

Any VPS outside your restricted region works. Popular choices:
- DigitalOcean
- Vultr
- Linode
- AWS Lightsail
- Hetzner

Choose a location close to you for better speed (but outside the firewall).
</details>

<details>
<summary><strong>Is this legal?</strong></summary>

This tool is for legitimate privacy and access needs. Laws vary by country. Use responsibly and check your local regulations.
</details>

<details>
<summary><strong>My connection is slow. How can I improve it?</strong></summary>

1. Choose a VPS closer to your location
2. Try the other method (Paqet vs GFK)
3. Check your VPS isn't overloaded
4. Make sure your local network is stable
</details>

<details>
<summary><strong>The server keeps disconnecting</strong></summary>

1. Run `sudo paqctl doctor` and check the server logs: `sudo paqctl logs --errors --no-follow`
2. Make sure your VPS has enough resources
3. Check if the port is blocked by your ISP
4. Try switching between Paqet and GFK
</details>

---

## 📖 Documentation & Guides

For detailed tutorials and related tools, visit SamNet:

- **[What Is a VPN — Complete Guide](https://www.samnet.dev/learn/everyday/what-is-vpn/)** — Understand VPNs, when you need one, and how to build your own with paqctl
- **[SOCKS5 Proxy Setup Guide](https://www.samnet.dev/learn/networking/socks5-proxy-setup/)** — Set up SOCKS5 proxies using SSH, Dante, or Docker
- **[WireGuard VPN Setup](https://www.samnet.dev/learn/cheatsheets/wireguard-setup/)** — Alternative VPN solution with SamNet-WG management tool
- **[3X-UI Panel Setup](https://www.samnet.dev/learn/networking/xui-setup/)** — VLESS, VMess, Reality, Trojan, and CDN configurations
- **[Cloudflare Setup Guide](https://www.samnet.dev/learn/networking/cloudflare-setup/)** — CDN configuration for hiding your server IP
- **[iptables Cheat Sheet](https://www.samnet.dev/learn/cheatsheets/iptables-guide/)** — Firewall rules for protecting your proxy server
- **[Server Hardening Guide](https://www.samnet.dev/learn/security/server-hardening/)** — Secure your VPS before deploying any proxy
- **[VPN Leak Test](https://www.samnet.dev/tools/vpn-leak-test/)** — Check if your proxy is actually hiding your IP

---

## Contributing

Issues and pull requests are welcome at:
https://github.com/SamNet-dev/paqctl

`paqctl.sh` is generated - edit the sources in `src/` and rebuild:

```
src/installer.sh        installer entry point  (src/installer/*.sh)
src/management.sh       the `paqctl` command   (src/management/*.sh)
src/lib/*.sh            code shared by both, written once
```

```bash
./build.sh            # regenerate paqctl.sh (commit it together with src/)
./build.sh --check    # what CI runs: fails if paqctl.sh is out of date
bats tests            # CLI tests
```

---

## License

AGPL-3.0 License - See [LICENSE](LICENSE) file.

---

## Acknowledgments

- [paqet](https://github.com/hanselime/paqet) - KCP over raw TCP packets with custom flags (original source)
- [paqetNG](https://github.com/AliRezaBeigy/paqetNG) - Android client for paqet
- [GFW-knocker](https://github.com/GFW-knocker/gfw_resist_tcp_proxy) - Violated TCP technique
- [aioquic](https://github.com/aiortc/aioquic) - QUIC protocol implementation
- [scapy](https://scapy.net/) - Packet manipulation library
- [kcptun](https://github.com/xtaci/kcptun) - KCP protocol inspiration

---

## Donate

If you find this project useful and want to support its development, you can donate here:

**[samnet.dev/donate](https://www.samnet.dev/donate/)**

---

---

# نسخه فارسی

## این چیست؟

پاکت‌کنترل یک ابزار مدیریت پروکسی برای دور زدن فایروال است. این ابزار به شما کمک می‌کند تا به سروری خارج از شبکه‌های محدود (مثل پشت فایروال بزرگ) متصل شوید و آزادانه به اینترنت دسترسی داشته باشید.

شما کامپوننت **سرور** را روی VPS و **کلاینت** را روی ویندوز/مک/لینوکس خود اجرا می‌کنید.

---

## دو روش

این ابزار از **دو روش مختلف** پشتیبانی می‌کند:

| | **Paqet** | **GFW-Knocker (GFK)** |
|---|---|---|
| **سختی** | آسان ⭐ | پیشرفته ⭐⭐⭐ |
| **مناسب برای** | اکثر شرایط | سانسور سنگین (GFW) |
| **پروکسی شما** | `127.0.0.1:1080` | `127.0.0.1:14000` |
| **تکنولوژی** | KCP روی raw socket | TCP نقض‌شده + تونل QUIC |
| **نیاز سرور** | فقط paqet | GFK + Xray |

### کدام را استفاده کنم؟

- اگر شبکه شما سانسور سنگین دارد (مثل ایران یا GFW چین): **ابتدا GFK را امتحان کنید**
- در غیر این صورت: **از Paqet استفاده کنید**

> **نکته:** می‌توانید هر دو را نصب کنید و یک بکاپ داشته باشید! از پورت‌های مختلف استفاده می‌کنند.

### فایروال کلاینت لینوکسی Paqet

بسته‌های خام Paqet به پشته TCP کرنل کلاینت لینوکسی هم می‌رسند و کرنل ممکن است در پاسخ بسته RST بفرستد که وضعیت NAT و فایروال را به هم می‌ریزد. در حال حاضر paqctl قوانین فایروال Paqet را فقط روی سرور تنظیم می‌کند؛ کلاینت‌های لینوکسی هم به قوانین محلی نیاز دارند. GFK فایروال کلاینت را جداگانه مدیریت می‌کند.

روی کلاینت لینوکسی Paqet، به جای placeholderها آی‌پی و پورت سرور Paqet خود را بگذارید:

```bash
sudo iptables -t raw -A PREROUTING -p tcp -s <SERVER_IP> --sport <SERVER_PORT> -j NOTRACK
sudo iptables -t raw -A OUTPUT -p tcp -d <SERVER_IP> --dport <SERVER_PORT> -j NOTRACK
sudo iptables -t mangle -A OUTPUT -p tcp -d <SERVER_IP> --dport <SERVER_PORT> --tcp-flags RST RST -j DROP
```

این قوانین پورت‌های محلی تصادفی و چند اتصال هم‌زمان Paqet را پوشش می‌دهند. برای IPv6 از `ip6tables` با آدرس IPv6 سرور استفاده کنید و قوانین را با ابزار مدیریت فایروال خود دائمی کنید. قوانین را فقط به مقصدی محدود کنید که مخصوص Paqet است. قوانین معمولی ACCEPT جلوی RSTهای کرنل را نمی‌گیرند.

---

## نحوه کار

### Paqet (ساده)

```
[Browser] --> [Paqet Client] --KCP/Raw TCP--> [Paqet Server] --SOCKS5--> [Internet]
                 127.0.0.1:1080              your.vps.ip
```

**نحوه دور زدن فایروال:**
1. از پروتکل KCP روی پکت‌های TCP خام با فلگ‌های سفارشی استفاده می‌کند
2. بسته‌ها را از طریق raw socket ارسال می‌کند که شناسایی آن‌ها سخت است
3. سیستم‌های DPI نمی‌توانند به راحتی آن را شناسایی کنند

### GFW-Knocker (پیشرفته)

```
[Browser] --> [GFK Client] --Violated TCP--> [GFK Server] --> [Xray] --> [Internet]
              (VIO+QUIC)                      (QUIC Tunnel)    (SOCKS5)
               127.0.0.1:14000                 your.vps.ip
```

**نحوه دور زدن فایروال:**
1. **TCP نقض‌شده**: بسته‌های TCP ارسال می‌کند که عمداً "خراب" هستند
2. **تونل QUIC**: درون این بسته‌ها، یک اتصال QUIC داده‌های واقعی را حمل می‌کند
3. **بکند Xray**: روی سرور، Xray سرویس SOCKS5 را ارائه می‌دهد

---

<details>
<summary><strong>اینجا کلیک کنید اگر می‌خواهید GFK را در کنار پنل Xray نصب کنید (3x-ui، Marzban و غیره) — شامل راه‌اندازی bridge سرور به سرور</strong></summary>

> **آموزش ویدیویی (فارسی):** [آموزش نصب GFK سرور به سرور با تنظیم outbound در پنل Xray — توسط متین](https://www.youtube.com/watch?v=BrONeIH8WPM)

اگر سرور خارج شما از قبل پنل Xray دارد (3x-ui، Marzban و غیره)، paqctl آن را تشخیص می‌دهد و در کنار آن کار می‌کند. پنل شما دست نخورده می‌ماند — paqctl فقط چیزهای لازم را اضافه می‌کند.

**رفتار paqctl هنگام تشخیص Xray:**

| سناریو | عملکرد paqctl |
|---|---|
| **Xray نصب نیست** | Xray با پروکسی SOCKS5 به صورت خودکار نصب می‌شود (نیازی به تنظیم نیست) |
| **پنل Xray در حال اجراست** | پنل را نگه می‌دارد، یک اینباند SOCKS5 روی پورت آزاد اضافه می‌کند (مثلاً 10443)، و یک مپینگ اضافی اضافه می‌شود |
| **Xray نصب شده ولی اجرا نمی‌شود** | SOCKS5 خودش را نصب می‌کند (مثل نصب جدید) |

وقتی پنل تشخیص داده می‌شود، paqctl **دو اتصال** به صورت خودکار می‌دهد:
- **مپینگ پنل** (`14000:443`) — برای ترافیک سرور به سرور (vmess/vless)
- **مپینگ SOCKS5** (`14001:10443`) — برای استفاده مستقیم از ویندوز/مک (بدون نیاز به v2rayN)

---

### روش A: سرور به سرور (پنل ایران به پنل خارج)

این روش برای وقتی است که روی **هر دو سرور** (ایران + خارج) پنل دارید و می‌خواهید اوتباند پنل ایران از تونل GFK عبور کند.

**۱. نصب paqctl روی سرور خارج (نقش server):**
```bash
curl -fsSL https://raw.githubusercontent.com/4H1R/paqctl/main/paqctl.sh | sudo bash
```
- نقش **server** را انتخاب کنید
- مپینگ پورت: `14000:443` (که `443` پورت اینباند پنل شماست)
- paqctl تشخیص می‌دهد Xray در حال اجراست و SOCKS5 را در کنار پنل اضافه می‌کند (مثلاً `14001:10443`)

**۲. نصب paqctl روی سرور ایران (نقش client):**
```bash
curl -fsSL https://raw.githubusercontent.com/4H1R/paqctl/main/paqctl.sh | sudo bash
```
- نقش **client** را انتخاب کنید
- **دقیقاً همان** مپینگ‌هایی که در خروجی سرور نمایش داده شد را استفاده کنید (مثلاً `14000:443,14001:10443`)
- همان کد احراز هویت سرور را استفاده کنید

**۳. اوتباند پنل ایران را تغییر دهید:**

در پنل ایران (3x-ui، Marzban و غیره)، اوتباندی که به سرور خارج متصل می‌شود را تغییر دهید:

**قبل** (اتصال مستقیم — توسط DPI مسدود می‌شود):
```json
{
  "tag": "vmess_out",
  "protocol": "vmess",
  "settings": {
    "vnext": [{
      "address": "IP_SERVER_KHAREJ",
      "port": 443,
      "users": [{"id": "your-uuid", "security": "auto"}]
    }]
  }
}
```

**بعد** (از طریق تونل GFK):
```json
{
  "tag": "vmess_out",
  "protocol": "vmess",
  "settings": {
    "vnext": [{
      "address": "127.0.0.1",
      "port": 14000,
      "users": [{"id": "your-uuid", "security": "auto"}]
    }]
  }
}
```

در 3x-ui: به **Xray Configs → Outbounds → Add Outbound** بروید (یا اوتباند موجود را ویرایش کنید):
- **Address**: `127.0.0.1`
- **Port**: `14000` (پورت VIO، نه پورت اصلی سرور)
- **Protocol/ID/encryption**: همان تنظیمات قبلی (از اینباند پنل خارج شما)
- **Security**: None (ترافیک قبلاً درون تونل GFK رمزگذاری شده)

> **UUID از کجا بیاورم؟** از پنل سرور خارج — به **Inbounds** بروید، اینباندی که می‌خواهید به آن متصل شوید را پیدا کنید و UUID/ID آن را کپی کنید. اگر قبلاً اوتباند کار می‌کرد، فقط address و port را تغییر دهید — بقیه تنظیمات همان می‌ماند.

**مسیر ترافیک:**
```
کاربر --> اینباند پنل ایران --> اوتباند پنل ایران (127.0.0.1:14000)
  --> GFK client (پورت VIO) --> تونل QUIC روی TCP نقض‌شده
  --> GFK server خارج --> 127.0.0.1:443 (اینباند پنل خارج) --> اینترنت
```

---

### روش B: کلاینت مستقیم (ویندوز/مک به سرور خارج)

این روش برای وقتی است که **سرور ایران ندارید** — مستقیماً از ویندوز یا مک خود به سرور خارج از طریق GFK متصل می‌شوید. paqctl به صورت خودکار یک پروکسی SOCKS5 اضافه می‌کند تا بتوانید به عنوان پروکسی مرورگر استفاده کنید.

**۱. نصب paqctl روی سرور خارج** (مثل بالا)

**۲. روی ویندوز/مک خود** کلاینت GFK را نصب کنید و از مپینگ SOCKS5 استفاده کنید:
- خروجی سرور چیزی شبیه این نشان می‌دهد: `Mappings: 14000:443,14001:10443`
- از `14001` به عنوان پورت پروکسی استفاده کنید — این SOCKS5 مستقیم است (نیازی به پنل/v2rayN نیست)
- پروکسی مرورگر یا سیستم را روی `SOCKS5 127.0.0.1:14001` تنظیم کنید

**مسیر ترافیک:**
```
مرورگر (SOCKS5 127.0.0.1:14001) --> GFK client
  --> تونل QUIC روی TCP نقض‌شده
  --> GFK server خارج --> 127.0.0.1:10443 (پروکسی SOCKS5) --> اینترنت
```

---

**چند پورت:** اگر پنل شما از چند پورت استفاده می‌کند، همه را مپ کنید:
```
14000:443,14001:8080,14002:2020
```
paqctl به صورت خودکار SOCKS5 را روی پورت آزاد بعدی اضافه و مپ می‌کند.

> **توجه:** پیام وضعیت "Firewall: VIO port blocked" (که با رنگ سبز نمایش داده می‌شود) **عادی و صحیح** است. این به معنای آن است که فایروال به درستی برای کار raw socket در GFK تنظیم شده است.

</details>

---

## 👥 امکانات جدید نسخه v1.4.0: کاربران و خروجی جداگانه برای هر کاربر

یک سرور paqet را با خانواده و دوستان به اشتراک بگذارید: هر نفر کلید خودش را دارد و شما تعیین می‌کنید ترافیک هر نفر از کجا از سرور خارج شود. ترافیک خودتان می‌تواند مستقیم خارج شود و دوستانتان از طریق VPN (مثلاً Proton) خارج شوند تا سایت‌ها آی‌پی سرور را برای آن‌ها نبینند.

- **🔑 یک کلید برای هر نفر**: `sudo paqctl user add sadra --outbound proton` یک کلید می‌سازد و رشته کلاینت را برای ارسال چاپ می‌کند. کلاینت‌ها نیازی به به‌روزرسانی ندارند و فقط از کلید خودشان استفاده می‌کنند. کلید سرور همچنان به عنوان کاربر `default` (مستقیم) کار می‌کند و کلاینت‌های فعلی تحت تاثیر قرار نمی‌گیرند.
- **🌐 خروجی VPN**: `sudo paqctl vpn add proton ~/wg-proton.conf` یک کانفیگ WireGuard (مثلاً از Proton) را با `Table = off` راه‌اندازی می‌کند: ترافیک خود سرور دست نمی‌خورد و فقط کاربرانی که به آن فرستاده‌اید از آن استفاده می‌کنند. اگر VPN قطع شود، اتصال آن‌ها برقرار نمی‌شود و از آی‌پی سرور نشت نمی‌کند.
- **🧭 قوانین**: `sudo paqctl access edit` فایل `routing.yaml` را برای خروجی‌های دلخواه (SOCKS5، HTTP، آی‌پی دوم) و قوانین بر اساس کاربر، دامنه، آی‌پی، پورت و TCP/UDP و همچنین redirect باز می‌کند ([مرجع](https://github.com/4H1R/paqet/blob/master/example/access.yaml.example)).
- **⚡ تغییرات زنده**: افزودن، حذف یا جابه‌جایی کاربران paqet را بدون قطع شدن بقیه دوباره بارگذاری می‌کند؛ نشست کاربر حذف‌شده فوراً بسته می‌شود. فقط اولین تغییر به حالت چندکاربره paqet را ریستارت می‌کند (حدود ۱۰ تا ۱۵ ثانیه).
- **🔒 نیاز به رمزنگاری `aes-128-gcm`** روی سرور و کلاینت‌ها (`sudo paqctl config set KCP_BLOCK=aes-128-gcm`)؛ تنها رمزی که تک‌تک بسته‌ها را احراز هویت می‌کند و تشخیص کاربران به همین وابسته است. همچنین نسخه‌ای از paqet با پشتیبانی چندکاربره لازم است (v1.0.0-alpha.22 یا جدیدتر)؛ تا وقتی کاربر وجود دارد `paqctl update` نسخه قدیمی‌تر را نصب نمی‌کند.

---

## 🔒 امکانات جدید نسخه v1.3.0: محافظ خروجی (Egress Guard)

سرور paqet به هر آدرسی که کلاینت بخواهد وصل می‌شود. تا کنون این شامل بخش خصوصی خود سرور هم بود: سرویس‌هایی که روی `127.0.0.1` گوش می‌دهند، شبکه‌های Docker و دیگر شبکه‌های خصوصی، و سرویس متادیتای ارائه‌دهنده ابری (`169.254.169.254`) که می‌تواند اطلاعات سرور و داده‌های راه‌اندازی مثل رمز عبور اولیه را برگرداند. هر کسی که کلید کلاینت را داشت به این‌ها دسترسی داشت.

- **🛡️ مسدود به صورت پیش‌فرض روی سرورهای paqet**: اتصال paqet به آدرس‌های loopback، خصوصی (RFC 1918)، CGNAT، link-local/متادیتا، multicast و رزروشده (IPv4 و IPv6) فوراً رد می‌شود. ترافیک عادی اینترنت، DNS، پورت‌هایی که منتشر کرده‌اید (مثلاً `-p` در Docker) و آی‌پی عمومی خود سرور تحت تاثیر نیستند و برنامه‌های دیگر سرور هم همین‌طور.
- **✅ اجازه دادن به آنچه لازم دارید**: اگر کلاینتی در حالت forward به سرویسی روی خود سرور وصل می‌شود (مثلاً پنل Xray محلی)، دقیقاً همان را مجاز کنید: `sudo paqctl config set EGRESS_ALLOW="127.0.0.1:80"`. تغییرات بلافاصله و بدون ریستارت اعمال می‌شوند.
- **🩺 قابل مشاهده**: `paqctl status`، `health` و منوی فایروال وضعیت محافظ را نشان می‌دهند؛ `paqctl doctor` کارکرد آن را آزمایش می‌کند و مقصدهای خصوصی ردشده در ۲۴ ساعت گذشته را فهرست می‌کند.
- **🔁 به‌روزرسانی آن را بدون ریستارت نصب می‌کند**؛ نشست‌های فعلی کلاینت‌ها قطع نمی‌شوند.

---

## 🧰 امکانات جدید نسخه v1.2.0: خط فرمان بهتر

- **🩺 دستور `paqctl doctor`**: بررسی سلامت به همراه راه‌حل دقیق برای هر مشکل (تغییر اینترفیس، آی‌پی یا MAC گیت‌وی، MTU، تداخل پورت، قوانین فایروال گم‌شده و ناهماهنگی کانفیگ). با `doctor --fix` راه‌حل‌های امن به صورت خودکار اعمال می‌شوند.
- **🧪 دستور `paqctl test`**: ارسال یک درخواست واقعی از داخل تانل روی کلاینت و نمایش آی‌پی خروجی، موقعیت و زمان پاسخ.
- **⚙️ دستورات `paqctl config show | set | edit`**: نمایش تنظیمات با کلیدهای مخفی‌شده، تغییر بدون منو (`config set LISTEN_PORT=9443`) یا ویرایش `config.yaml` همراه با بررسی صحت. تغییر تنظیمات دیگر تنظیمات بهینه‌سازی KCP را پاک نمی‌کند.
- **🤖 مناسب اسکریپت‌نویسی**: گزینه `-y` برای تاییدها، خروجی `--json`، گزینه `--no-color`، کدهای خروج معنادار و قفل برای جلوگیری از تداخل دستورات همزمان (مثلاً `update` و واچ‌داگ).
- **🛡️ مسدودسازی مطمئن آی‌پی**: پشتیبانی از IPv4، IPv6 و رنج CIDR؛ قوانین برچسب‌دار که بعد از ریستارت و ریبوت باقی می‌مانند؛ `ban list` فقط آی‌پی‌های مسدودشده توسط paqctl را نشان می‌دهد؛ هشدار پیش از مسدود کردن آی‌پی نشست SSH خودتان.
- **🔑 تغییر امن‌تر کلید**: ابتدا پشتیبان می‌گیرد، اکنون `config.yaml` را واقعاً به‌روز می‌کند (قبلاً کلید در آن تغییر نمی‌کرد)، سرویس را ریستارت می‌کند و رشته جدید کلاینت را نمایش می‌دهد.
- **📤 خروجی و ورودی کانفیگ**: گزینه‌های `export --ip` و `--qr`، هشدار محرمانه بودن رشته، `import '<رشته>'` یا `import -` از ورودی استاندارد، با بررسی صحت همه فیلدها.
- **💾 پشتیبان‌گیری و بازگردانی**: شامل گواهی‌های GFK و آی‌پی‌های مسدود، نگهداری ۱۰ نسخه آخر، `restore latest` بدون سوال و گرفتن پشتیبان ایمنی قبل از بازگردانی.
- **🧹 پاکسازی فقط فایل‌های paqctl**: دیگر کش کل سیستم پاک نمی‌شود؛ پاکسازی ژورنال مشترک سیستم اختیاری است (`--journal`).
- **❓ راهنمای کامل**: همه دستورات در `paqctl help`، جزئیات و مثال‌ها با `paqctl help <دستور>`، پیشنهاد دستور درست هنگام اشتباه تایپی و نصب تکمیل خودکار bash.
- **🔁 دستورات `enable`/`disable` روی OpenRC و SysVinit**، گزینه‌های `logs` (`-n`، `--since`، `--errors`، `--backend`، `--no-follow`) و `self-update` برای به‌روزرسانی فقط اسکریپت مدیریت.

---

## 🚀 امکانات جدید نسخه v1.1.0: راه‌اندازی آسان، بهینه‌سازی هوشمند و حالت توربو

در نسخه v1.1.0، نصب و پیکربندی paqctl ساده‌تر از همیشه شده و ابزارهای قدرتمندی برای بهینه‌سازی سرعت و پایداری اضافه شده است:

- **⚡ نصب ساده با ۲ گزینه کاربردی**: در هنگام راه‌اندازی روی لینوکس و ویندوز، می‌توانید بین **حالت SOCKS5 Proxy** (پروکسی پیش‌فرض و همه‌کاره برای مرورگر و تلگرام) یا **حالت Direct Port Forwarding** (فوروارد مستقیم ترافیک TCP/UDP بدون سربار SOCKS برای پنل‌ها و تانل‌ها) انتخاب کنید.
- **🎛️ پروفایل‌های بهینه‌سازی عملکرد (Performance Profiles)**: بر اساس کیفیت شبکه و نوع اینترنت خود، از ۴ پروفایل آماده استفاده کنید:
  - **استاندارد / متعادل (Standard)**: تنظیمات هوشمند برای استفاده روزمره و وب‌گردی.
  - **ضد پکت‌لاس و محدودیت شدید (High-Loss)**: بهینه‌شده برای شبکه‌های با محدودیت بالا، فیلترینگ شدید و اختلال.
  - **پهنای باند بالا / تانل CDN (High-Throughput)**: افزایش کانکشن‌های همزمان و بافرها برای تانل‌های CDN و فیبر نوری.
  - **پینگ پایین / گیمینگ و تماس (Gaming & VOIP)**: حالت `fast3` در KCP (سریع‌ترین ارسال مجدد) و پنجره‌های کوچک برای بازی‌های آنلاین و مکالمات صوتی؛ پردازنده و پهنای باند بیشتری مصرف می‌کند.
- **🚀 حالت توربو سیستم‌عامل (OS Turbo Mode)**: بهینه‌سازی یک-کلیک هسته لینوکس و ویندوز (`sudo paqctl turbo` یا گزینه `o` در منو). فعال‌سازی الگوریتم **TCP BBR**، افزایش بافر سوکت‌ها تا **۳۲ مگابایت** و بهینه‌سازی پارامترهای شبکه.
- **🛡️ واچ‌داگ خودکار و ریکاوری بدون قطعی (Watchdog)**: پایش دائمی سلامت اتصال (`sudo paqctl watchdog` یا گزینه `w` در منو). با ایجاد سرویس بک‌گراند (systemd در لینوکس و Task Scheduler در ویندوز)، وضعیت تانل را هر ۱ دقیقه بررسی کرده و در صورت بروز اختلال، اتصال را به صورت خودکار بازیابی می‌کند.
- **⚡ تشخیص هوشمند و همگام‌سازی خودکار MTU (Auto-Sync Min-MTU)**: محاسبه خودکار اندازه بسته با حاشیه امنیت ۱۵۰ بایت و گنجاندن عدد MTU سرور داخل لینک‌های اشتراک‌گذاری `paqet://`. هنگام ایمپورت در سمت کلاینت یا سرور داخلی، مکانیزم هوشمند **`min(Local_MTU, Server_MTU)`** مانع از هرگونه اورفلو، ارور `Message too large` در سطح کرنل و کرش اتصال می‌شود.
- **🖥️ ساخت شورت‌کات دسکتاپ و اتصال خودکار در ویندوز**: ایجاد شورت‌کات دسکتاپ و فعال‌سازی قابلیت اتصال خودکار از طریق منوی کلاینت ویندوز.

---

## شروع سریع

### ۱. راه‌اندازی سرور (VPS لینوکس)

این دستور را روی VPS خود اجرا کنید (نیاز به root دارد):

```bash
curl -fsSL https://raw.githubusercontent.com/4H1R/paqctl/main/paqctl.sh | sudo bash
```

سپس منوی تعاملی را باز کنید:

```bash
sudo paqctl menu
```

بعد از راه‌اندازی، اطلاعات اتصال را دریافت کنید:

```bash
sudo paqctl info
```

این دستور **آی‌پی سرور**، **پورت** و **کلید/کد احراز هویت** را نشان می‌دهد.

---

### ۲. راه‌اندازی کلاینت

<details>
<summary><h3>🪟 راه‌اندازی کلاینت ویندوز (کلیک کنید)</h3></summary>

## راهنمای کامل کلاینت ویندوز

### پیش‌نیازها

- ویندوز ۱۰ یا ۱۱
- دسترسی Administrator
- اطلاعات اتصال سرور (از دستور `paqctl info` روی سرور)

---

## 🚀 روش آسان (پیشنهادی) - استفاده از فایل‌های .bat

ساده‌ترین روش - فقط دانلود کنید، دوبار کلیک کنید و وصل شوید!

### مرحله ۱: دانلود

1. بروید به: https://github.com/4H1R/paqctl
2. روی دکمه سبز **"Code"** کلیک کنید → **"Download ZIP"**
3. فایل ZIP را در هر جایی استخراج کنید (مثلاً دسکتاپ)
4. وارد پوشه `windows` شوید

### مرحله ۲: نصب پروتکل

دو تا فایل `.bat` می‌بینید:
- `Paqet-Client.bat` - برای پروتکل Paqet (ساده، پیشنهادی)
- `GFK-Client.bat` - برای پروتکل GFW-knocker (پیشرفته)

روی فایل `.bat` مورد نظر **راست‌کلیک** کنید → **"Run as administrator"**

اجرای اول Npcap را نصب می‌کند (برای raw socket لازم است). مراحل نصب را دنبال کنید.

### مرحله ۳: پیکربندی و اتصال

بعد از نصب، اسکریپت اطلاعات سرور را می‌خواهد:
- **Paqet:** آدرس سرور (مثلاً `1.2.3.4:8443`) و کلید رمزنگاری
- **GFK:** آی‌پی سرور و کد احراز هویت

مقادیر را از سرور وارد کنید (بعد از نصب سرور نشان داده می‌شود یا با `paqctl info`).

وقتی تنظیم شد، **Connect** را بزنید و تمام!

### مرحله ۴: استفاده از پروکسی

مرورگر را روی پروکسی SOCKS5 تنظیم کنید:
- **Paqet:** `127.0.0.1:1080`
- **GFK:** `127.0.0.1:14000`

برای قطع اتصال، `Ctrl+C` را در پنجره فشار دهید.

---

## 💻 روش پیشرفته - اسکریپت PowerShell

برای کنترل بیشتر، از منوی تعاملی PowerShell استفاده کنید.

### مرحله ۱: باز کردن PowerShell با دسترسی Administrator

1. کلید `Win + S` را فشار دهید، تایپ کنید `PowerShell`
2. روی "Windows PowerShell" راست‌کلیک → **"Run as administrator"**
3. روی "Yes" در پنجره UAC کلیک کنید

### مرحله ۲: اجرای اسکریپت

**گزینه A: یک خطی (خودکار دانلود و اجرا می‌کند)**
```powershell
irm https://raw.githubusercontent.com/4H1R/paqctl/main/windows/paqet-client.ps1 | iex
```

**گزینه B: اول دانلود، بعد اجرا**
```powershell
git clone https://github.com/4H1R/paqctl.git
cd paqctl\windows
.\paqet-client.ps1
```

### مرحله ۳: استفاده از منو

منوی تعاملی امکان این کارها را می‌دهد:
1. نصب paqet یا GFK
2. پیکربندی اتصال
3. شروع/توقف کلاینت
4. بررسی وضعیت

> **نکته:** اگر خطای "Running scripts is disabled" دیدید، این را یک بار اجرا کنید:
> ```powershell
> Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
> ```

---

### مرحله ۵: اجرای کلاینت

**روش ۱: دوبار کلیک (آسان‌تر)**
- روی فایل `Paqet-Client.bat` دوبار کلیک کنید
- به صورت خودکار با دسترسی Administrator اجرا می‌شود

**روش ۲: از PowerShell**
```powershell
.\paqet-client.ps1
```

یک منوی تعاملی خواهید دید:

```
===============================================
  PAQET/GFK CLIENT MANAGER (v1.1.0)
===============================================

  1. Install paqet        (ساده، SOCKS5 همه‌کاره)
  2. Install GFW-knocker  (پیشرفته، برای DPI سنگین)
  3. Configure connection
  4. Start client
  5. Stop client
  6. Show status
  7. Test server connection (Ping)
  8. Update paqet
  9. About (how it works)
  10. Test DNS Leak & Proxy Routing
  11. Speed & Bandwidth Test
  12. Export / Import Config String
  13. System Cleanup & Cache Flush
  14. Performance & KCP Tuning Menu (v1.1.0)
  15. Desktop Shortcut & Auto-Reconnect Setup
  0. Exit

  Select option:
```

---

### مرحله ۶: نصب بکند انتخابی

> **نکته:** برای تجربه روان‌تر، ابتدا [Npcap](https://npcap.com/#download) را جداگانه دانلود و نصب کنید.

#### برای Paqet (توصیه‌شده):

1. کلید `1` را بزنید و Enter
2. اسکریپت موارد زیر را انجام می‌دهد:
   - دانلود و نصب **Npcap**
   - دانلود **باینری paqet**
3. وقتی نصب‌کننده Npcap باز شد:
   - روی "I Agree" کلیک کنید
   - روی "Install" کلیک کنید
   - روی "Finish" کلیک کنید

#### برای GFK (اگر Paqet مسدود است):

1. کلید `2` را بزنید و Enter
2. اسکریپت موارد زیر را انجام می‌دهد:
   - نصب **Npcap**
   - نصب **Python 3.10+**
   - نصب پکیج‌های Python

---

### مرحله ۷: پیکربندی اتصال

1. کلید `3` را بزنید و Enter
2. اطلاعات سرور خود را وارد کنید:

**برای Paqet:**
```
Server address: <آی‌پی:پورت سرور>
Encryption key: <کلید از سرور>
```

**برای GFK:**
```
Server IP: <آی‌پی سرور>
Auth code: <کد احراز هویت از سرور>
```

---

### مرحله ۸: شروع کلاینت

1. کلید `4` را بزنید و Enter
2. کلاینت شروع به کار می‌کند
3. این پنجره را باز نگه دارید

---

### مرحله ۹: پیکربندی مرورگر

**آدرس پروکسی شما:**
- **Paqet:** `127.0.0.1:1080` (SOCKS5)
- **GFK:** `127.0.0.1:14000` (SOCKS5)

#### Firefox (توصیه‌شده):
1. Firefox را باز کنید
2. بروید به Settings → General → Network Settings → Settings...
3. "Manual proxy configuration" را انتخاب کنید
4. در "SOCKS Host": `127.0.0.1`
5. Port: `1080` (برای Paqet) یا `14000` (برای GFK)
6. "SOCKS v5" را انتخاب کنید
7. "Proxy DNS when using SOCKS v5" را تیک بزنید ← **مهم!**
8. روی OK کلیک کنید

#### Chrome:
1. افزونه "SwitchyOmega" را نصب کنید
2. یک پروفایل جدید بسازید
3. پروکسی SOCKS5 را تنظیم کنید: `127.0.0.1:1080` یا `127.0.0.1:14000`
4. پروفایل را فعال کنید

---

### مرحله ۱۰: تست اتصال

1. مرورگر خود را باز کنید
2. بروید به: https://whatismyipaddress.com
3. آی‌پی شما باید **آی‌پی VPS** را نشان دهد
4. سایت‌های مسدود را امتحان کنید

---

### متوقف کردن کلاینت

- در پنجره PowerShell کلید `Ctrl+C` را بزنید، یا
- اسکریپت را دوباره اجرا کنید و گزینه `5` را انتخاب کنید

---

### رفع مشکلات

<details>
<summary><strong>خطای "اجرای اسکریپت غیرفعال است"</strong></summary>

ابتدا این دستور را اجرا کنید:
```powershell
Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser
```
</details>

<details>
<summary><strong>"نیاز به دسترسی Administrator"</strong></summary>

باید PowerShell را به عنوان Administrator اجرا کنید. روی PowerShell راست‌کلیک کنید و "Run as administrator" را انتخاب کنید.
</details>

<details>
<summary><strong>نصب Npcap ناموفق است</strong></summary>

1. به صورت دستی از https://npcap.com دانلود کنید
2. نصب‌کننده را به عنوان Administrator اجرا کنید
3. مطمئن شوید "WinPcap API-compatible Mode" تیک خورده است
4. کامپیوتر را ریستارت کنید
</details>

<details>
<summary><strong>اتصال timeout می‌شود</strong></summary>

1. مطمئن شوید سرور در حال اجرا است
2. بررسی کنید که فایروال VPS پورت را اجازه می‌دهد
3. روش دیگر را امتحان کنید
</details>

<details>
<summary><strong>GFK: "MAC گیت‌وی پیدا نشد"</strong></summary>

1. Command Prompt را باز کنید
2. اجرا کنید: `arp -a`
3. آی‌پی گیت‌وی خود را پیدا کنید (معمولاً 192.168.1.1)
4. آدرس MAC کنار آن را کپی کنید
5. وقتی اسکریپت پرسید آن را وارد کنید
</details>

</details>

---

<details>
<summary><h3>🍎 راه‌اندازی کلاینت مک (کلیک کنید)</h3></summary>

## راهنمای کامل کلاینت macOS

macOS نیاز به راه‌اندازی دستی دارد.

### پیش‌نیازها

- macOS 10.15 یا جدیدتر
- دسترسی Administrator (برای sudo)
- Homebrew (توصیه‌شده)
- اطلاعات اتصال سرور

---

### گزینه A: Paqet روی macOS

#### مرحله ۱: نصب Homebrew

```bash
/bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
```

#### مرحله ۲: دانلود باینری Paqet

```bash
mkdir -p ~/paqet && cd ~/paqet

# برای Intel Mac:
curl -LO https://github.com/4H1R/paqet/releases/download/v1.0.0-alpha.21-a1/paqet-darwin-amd64-v1.0.0-alpha.21-a1.tar.gz
tar -xzf paqet-darwin-amd64-v1.0.0-alpha.20.tar.gz

# برای Apple Silicon (M1/M2/M3):
# curl -LO https://github.com/4H1R/paqet/releases/download/v1.0.0-alpha.21-a1/paqet-darwin-arm64-v1.0.0-alpha.21-a1.tar.gz
# tar -xzf paqet-darwin-arm64-v1.0.0-alpha.20.tar.gz

chmod +x paqet_darwin_amd64
```

#### مرحله ۳: ایجاد فایل پیکربندی

```bash
cat > ~/paqet/config.yaml << 'EOF'
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "en0"  # اینترفیس شبکه (ifconfig برای پیدا کردن)
  ipv4:
    addr: "YOUR_LOCAL_IP:0"  # IP محلی شما، مثلا 192.168.1.100:0
    router_mac: "YOUR_ROUTER_MAC"  # MAC روتر (arp -a | grep gateway)

server:
  addr: "YOUR_SERVER_IP:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "YOUR_SECRET_KEY"
EOF
```

مقادیر زیر را جایگزین کنید:
- `YOUR_LOCAL_IP`: با `ifconfig en0 | grep inet` پیدا کنید
- `YOUR_ROUTER_MAC`: با `arp -a | grep gateway` پیدا کنید
- `YOUR_SERVER_IP` و `YOUR_SECRET_KEY`: از ادمین سرور بگیرید

> **نکته:** از `paqctl` برای تنظیم خودکار استفاده کنید - مقادیر شبکه را خودش تشخیص می‌دهد.

#### مرحله ۴: اجرای Paqet

```bash
sudo ~/paqet/paqet_darwin_amd64 run -c ~/paqet/config.yaml
# یا برای Apple Silicon:
sudo ~/paqet/paqet_darwin_arm64 run -c ~/paqet/config.yaml
```

پروکسی SOCKS5 شما اکنون در `127.0.0.1:1080` است.

---

### گزینه B: GFK روی macOS

#### مرحله ۱: نصب Python

```bash
brew install python@3.11
```

#### مرحله ۲: کلون مخزن

```bash
git clone https://github.com/4H1R/paqctl.git
cd paqctl/gfk/client
```

#### مرحله ۳: نصب وابستگی‌ها

```bash
pip3 install scapy aioquic
```

#### مرحله ۴: ایجاد parameters.py

فایل `parameters.py` را با اطلاعات سرور خود بسازید (مشابه بخش انگلیسی بالا).

#### مرحله ۵: اجرا

```bash
sudo python3 mainclient.py
```

پروکسی در `127.0.0.1:14000` است.

---

### پیکربندی macOS برای استفاده از پروکسی

1. **System Preferences** → **Network** را باز کنید
2. اتصال خود را انتخاب کنید
3. **Advanced** → **Proxies** را کلیک کنید
4. **SOCKS Proxy** را تیک بزنید
5. Server: `127.0.0.1`
6. Port: `1080` یا `14000`
7. **OK** → **Apply**

</details>

---

<details>
<summary><h3>🐧 راه‌اندازی کلاینت لینوکس (کلیک کنید)</h3></summary>

## راهنمای کامل کلاینت لینوکس

### گزینه A: Paqet

```bash
# دانلود paqet
mkdir -p ~/paqet && cd ~/paqet
curl -LO https://github.com/4H1R/paqet/releases/download/v1.0.0-alpha.21-a1/paqet-linux-amd64-v1.0.0-alpha.21-a1.tar.gz
tar -xzf paqet-linux-amd64-v1.0.0-alpha.20.tar.gz
chmod +x paqet_linux_amd64

# ایجاد config
cat > config.yaml << 'EOF'
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "eth0"  # اینترفیس شبکه (ip link show)
  ipv4:
    addr: "YOUR_LOCAL_IP:0"  # IP محلی شما، مثلا 192.168.1.100:0
    router_mac: "YOUR_ROUTER_MAC"  # MAC روتر (ip neigh | grep default)

server:
  addr: "YOUR_SERVER_IP:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "YOUR_SECRET_KEY"
EOF

# اجرا (نیاز به root)
sudo ./paqet_linux_amd64 run -c config.yaml
```

> **نکته:** از `paqctl` برای تنظیم خودکار استفاده کنید - مقادیر شبکه را خودش تشخیص می‌دهد.

### گزینه B: GFK

```bash
# نصب وابستگی‌ها
sudo apt install python3 python3-pip  # Debian/Ubuntu
pip3 install scapy aioquic

# کلون و پیکربندی
git clone https://github.com/4H1R/paqctl.git
cd paqctl/gfk/client

# ایجاد parameters.py (مشابه بخش macOS)
# سپس اجرا:
sudo python3 mainclient.py
```

### پیکربندی مرورگر

Firefox: Settings → Network Settings → Manual proxy → SOCKS5 `127.0.0.1:1080` یا `127.0.0.1:14000`

</details>

---

<details>
<summary><h3>📦 نصب آفلاین/دستی - اگر GitHub مسدود است (کلیک کنید)</h3></summary>

## نصب آفلاین/دستی

نمی‌توانید از GitHub دانلود کنید؟ (مثلاً پشت فایروال در ایران، چین و غیره)

مشکلی نیست! Paqet فقط **یک فایل کوچک** (~۸ مگابایت) است. از جای دیگر دانلود کنید و کپی کنید.

---

### مرحله ۱: اول اطلاعات سرور را بگیرید

روی **سرور** (VPS)، این دستور را بزنید:
```bash
sudo paqctl info
```

این ۳ چیز را یادداشت کنید:
```
آی‌پی سرور:    _______________  (مثلاً 185.1.2.3)
پورت:         _______________  (مثلاً 8443)
کلید:          _______________  (مثلاً mySecretKey123)
```

---

### مرحله ۲: دانلود باینری paqet

این کار را روی دستگاهی انجام دهید که به GitHub دسترسی دارد (VPS شما، کامپیوتر دوست، VPN و غیره)

**بروید به:** https://github.com/4H1R/paqet/releases

> **نکته:** آخرین نسخه را چک کنید. مثال‌های زیر از v1.0.0-alpha.20 استفاده می‌کنند - اگر جدیدتر موجود است آن را بگیرید.

**فایل مناسب سیستم کلاینت خود را دانلود کنید:**

| سیستم کلاینت شما | این فایل را دانلود کنید |
|-----------------|----------------------|
| ویندوز | `paqet-windows-amd64-v1.0.0-alpha.20.zip` |
| لینوکس (اکثر کامپیوترها) | `paqet-linux-amd64-v1.0.0-alpha.20.tar.gz` |
| لینوکس (Raspberry Pi 3/4/5, ARM 64-bit) | `paqet-linux-arm64-v1.0.0-alpha.20.tar.gz` |
| لینوکس (Raspberry Pi 2, ARM 32-bit) | `paqet-linux-arm32-v1.0.0-alpha.20.tar.gz` |
| مک (Intel) | `paqet-darwin-amd64-v1.0.0-alpha.20.tar.gz` |
| مک (M1/M2/M3) | `paqet-darwin-arm64-v1.0.0-alpha.20.tar.gz` |

---

### مرحله ۳: استخراج باینری

**در لینوکس/مک:**
```bash
tar -xzf paqet-linux-amd64-v1.0.0-alpha.20.tar.gz
mv paqet_linux_amd64 paqet
chmod +x paqet
```

**در ویندوز:**
- روی فایل ZIP راست‌کلیک کنید ← "Extract All"
- فایل `paqet.exe` را خواهید داشت

---

### مرحله ۴: انتقال به دستگاه کلاینت

یک روش را انتخاب کنید:

**روش A - SCP (اگر روی VPS دانلود کردید):**
```bash
# این را روی VPS خود اجرا کنید
scp paqet user@CLIENT_IP:/home/user/paqet
```

**روش B - فلش USB:**
1. فایل `paqet` (یا `paqet.exe`) را به USB کپی کنید
2. USB را به دستگاه کلاینت وصل کنید
3. فایل را به یک پوشه کپی کنید (مثلاً `C:\paqet\` در ویندوز یا `~/paqet/` در لینوکس)

**روش C - SFTP/FileZilla:**
1. به دستگاه کلاینت متصل شوید
2. فایل `paqet` را آپلود کنید

---

### مرحله ۵: ساخت فایل کانفیگ

روی **دستگاه کلاینت**، یک فایل به نام `config.yaml` در همان پوشه‌ای که paqet است بسازید.

**اول اطلاعات شبکه خود را پیدا کنید:**

| سیستم‌عامل | پیدا کردن IP محلی | پیدا کردن MAC روتر |
|-----------|------------------|-------------------|
| لینوکس | `ip addr` یا `hostname -I` | `ip neigh \| grep default` |
| مک | `ifconfig en0 \| grep inet` | `arp -a \| grep gateway` |
| ویندوز | `ipconfig` | `arp -a` (دنبال IP گیت‌وی بگردید) |

**این را کپی کنید و مقادیر خود را بگذارید:**

```yaml
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "eth0"  # لینوکس: eth0/wlan0، مک: en0، ویندوز: نکته پایین را ببینید
  ipv4:
    addr: "YOUR_LOCAL_IP:0"       # مثلاً 192.168.1.100:0
    router_mac: "YOUR_ROUTER_MAC" # مثلاً aa:bb:cc:dd:ee:ff

server:
  addr: "YOUR_SERVER_IP:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "YOUR_SECRET_KEY"
```

> **نکته ویندوز:** مقدار `interface: ""` را خالی بگذارید - paqet خودش تشخیص می‌دهد. یا نام اینترفیس را در Network Connections پیدا کنید.

**مثال با مقادیر واقعی:**
```yaml
role: "client"

log:
  level: "info"

socks5:
  - listen: "127.0.0.1:1080"

network:
  interface: "eth0"
  ipv4:
    addr: "192.168.1.100:0"
    router_mac: "aa:bb:cc:dd:ee:ff"

server:
  addr: "185.1.2.3:8443"

transport:
  protocol: "kcp"
  kcp:
    mode: "fast"
    key: "mySecretKey123"
```

---

### مرحله ۶: اجرای paqet

**لینوکس/مک:**
```bash
cd ~/paqet              # به پوشه paqet بروید
sudo ./paqet run -c config.yaml
```

**ویندوز (باید به عنوان Administrator اجرا شود):**
1. Command Prompt را به عنوان Administrator باز کنید
2. اجرا کنید:
```cmd
cd C:\paqet
paqet.exe run -c config.yaml
```

باید این را ببینید:
```
[INFO] Starting paqet client...
[INFO] Connecting to server...
[INFO] SOCKS5 proxy listening on 127.0.0.1:1080
```

---

### مرحله ۷: پیکربندی مرورگر

**فایرفاکس:**
1. Settings ← Network Settings ← Settings...
2. "Manual proxy configuration" را انتخاب کنید
3. SOCKS Host: `127.0.0.1`  Port: `1080`
4. "SOCKS v5" را انتخاب کنید
5. تیک "Proxy DNS when using SOCKS v5" را بزنید
6. OK کنید

**کروم (از system proxy یا افزونه SwitchyOmega استفاده کنید)**

---

### مرحله ۸: تست کنید!

1. بروید به https://whatismyipaddress.com
2. آی‌پی شما باید **آی‌پی VPS** باشد، نه آی‌پی واقعی شما
3. سایت‌های مسدود را امتحان کنید

---

### عیب‌یابی

**"Connection refused" یا تایم‌اوت:**
- چک کنید سرور اجرا باشد: `sudo paqctl status` روی VPS
- چک کنید IP/پورت/کلید در config.yaml درست باشد
- چک کنید فایروال VPS پورت را اجازه دهد

**"Permission denied":**
- لینوکس/مک: باید با `sudo` اجرا شود
- ویندوز: باید به عنوان Administrator اجرا شود

**برای توقف paqet:**
- در ترمینال `Ctrl+C` بزنید

</details>

---

## مدیریت سرور

بعد از نصب روی VPS از دستورات زیر استفاده کنید. فهرست کامل با `paqctl help` و جزئیات هر دستور با `paqctl help <دستور>` نمایش داده می‌شود. تکمیل خودکار (Tab) برای bash به صورت خودکار نصب می‌شود.

```bash
# منوی تعاملی
sudo paqctl menu

# سرویس
sudo paqctl status            # بررسی وضعیت (برای اسکریپت: --json)
sudo paqctl start | stop | restart
sudo paqctl start-all         # اجرای همه بک‌اندهای نصب‌شده (توقف: stop-all)
sudo paqctl enable            # اجرای خودکار هنگام بوت (systemd، OpenRC یا SysVinit)؛ غیرفعال: disable
sudo paqctl watchdog enable   # واچ‌داگ خودکار (disable | status)
sudo paqctl info              # اطلاعات اتصال و رشته اشتراک‌گذاری کلاینت

# عیب‌یابی
sudo paqctl health            # بررسی سلامت (در صورت خطا کد خروج ۱)
sudo paqctl doctor            # بررسی سلامت به همراه راه‌حل پیشنهادی برای هر مشکل
sudo paqctl doctor --fix      # ...و اعمال خودکار راه‌حل‌های امن (فایروال، کانفیگ، اجرا، بوت)
sudo paqctl test              # روی کلاینت: ارسال درخواست واقعی از داخل تانل و نمایش آی‌پی خروجی
sudo paqctl logs              # لاگ‌ها؛ گزینه‌ها: -n 200 --no-follow --errors --since "1 hour ago" --backend gfk
sudo paqctl monitor           # مانیتورینگ کاربران فعال و آی‌پی‌های متصل
sudo paqctl speedtest         # تست سرعت و پهنای باند سرور
sudo paqctl routing           # بررسی نشت DNS و وضعیت روتینگ

# پیکربندی
sudo paqctl config            # ویزارد تعاملی
sudo paqctl config show       # نمایش تنظیمات (کلیدها مخفی؛ برای نمایش: --reveal)
sudo paqctl config set LISTEN_PORT=9443 KCP_MTU=1200   # تغییر تنظیمات، ساخت مجدد کانفیگ و ریستارت
sudo paqctl config set KCP_BLOCK=aes-128-gcm KCP_SNDWND=8192 KCP_RCVWND=8192 KCP_SMUXBUF=67108864 KCP_STREAMBUF=8388608 KCP_SOCKBUF=16777216 LOG_LEVEL=warn
sudo paqctl config edit       # ویرایش config.yaml با ویرایشگر (قبل از اعمال بررسی می‌شود)
sudo paqctl export            # رشته اشتراک‌گذاری paqet://... یا gfk://... (گزینه‌ها: --ip و --qr)
sudo paqctl import '<رشته>'   # وارد کردن رشته کانفیگ (یا: paqctl import - < file)
sudo paqctl rotate-key        # کلید / کد احراز هویت جدید، ریستارت و نمایش رشته جدید کلاینت
sudo paqctl tune              # پروفایل‌های بهینه‌سازی KCP (استاندارد، ضد-پکت‌لاس، CDN، گیمینگ)
sudo paqctl turbo             # حالت توربو هسته (BBR و بافر بزرگ‌تر)؛ برای لغو: turbo-off

# امنیت
sudo paqctl ban 203.0.113.7   # مسدودسازی آی‌پی یا رنج (IPv4/IPv6/CIDR)؛ بعد از ریستارت و ریبوت باقی می‌ماند
sudo paqctl unban 203.0.113.7
sudo paqctl ban list
sudo paqctl firewall          # نمایش / اعمال مجدد قوانین فایروال paqctl
sudo paqctl config set EGRESS_ALLOW="127.0.0.1:80"   # اجازه دسترسی کلاینت‌ها به یک سرویس محلی (محافظ خروجی)

# نگهداری
sudo paqctl backup            # پشتیبان از کانفیگ، تنظیمات، آی‌پی‌های مسدود و گواهی‌های GFK (۱۰ نسخه آخر نگه داشته می‌شود)
sudo paqctl restore latest    # بازگردانی (یا نام فایل / شماره)؛ قبل از آن از کانفیگ فعلی پشتیبان گرفته می‌شود
sudo paqctl update            # به‌روزرسانی بک‌اند و اسکریپت مدیریت
sudo paqctl self-update       # فقط به‌روزرسانی اسکریپت مدیریت
sudo paqctl cleanup           # حذف لاگ‌های قدیمی، فایل‌های موقت و پشتیبان‌های قدیمی paqctl (--journal برای پاکسازی ژورنال)
sudo paqctl uninstall
```

مقدار `KCP_BLOCK` باید با رمزنگاری طرف مقابل یکسان باشد. اگر تنظیم نشده باشد، هنگام بازسازی، رمزنگاری موجود در `config.yaml` حفظ می‌شود؛ پیش‌فرض نصب جدید `aes` است. پروفایل‌ها رمزنگاری و سطح لاگ را حفظ می‌کنند. پروفایل گیمینگ `KCP_MODE` را به `fast3` تغییر می‌دهد و با انتخاب پروفایل دیگر، حالت قبلی برمی‌گردد؛ سایر پروفایل‌ها حالت را تغییر نمی‌دهند. بازسازی تنظیمات (`config set`، `rotate-key` و `import`) هم حالت را حفظ می‌کند. پروفایل گیمینگ از پنجره ۵۱۲ بسته‌ای و بافر ۲ مگابایتی برای هر جریان استفاده می‌کند؛ سایر پروفایل‌ها ۸۱۹۲ بسته و ۸ مگابایت. مقدار `KCP_SMUXBUF` (پیش‌فرض ۶۴ مگابایت) بین همه جریان‌های یک اتصال مشترک است؛ آن را حداقل ۸ برابر `KCP_STREAMBUF` نگه دارید، وگرنه چند دانلود متوقف‌شده بقیه جریان‌های همان اتصال را قفل می‌کند. واحد `KCP_SOCKBUF`، `KCP_SMUXBUF` و `KCP_STREAMBUF` بایت است (حداقل ۱۰۲۴) و پنجره‌های KCP بین ۱ تا ۳۲۷۶۸ بسته هستند. پنجره‌های بزرگ‌تر از ۲۰۴۸ در هر دو سمت به paqet نسخه v1.0.0-alpha.25 یا جدیدتر نیاز دارند؛ نسخه‌های قدیمی‌تر آن‌ها را یک‌جا می‌فرستند و بسته از دست می‌دهند. به‌روزرسانی مقادیر فعلی شما را حفظ می‌کند؛ برای رسیدن به سرعت جدید، بعد از آن در هر دو سمت دستور `sudo paqctl config set KCP_SNDWND=8192 KCP_RCVWND=8192 KCP_STREAMBUF=8388608 KCP_SMUXBUF=67108864` را اجرا کنید. برای لینک‌های سریع و دور با حافظه کافی، `KCP_STREAMBUF=16777216 KCP_SMUXBUF=134217728` دانلودهای تکی را باز هم سریع‌تر می‌کند. در تست اول MTU را تغییر ندهید. مقادیر مجاز `LOG_LEVEL`: `none`، `debug`، `info`، `warn`، `error` و `fatal`.

### اسکریپت‌نویسی و خودکارسازی

همه دستورات بدون ترمینال هم اجرا می‌شوند:

- گزینه `-y` / `--yes` به سوال‌های تایید پاسخ مثبت می‌دهد (`rotate-key`، `restore`، `uninstall`، `update` و …).
- گزینه `--json` خروجی قابل پردازش برای `status`، `info`، `health`، `doctor`، `export`، `config show` و `ban list` می‌دهد.
- گزینه `--no-color` (یا `NO_COLOR=1`) رنگ‌ها را خاموش می‌کند؛ هنگام pipe کردن خروجی هم خودکار خاموش می‌شوند.
- کدهای خروج معنادار هستند: `0` موفق، `1` خطا، `2` استفاده نادرست. `health` و `doctor` تا وقتی مشکلی وجود دارد کد `1` برمی‌گردانند.
- دستوراتی که وضعیت را تغییر می‌دهند قفل می‌گیرند تا مثلاً `update` و واچ‌داگ با هم تداخل نداشته باشند.

```bash
# هشدار در صورت خاموش بودن سرویس
sudo paqctl status --json | jq -e .running >/dev/null || echo "paqctl is down"

# تغییر خودکار کلید و دریافت رشته جدید کلاینت
sudo paqctl -y rotate-key && sudo paqctl export --json | jq -r .uri
```

> **نکته:** اگر چیزی کار نمی‌کند، ابتدا `sudo paqctl doctor` را اجرا کنید. تغییر اینترفیس، آی‌پی یا MAC گیت‌وی، مشکلات MTU، تداخل پورت و قوانین فایروال گم‌شده را بررسی می‌کند و دستور دقیق رفع هر مشکل را نشان می‌دهد.

---

## نکات امنیتی

- **کلیدها را تغییر دهید** - هرگز از مقادیر نمونه استفاده نکنید
- **آی‌پی VPS را خصوصی نگه دارید**
- **از کلیدهای قوی استفاده کنید** - حداقل ۱۶ کاراکتر
- **به‌روز نگه دارید** - `sudo paqctl update`
- **محافظ خروجی را روشن نگه دارید** - جلوی دسترسی کلاینت‌ها به شبکه‌های خصوصی و متادیتای ابری سرور را می‌گیرد. به جای خاموش کردن آن (`EGRESS_GUARD=false`)، سرویس‌های مشخص را با `EGRESS_ALLOW` مجاز کنید

---

## سوالات متداول

<details>
<summary><strong>آیا می‌توانم Paqet و GFK را همزمان اجرا کنم؟</strong></summary>

**بله!** از پورت‌های مختلف استفاده می‌کنند:
- Paqet: `127.0.0.1:1080`
- GFK: `127.0.0.1:14000`

اگر یکی مسدود شد، به دیگری سوییچ کنید.
</details>

<details>
<summary><strong>از کدام VPS استفاده کنم؟</strong></summary>

هر VPS خارج از منطقه محدود:
- DigitalOcean
- Vultr
- Linode
- AWS Lightsail
- Hetzner

مکانی نزدیک انتخاب کنید (اما خارج از فایروال).
</details>

<details>
<summary><strong>اتصال کند است</strong></summary>

1. VPS نزدیک‌تر انتخاب کنید
2. روش دیگر را امتحان کنید
3. VPS را بررسی کنید
4. شبکه محلی را بررسی کنید
</details>

<details>
<summary><strong>سرور مدام قطع می‌شود</strong></summary>

1. دستور `sudo paqctl doctor` را اجرا کنید و لاگ‌ها را بررسی کنید: `sudo paqctl logs --errors --no-follow`
2. منابع VPS را بررسی کنید
3. پورت توسط ISP مسدود نشده باشد
4. بین Paqet و GFK سوییچ کنید
</details>

---

## 📖 مستندات و راهنماها

برای آموزش‌های مرحله به مرحله و ابزارهای مرتبط:

- **[وی‌پی‌ان چیه و چطور بسازیم](https://www.samnet.dev/learn/everyday/what-is-vpn/?lang=fa)** — راهنمای کامل وی‌پی‌ان و ساخت با paqctl
- **[آموزش پروکسی SOCKS5](https://www.samnet.dev/learn/networking/socks5-proxy-setup/)** — راه‌اندازی SOCKS5 با SSH، Dante یا Docker
- **[آموزش WireGuard VPN](https://www.samnet.dev/learn/cheatsheets/wireguard-setup/)** — راه‌اندازی وی‌پی‌ان با SamNet-WG
- **[آموزش پنل 3X-UI](https://www.samnet.dev/learn/networking/xui-setup/?lang=fa)** — تنظیم VLESS، VMess، Reality، Trojan و CDN
- **[آموزش Cloudflare](https://www.samnet.dev/learn/networking/cloudflare-setup/)** — پنهان کردن آی‌پی سرور با CDN
- **[تست نشتی VPN](https://www.samnet.dev/tools/vpn-leak-test/)** — بررسی مخفی بودن آی‌پی واقعی

---

## مشارکت

مشکلات و pull request در گیت‌هاب:
https://github.com/SamNet-dev/paqctl

فایل `paqctl.sh` به صورت خودکار ساخته می‌شود؛ سورس‌ها را در پوشه `src/` ویرایش کنید و دوباره بسازید:

```
src/installer.sh        نقطه ورود نصب‌کننده  (src/installer/*.sh)
src/management.sh       دستور paqctl          (src/management/*.sh)
src/lib/*.sh            کد مشترک بین هر دو، فقط یک بار نوشته می‌شود
```

```bash
./build.sh            # ساخت دوباره paqctl.sh (همراه با تغییرات src/ کامیت کنید)
./build.sh --check    # بررسی CI: اگر paqctl.sh به‌روز نباشد خطا می‌دهد
bats tests            # تست‌های خط فرمان
```

---

## قدردانی

- [paqet](https://github.com/hanselime/paqet) - پروکسی مبتنی بر KCP با SOCKS5 داخلی (سورس اصلی)
- [GFW-knocker](https://github.com/GFW-knocker/gfw_resist_tcp_proxy) - تکنیک TCP نقض‌شده
- [aioquic](https://github.com/aiortc/aioquic) - پیاده‌سازی QUIC
- [scapy](https://scapy.net/) - کتابخانه دستکاری بسته
- [kcptun](https://github.com/xtaci/kcptun) - الهام‌بخش پروتکل KCP

---

## حمایت مالی

اگر این پروژه برایتان مفید بوده و می‌خواهید از توسعه آن حمایت کنید، می‌توانید از اینجا کمک کنید:

**[samnet.dev/donate](https://www.samnet.dev/donate/)**
