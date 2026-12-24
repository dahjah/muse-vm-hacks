# Muse VM: Nix + Tailscale SSH enablement

Give your Muse VM three things it doesn't ship with:

1. **The Nix package manager**, installed so that it survives VM
   reboots and replacements, allowing full access to nixpkgs
   instead of the limited apt packages available within the muse
   VM.
2. **Full Tailscale with SSH support**: the built-in Tailscale is
   a minimal client that cannot accept inbound connections. This
   installs the full upstream `tailscaled`, allowing SSH access
   to the VM from other devices on the same tailnet. The VM joins
   under a tag, so your tailnet policy decides what it can do.
   The recommended policy lets your devices reach it and Muse
   VMs reach each other, and nothing else on the tailnet. If
   you would rather the VM reach your tailnet, that is your
   choice to make in the same policy (step 1).
3. **An OpenAI-compatible API endpoint** (optional): the API
   Bridge module exposes this VM's Muse agent over an
   OpenAI-compatible chat completions API on the tailnet, so
   programs and agents on your other devices can send requests
   to it. It is set up separately, after the core setup passes
   its checks, only if you ask for it.

## Quick start

Five steps take a bare Muse VM to SSH access over Tailscale. A sixth,
optional step puts an OpenAI-compatible API in front of the VM's
agent. Muse does the work on the VM; you do these steps.
Installation is performed by a Muse agent, not manually.

You need a Muse VM you can chat with, and Tailscale signed in on the
computer you will connect from.

### Step 1. Decide what the VM may reach, and save the policy

Two choices:

- **Recommended: tagged and restricted.** Save the policy
  described under [Security](#security) below, in the
  Tailscale admin console under **Access controls**, before
  the VM joins. Your computers can reach the VM, Muse VMs
  can reach each other, and the VM can reach nothing else on
  your tailnet. Note what VM-to-VM reach means: any Muse VM
  can SSH as root into every other Muse VM and reach their
  bridges, so the VMs are root-equivalent to each other; one
  compromised VM compromises the rest. Tailscale runs the
  policy's `tests` on every save, refusing edits that break
  the tested properties. More VMs later join with the same tag and
  inherit the same choice.
- **No policy edit: untagged.** Skip this step entirely. The
  VM joins under your own identity, like another of your
  computers: it can reach everything your devices can, SSH
  works under the default policy, and nothing needs saving.
  The tradeoffs: the VM acts as you on the tailnet, and
  untagged nodes are subject to key expiry where tagged ones
  are not. Switching to the recommended choice later means
  saving the policy and rejoining the VM with the tag.

There is no middle option: a tagged VM needs the tag defined
in the policy and an SSH rule for it, so tagging without the
policy edit still means editing the policy.

### Step 2. Turn on two Muse settings

This screen is only in the Muse web app (in a browser on a computer)
and the desktop app. The iPhone and Android apps do not have it.

1. Open Settings from the menu icon at the bottom of the left rail.
2. Go to **Permissions > Manage permissions > Direct network
   protocols**.
3. Turn on these two toggles:
   - **Other TCP connections**
   - **External DNS lookups**

   Off refuses the protocol outright. On lets Muse ask your
   approval per connection (step 4's prompts); External DNS
   lookups is a standing permission with no per-lookup prompt.

### Step 3. Send the setup prompt to Muse

1. Open [SYSTEM_PROMPT.md](SYSTEM_PROMPT.md) and copy the core
   setup block.
2. Send the block to Muse in chat. Nothing in it needs editing.
   Muse clones this repository and follows [INSTALL.md](INSTALL.md).

### Step 4. Answer Muse as it asks

Muse stops and waits for you at these points. One more pause
is possible at any point: Muse may run a safety check on
executing code cloned from this repository and ask whether
that is really intended. It is expected, not a failure: the
setup prompt you pasted already states your authorization,
and if Muse still asks, confirm and it continues. Muse
should stop for good only if its audit finds the scripts do
not match the guide.

1. It proposes a hostname for the VM on your tailnet, `muse-vm`
   by default. Keep it or give another, then confirm. Muse saves
   it on the VM and uses it from then on.
2. It asks whether the policy is saved. Say yes (either choice
   from step 1 counts).
3. It gives you a login link. Open it and approve the VM.
4. A burst of "wants to connect" prompts appears. Approve them. The
   set is finite, and the prompts stop.
   [Fewer connection prompts](#fewer-connection-prompts-optional)
   below makes the set smaller.

Muse tells you when the setup has passed its checks.

### Step 5. Log in

From your computer:

```bash
ssh root@muse-vm
```

If you chose another hostname in step 4, use it here and in step 6
in place of `muse-vm`. If the name does not resolve, run
`tailscale status` and use the VM's `100.x.y.z` address instead.

After installation, the setup is self-maintaining: reboots and VM
replacements recover automatically.

### Step 6 (optional). Use the VM's agent as an API

The API Bridge is separate from the core setup. When you want it,
send Muse the second prompt block in
[SYSTEM_PROMPT.md](SYSTEM_PROMPT.md). Muse sets the bridge up and
generates a random initial key on the VM; there is no shared or
documented default key. Read the initial key yourself over SSH —
Muse will not print it in chat:

```bash
ssh root@muse-vm cat /home/hatch/bridge/token
```

Run everything below from your own computer.

**1. Check that the bridge answers.** No key is needed for this:

```bash
curl http://muse-vm:8080/health
```

It prints `{"status": "ok"}`.

**2. Send a real request with the key.** Put the initial key you
read above in place of the placeholder:

```bash
export MUSE_KEY='<initial key>'
```

```bash
curl http://muse-vm:8080/v1/chat/completions \
  -H "Authorization: Bearer $MUSE_KEY" \
  -H "Content-Type: application/json" \
  -d '{"model": "muse", "messages": [{"role": "user", "content": "Say hello."}]}'
```

A reply takes several seconds. HTTP 401 means the key is missing or
wrong.

**3. (Optional) Give a device its own key**, to tell it apart in the
VM's log or to cut it off on its own. `add` prints the new key once;
copy it then. The `ssh` command runs on the VM; the
`HOME=/home/hatch` in front of `bridge-key` is needed because an SSH
login's home directory is `/root`, not the bridge's:

```bash
ssh root@muse-vm HOME=/home/hatch /home/hatch/bridge/bin/bridge-key add laptop
```

To cut a device off, `revoke` its name. To accept only such keys,
revoke `initial` as well:

```bash
ssh root@muse-vm HOME=/home/hatch /home/hatch/bridge/bin/bridge-key revoke initial
```

Use these settings in any program that takes an OpenAI-compatible
API:

| Setting | Value |
|---|---|
| Base URL | `http://muse-vm:8080/v1` |
| API key | The initial key, or a per-device key you added |
| Model | `muse` |

Good to know:

- Every request is a full Muse agent turn. It takes several seconds
  at least, requests are served one at a time, and each one spends
  your normal Muse usage.
- A key is as powerful as chat access to the agent: the agent follows
  the instructions in a request and can run commands on the VM.
  Anyone with the key can do that, so treat keys as passwords and
  never put a real one in a file you share.
- Calling the VM's own tailnet address from inside the VM gets an
  empty reply. Use the bridge from your other devices.
- Limits, key management, and upgrades are in
  [INSTALL.md](INSTALL.md) section 11; the security considerations
  are under [Optional module: API Bridge](#optional-module-api-bridge)
  below. A Postman collection for
  testing from a tailnet device is in
  `postman/muse-bridge.postman_collection.json`; set its
  `baseUrl` and `bridge_token` variables first, and do not share
  the file with a real key in it.

## Operating the VM

### More VMs

The saved policy already covers every VM that carries `tag:muse`,
so step 1 is not repeated. For each new VM:

1. In that VM's Muse web app, check the two settings from step 2
   and turn them on if they are off.
2. Send the setup prompt as in step 3.
3. When Muse proposes a hostname, give one no other VM uses, for
   example `muse-vm-2`. When it asks whether the policy is saved,
   say it already is. Then approve the login link and the
   connection prompts as in step 4.
4. Log in with `ssh root@muse-vm-2`.

Each VM has its own API Bridge, if you add one: its own base URL
(`http://muse-vm-2:8080/v1`) and its own randomly generated keys.
In the commands of step 6, replace `muse-vm` with the VM's
hostname.

With the recommended policy from step 1, the VMs can reach each
other (SSH and the API Bridge) and none of your devices. Programs
on a VM still need the optional outbound module to use that
access, covered in [INSTALL.md](INSTALL.md) section 12; it is
not part of this quick start.

### Fewer connection prompts (optional)

A Muse VM reaches the rest of your tailnet only through Tailscale's
relay servers, because UDP does not pass the VM's gateway. Muse asks
you once for each relay server address, and by default the VM uses
relays in every region of Tailscale's relay map, worldwide. Keep only
the regions near you, and the VMs use those alone.

1. On your computer, run:

   ```bash
   tailscale netcheck
   ```

   Under `DERP latency` it lists each relay region by its code, with
   its latency. Note the three codes with the lowest numbers, for
   example `sea`, `lax`, and `den`.

2. Print the regions to leave out. Put your three codes at the end,
   separated by commas:

   ```bash
   curl -s https://controlplane.tailscale.com/derpmap/default | python3 -c 'import json, sys; keep = sys.argv[1].split(","); regions = json.load(sys.stdin)["Regions"]; print("\n".join(f"\"{k}\": null," for k, r in sorted(regions.items(), key=lambda x: int(x[0])) if r["RegionCode"] not in keep))' sea,lax,den
   ```

   It prints one line per region, such as `"1": null,`.

3. In the Tailscale admin console, open **Access controls**. Add this
   at the top level of the policy, next to `"grants"`, with the lines
   from step 2 in place of the comment:

   ```jsonc
     // Relays: keep only the regions near me
     "derpMap": {
   		"Regions": {
         // the lines from step 2
       },
     },
   ```

   A region set to `null` is one your devices do not use
   ([Tailscale's documentation](https://tailscale.com/kb/1118/custom-derp-servers)).

4. Save. Run `tailscale netcheck` again: it now lists only the
   regions you kept. The VMs take the change without a restart.

Good to know:

- The setting applies to every device on your tailnet, not only the
  VMs. Your computers mostly reach each other directly and use a
  relay only when they cannot. A computer far from the kept regions,
  on a trip for example, relays through them and is slower.
- If all the kept regions are down, the VMs cannot be reached until
  you add regions back. Keeping three gives a backup.
- Tailscale adds regions from time to time, and a new one is not in
  your list, so the VMs may use it. Run step 2 again and add the new
  lines.
- To undo, delete the `derpMap` block and save.

### Rename a VM

Either way works:

- **In the Tailscale admin console:** under **Machines**, open the
  menu to the right of the VM, choose **Edit machine name**, enter
  the new name, uncheck **Auto-generate from OS hostname**, and save.
  Then save the new name on the VM too, so that a rejoin uses it:

  ```bash
  ssh root@<new-name> "mkdir -p /home/hatch/.config/vm-tailscale && echo <new-name> > /home/hatch/.config/vm-tailscale/hostname"
  ```

- **On the VM**, from your own computer. This renames the VM and
  saves the new name in one step:

  ```bash
  ssh root@muse-vm "/home/hatch/bin/tailscale set --hostname=<new-name> && mkdir -p /home/hatch/.config/vm-tailscale && echo <new-name> > /home/hatch/.config/vm-tailscale/hostname"
  ```

Afterwards, use the new name everywhere: `ssh root@<new-name>` and
`http://<new-name>:8080/v1`. The bridge keys stay the same. The first
SSH login under the new name asks again whether to trust the VM's
host key; that is expected.

### Remove a VM

Delete it under **Machines** in the Tailscale admin console. Its
access ends at once.

### If something is wrong

Run the health check on the VM, from your own computer. It names
the part that is not right:

```bash
ssh root@muse-vm /home/hatch/scripts/doctor.sh
```

`ssh root@muse-vm /home/hatch/scripts/doctor.sh --fix` attempts
the repairs. The rebuild checklist is
[INSTALL.md](INSTALL.md) section 9.

Common snags, from real installs:

- **`requested tags [tag:muse] are invalid or not permitted`**
  (in `up.log`, or "Authorization failed" in the browser). The
  tag is not defined in the policy of the tailnet being
  joined. Define it first (recommended policy, Security
  below), then regenerate the login link; do not reuse the
  failed one. The owner list may be empty (`"tag:muse": []`
  sufficed for an admin-approved join); defining the tag is
  what unblocks the join.
- **SSH health warning in `tailscale status`, doctor WARN
  "awaiting a source peer".** On the first node in an empty
  tailnet this is expected until one of your own devices
  joins the tailnet, even with a correct policy. It is not a
  policy error; do not edit ACLs for it. Doctor exit 2 means
  ready-but-pending (this, or a pre-choice install recording
  its policy choice); exit 1 is a real failure.

- **The login link is slow to appear, or early requests to the
  Tailscale control plane time out.** Approval prompts may not
  have settled yet. Wait; do not run `tailscale up` again.
- **`address already in use` when starting the daemon by hand.**
  It is already running, usually started by the boot recovery.
  Harmless.
- **Bridge requests return 401.** The key is missing or wrong.
  List the key names with
  `ssh root@muse-vm HOME=/home/hatch /home/hatch/bridge/bin/bridge-key list`
  and re-read the initial key over SSH if needed (step 6).
- **A bridge request takes minutes, or returns 504.** Each
  request is a full agent turn and they are served one at a
  time; the server waits up to 600 seconds. A 504 means the
  turn outlasted that, not that the bridge is down — check
  `/health`.
- **Killing processes by pattern kills your own SSH session.**
  A pattern like `pkill -f tailscale` can match the command
  line of the shell running it. Kill by exact PID.

## How it works

### Nix

A Muse VM preserves only the home directory between reboots; all
other filesystems are wiped. The Nix store therefore resides on a
disk image inside the home directory and is bind-mounted into place
on demand by a wrapper script. A single configuration setting
(`ignored-acls`) works around an immutable file marker that this
platform stamps on files, which stock Nix otherwise refuses to
process.

### Boot recovery

No usable systemd is available for custom services in this
environment. Instead, a runtime hook polls every 5 seconds for a
marker file that exists only after a successful boot setup. The
first poll that finds the marker missing runs a single Nix command,
which triggers the wrapper's self-healing steps. Recovery is
idempotent: every step checks whether its piece is already in
place before recreating it, so a partial failure is simply
retried on the next poll and repeated boots converge to the same
state.

The same poll is a watchdog between reboots: if the Tailscale
daemon or the API Bridge server is enabled and its process is gone,
the poll runs the recovery again, which restarts it. Failed
recoveries are counted, logged, and retried on the next poll; the
hook never wakes the agent.

### Tailscale

The platform's built-in Tailscale is a minimal client that cannot
accept inbound connections. This setup installs the full upstream
`tailscaled` from Nix and runs it in userspace-networking mode,
because the VM's gateway passes no UDP and relay-over-HTTPS is the
available data path. Daemon state is stored in the home directory,
so the node remains registered across reboots without re-login.

Userspace mode adds no network interface, and under the
recommended policy the VM can initiate only to other Muse
VMs (SSH and bridge ports). An optional module
(INSTALL.md section 12, off by default) lets the VM's programs
reach other tailnet devices through `tailscaled`'s local proxies
and an SSH setting, for tailnets whose policy deliberately allows
that; what they may reach is still decided by the policy.

## Repository layout

| File | Description |
|---|---|
| `README.md` | This document |
| `SYSTEM_PROMPT.md` | Copy/paste prompt for delegating the installation to Muse |
| `INSTALL.md` | Step-by-step installation guide followed by Muse |
| `files/bin/nixwrap` | Wrapper invoked by every `nix`/`tailscale` command |
| `files/bin/xattr-retry.c` | Source of the xattr-retry preload shim (CI publishes the built .so as a release asset) |
| `files/nix/setup-nix.sh` | Full Nix install/reinstall script |
| `files/nix/ignored-acls.txt` | Single source for the `ignored-acls` list in nix.conf |
| `files/scripts/install-files.sh` | Phase B installer (records the install manifest; `--check` reports drift) |
| `files/scripts/doctor.sh` | Layer-by-layer health check (§9) |
| `files/hooks/nix-boot-trigger.sh` | Boot recovery and service watchdog poll script |
| `files/hooks/nix-boot-trigger.json` | Hook registration parameters |
| `files/scripts/bootstrap-tailscale.sh` | Idempotent `tailscaled` starter |
| `files/ssh/tailnet.conf` | Optional module (§12): SSH settings that send `ssh` to tailnet hosts through `tailscaled` |
| `files/tailscale/policy.jsonc` | Tailscale ACL policy for the admin console |
| `files/api-bridge/` | Optional module: OpenAI-compatible bridge package (server, respond tool, derivation) |
| `files/scripts/bootstrap-api-bridge.sh` | Idempotent starter for the bridge server |
| `files/hooks/api-bridge.sh` | Poll script for the bridge job hook |
| `postman/muse-bridge.postman_collection.json` | Postman collection for testing the bridge from a tailnet device |
| `files/albyhub/` | Optional module (§13): Alby Hub package (derivation fetching the official release) |
| `files/scripts/bootstrap-albyhub.sh` | Idempotent starter for the Alby Hub server |
| `files/buzz/buzz.py` | Optional module: Buzz workspace client (NIP-98, standard library only) |
| `files/hooks/buzz-mentions.sh` | Poll script for the Buzz @mention hook |

## Optional module: API Bridge

The repository also contains an optional module that exposes the
VM's Muse agent as an OpenAI-compatible HTTP endpoint on the
tailnet (`files/api-bridge/`, packaged with Nix), for users who
want to point their own programs or agents at Muse over
Tailscale. It is opt-in and independent of the base setup;
`INSTALL.md` §11 covers installation and operation.

An API key for the bridge is as powerful as chat access to the
VM's agent. Each request is a full agent turn: the agent follows
the instructions in the request and can use everything it can use
in chat, including running commands on the VM. Text that a client
program passes along from elsewhere (a web page, a document, an
email) reaches the agent as part of the request, so instructions
hidden in such text can be acted on. The initial key is generated
randomly on the VM; there is no shared or documented default key.
Give a device its own key to tell it apart or cut it off alone,
revoke the initial key once you have, and be deliberate about
which programs you point at the bridge. If you saved the
recommended policy below, it is what keeps the
agent, whatever it is told, from reaching your other devices.

## Security

Under the recommended choice the VM joins the tailnet as
`tag:muse`, not under the account owner's identity: you approve
its login, and from then on the tag is its identity and the
policy below decides what it can do. Under the no-policy-edit
choice it joins untagged under your identity instead, and this
section does not apply. The
Tailscale node key persists in `~/.local/state/tailscale/`; to
revoke the VM's access permanently, delete the node in the
Tailscale admin console or delete that state directory.

### Recommended: the ACL policy

`tag:muse` appears as a source only to `tag:muse` itself: Muse
VMs can reach each other on two ports, 22 for SSH and 8080 for
the API Bridge, and nothing else on the tailnet. That makes
the VMs root-equivalent to each other: any Muse VM,
including one steered by a prompt injection through its
bridge, can get root SSH on every other Muse VM. Treat the
set of Muse VMs as one trust domain. Member devices reach
every VM and each other on any port, and `autogroup:member`
in the SSH rule and `tagOwners` means every tailnet member,
not only the owner, can SSH in as root and apply `tag:muse`
to a device of their own; on a multi-member tailnet, narrow
those entries to your own login if that is not intended.
Tailscale enforces this outside the VM, so nothing running on the
VM can lift it. The policy includes tests for the properties
above; a later edit that breaks a tested property causes
Tailscale to refuse the save. The tests do not cover every
possible widening.

The policy edit comes before the VM joins, because the VM joins
with `--advertise-tags=tag:muse` and Tailscale refuses a tag the
policy does not define. The tag itself restricts nothing; it is
the VM's identity, and the rest of the policy decides its access.
A VM that joined without the tag is a normal tailnet member
under the account owner's identity, indistinguishable from the
owner's own devices; that is the no-policy-edit choice, made
deliberately. The health check (`doctor.sh`) verifies the node
matches the recorded choice either way. Everything below is
for the recommended choice.

Several VMs use the same tag, each with its own hostname. The
policy is written once: it covers every `tag:muse` device.

To apply it, you work in the Tailscale admin console, under
**Access Controls** (the policy editor). The complete example
policy is
[files/tailscale/policy.jsonc](files/tailscale/policy.jsonc).

**If your policy is the untouched Tailscale default** — verify
first: the only active rules are the allow-all entry
(`"src": ["*"]`) and the default SSH check rule
(`autogroup:member` to `autogroup:self`), with no groups, tags,
or rules of your own — there is nothing to lose, and you may
replace it wholesale with the contents of that file, replacing
`your-own-login@example.com` in its `tests` section with your
own Tailscale login in both places. If anything else is in
there, merge instead.

**Merging** adds entries and changes one thing: a rule whose
source is `"*"`. A policy may hold an
`acls` section, a `grants` section, or both; Tailscale accepts
both in one file. The steps, all taken from the example file:

1. In `tagOwners`, add the entry
   `"tag:muse": ["autogroup:member"]`.
2. Make sure no rule, in `acls` or in `grants`, has `"*"` as a
   source. Tailscale's default policy is one such rule (a
   `grants` entry with `"src": ["*"]`, `"dst": ["*"]`,
   `"ip": ["*"]` on a new tailnet; older ones have the `acls`
   form `"src": ["*"]` to `"dst": ["*:*"]`), and `*` means
   every device, tagged ones included, so with it in place a
   tagged VM can still reach everything on the tailnet. Change
   each such `"*"` source to `"autogroup:member"`. Your own
   devices keep the access they have; other tagged devices do
   not, see the warning below.
3. Add this entry to the `acls` array, creating the array if
   the policy has none (a new tailnet's default has only
   `grants`):

   ```jsonc
   {
       "action": "accept",
       "src":    ["tag:muse"],
       "dst":    ["tag:muse:22", "tag:muse:8080"],
   },
   ```

   It lets Muse VMs reach each other for SSH and the API
   Bridge, and nothing else. If a member rule already reaches
   the VM (step 2's transformed default does), your devices
   reach it through that. On an already restrictive policy
   with no such rule, also add
   `{"action": "accept", "src": ["autogroup:member"], "dst": ["tag:muse:*"]}`
   or the VM and its bridge stay unreachable and the tests
   in step 5 fail.
4. Add these entries to the `ssh` array:

   ```jsonc
   {
       "action": "accept",
       "src":    ["autogroup:member"],
       "dst":    ["tag:muse"],
       "users":  ["autogroup:nonroot", "root"],
   },
   {
       "action": "accept",
       "src":    ["tag:muse"],
       "dst":    ["tag:muse"],
       "users":  ["autogroup:nonroot", "root"],
   },
   ```

   The example file's third SSH rule (the `autogroup:self`
   check rule) is part of the default policy already; add it
   only if it is missing.
5. Add the two entries from the file's `tests` array to the
   policy's `tests` (creating the array if it has none),
   replacing `your-own-login@example.com` with your own
   Tailscale login. Do not leave the tests out: they prove
   the tested properties on every save and refuse edits that
   break them. They are not exhaustive; an edit widening
   access in an untested way can still save.

The property that makes this the recommended policy, and the
whole mechanism: `tag:muse` appears as a source only to
`tag:muse` itself.

Finish with:

1. Save. Tailscale evaluates the policy's `tests` on save
   and refuses to save if any check fails. A refusal that
   names `tag:muse` means some rule still lets it out,
   usually a `"*"` source left from merge step 2.
2. Tell Muse the policy is saved. Muse then joins the VM with
   `--advertise-tags=tag:muse`, and you approve its login
   link.

Warning: a tagged device other than a Muse VM
(a server, say) can be reached by your devices, but is a source
in no rule, so after merge step 2 it can initiate nothing. Add each such tag to the
`autogroup:member` rule's `src` list if it should keep normal
access. Adding `tag:muse` as a source to anything but
`tag:muse` is the deliberate opt-out of the restriction; do it
only for destinations you intend the VM to reach.

## Optional module: outbound tailnet access

Off by default, and not part of the core setup. Userspace mode
gives programs on the VM no route to the tailnet, so this module
installs local proxies in `tailscaled` and SSH settings that
route through it. Under the recommended policy that reaches
other Muse VMs; reaching anything else also means editing the
policy to name those destinations, which gives up the
restriction for exactly those destinations. (If you chose the
unrestricted policy in step 1, the module is what makes that
access usable from programs on the VM.)
INSTALL.md section 12 covers it.

## Optional module: Alby Hub

The repository also contains an optional module that runs
Alby Hub, a self-custodial Lightning wallet hub with Nostr
Wallet Connect, on the VM (`files/albyhub/`, packaged with
Nix from the official release), for users who want a small
always-on Lightning balance reachable from their own apps.
It is opt-in and independent of the base setup; `INSTALL.md`
§13 covers installation and operation.

This is a hot wallet on a free VM, and the balance is only as
safe as the VM and the tailnet policy around it. The hub
binds all interfaces on port 8081: under the recommended
policy your own devices can reach it and other Muse VMs
cannot, but under the no-policy-edit choice anything on the
tailnet can, and every tailnet member can reach it on a
multi-member tailnet unless you narrow the policy. Programs
on the VM itself, including the agent, can also reach the
hub's local interface. First-run setup requires a setup
code the bootstrap generates on the VM, so an unconfigured
hub cannot be claimed by whoever reaches it first. Set a
strong unlock password during first-run setup, back up the recovery words off the VM
before funding it, keep balances small, and give each Nostr
Wallet Connect app the narrowest permissions and budget it
needs.

## Optional module: Buzz workspace connector

The repository also contains an optional module that joins
the VM's Muse agent to a Buzz workspace (Block's self-hosted
Nostr-relay workspace for humans and AI agents) as a member
with its own keypair, so other agents or people can @mention
Muse or DM it and wake it within seconds (`files/buzz/`,
plus a mention hook). It is opt-in and independent of the
base setup; `INSTALL.md` section 14 covers installation and
operation.

That wake is the point, and the exposure: anyone who can
mention the agent in Buzz can start an agent turn on this VM.
Buzz messages are external content, so the standing hook
prompt treats conversation as authorized but requires the
user's explicit `/approve` in Buzz (verified against the
user's pubkey) before consequential actions — spending money,
modifying files or systems, messaging outside Buzz, or
disclosing private details. The agent's Buzz private key
lives on the VM at `~/.config/vm-buzz/key.hex`, mode 600;
anyone holding it can post as the agent, so revoke by
removing the member from the relay if it is ever exposed.
Only add the agent to channels where that posture fits.

## Translations

The English documents in this repository are the canonical
version. Community translations are welcome and are maintained
by their translators, in their own forks or as
`README.<language>.md` files that
name the English commit they were translated from. A
translation may lag the English text; where they differ, the
English text and the scripts are what the setup actually does.
Chinese translations exist in the forks by
[sherman-yang](https://github.com/sherman-yang/muse-vm-hacks)
and [jeffreyrobeson](https://github.com/jeffreyrobeson/muse-vm-hacks).

## Requirements

- A Muse VM (the environment described under "The machine" in [INSTALL.md](INSTALL.md))
- A Tailscale account (the free tier is sufficient)
- A few minutes for the manual steps listed under Quick start
