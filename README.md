# Poko on your own server

Make your Poko cloud videos on a server you run, like a VPS, instead of Poko's cloud. This is for
Poko Enterprise accounts.

You add the machine in Poko. Then one small container, the runner, runs on your server. When you
pick the machine in Poko, the runner starts that video in its own container, and removes the
container when the video is done. Your other services on the server keep running as before.

Everything else stays the same: the video comes back into the Poko app, and Stop and messages
work while it's being made. The AI uses your Poko credits, or your own Claude or ChatGPT login if
you picked that in Poko. Videos on your machine use no cloud minutes.

## What you need

- A Linux server on x86 (amd64), such as Ubuntu or Debian. ARM servers don't work yet.
- About **4 CPUs and 8 GB of RAM free for each video** made at the same time.
- About 6 GB of disk for Poko's worker image, plus room for the videos being made.
- Docker. The installer installs it if it's missing, and leaves it alone if it's already there.
- The server must be able to reach `api.poko.video` and `ghcr.io` over HTTPS.

## 1. Add the machine in Poko

In the Poko app, open **Settings → Machines → Add a machine**:

- **Name**: anything, like `Hetzner box`.
- **Address**: where Poko can reach the server. Use its IP and port (`65.21.3.4:8787`), or a
  domain (`https://poko.example.com`).

Poko then shows the machine's **key** once. Keep it ready for the next step. If you lose it,
**New key** makes another one.

## 2. Install the runner

SSH into the server and run:

```bash
curl -fsSL https://raw.githubusercontent.com/kushalpoddar/poko-worker/main/install.sh -o install.sh && bash install.sh
```

It asks for three things:

1. **The key** from step 1.
2. **The port** Poko rings this machine on. The default is 8787. Pick another if 8787 is taken,
   and use the same port in Poko's address.
3. **How many videos to make at once.** It suggests a number from your CPUs and RAM.

It saves your settings in `~/poko-worker/.env` and starts the runner. Within a minute, the machine
shows as **Online** in Poko → Settings → Machines.

To install without questions:

```bash
POKO_MACHINE_KEY=poko_machine.… POKO_PORT=8787 POKO_MAX_RUNS=1 bash install.sh
```

## 3. Open the port (recommended)

Poko rings the machine's address so a video starts right away. If you use a firewall, allow the
port:

```bash
sudo ufw allow 8787/tcp
```

If Poko can't reach the address, videos still start, just up to 20 seconds later.
Settings → Machines tells you when that's happening.

Nothing secret goes to that port. Poko only sends "check for work" there. Your videos and their
one-time keys always come from Poko over HTTPS, which the runner asks for itself.

## Using a domain

If the server already runs nginx or Caddy, you can put Poko behind your own domain:

1. In `~/poko-worker/.env`, set `POKO_BIND=127.0.0.1`, then run `docker compose up -d`.
2. Point your domain at the port. For example, with Caddy:

   ```
   poko.example.com {
     reverse_proxy 127.0.0.1:8787
   }
   ```

3. In Poko, set the machine's address to `https://poko.example.com`.

## Making a video on it

In the Poko app, click **Cloud** in the chat bar and pick your machine under **Make it in**. A
video remembers its machine, so its changes are made there too.

From Claude, ChatGPT or the API, `list_computers` lists your machines. `create_video` takes
`where: "cloud"` and `machine: "Hetzner box"`.

## Settings

`~/poko-worker/.env`:

| Setting | What it does | Default |
|---|---|---|
| `POKO_MACHINE_KEY` | The machine's key from Poko | |
| `POKO_PORT` | The port Poko rings | `8787` |
| `POKO_BIND` | Which interface the port listens on | `0.0.0.0` |
| `POKO_MAX_RUNS` | Videos made at once; the rest wait their turn | `1` |
| `POKO_RUN_CPUS` | CPUs each video may use | `4` |
| `POKO_RUN_MEMORY` | RAM each video may use | `8g` |

After a change, run `cd ~/poko-worker && docker compose up -d`.

## Updates

Every video uses the newest version of Poko's worker, which is downloaded before it starts. To
update the runner itself:

```bash
cd ~/poko-worker && docker compose pull && docker compose up -d
```

Running `install.sh` again does the same and keeps your settings.

## Logs

```bash
cd ~/poko-worker && docker compose logs -f
```

When a video fails, the runner's log shows its last lines.

## Removing it

```bash
~/poko-worker/uninstall.sh
```

This stops the runner and any video still running. It asks before deleting the image and
settings. Then remove the machine in Poko → Settings → Machines.

## How it works, and what it can touch

- The runner checks in with `api.poko.video` every 20 seconds, and right away when Poko rings it.
  It uses the machine's key.
- When it has room, Poko hands it the next video along with that video's one-time token. The
  runner starts the video as its own container, with the CPU and RAM limits above.
- To start those containers, the runner is given the Docker socket. It only creates, follows and
  removes containers labelled `poko.managed`. It runs as an unprivileged user that's only in
  Docker's group.
- The machine's key is stored only in `~/poko-worker/.env` (readable only by you). Poko keeps
  just a hash of it.

## Troubleshooting

- **Offline in Poko**: check `docker compose logs`. "This machine key is not valid" means you need
  to copy a new key into `.env`. "Could not reach Poko" means the server can't reach
  `api.poko.video`.
- **"Poko can't reach this address"**: open the port in your firewall, or fix the address in
  Settings → Machines.
- **A video fails right away with "Could not download"**: the server can't reach `ghcr.io`, or
  its disk is full.
