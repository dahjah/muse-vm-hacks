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
   under a tag, and a required ACL policy makes it receive-only:
   your devices can reach it, and it can reach nothing on the
   tailnet.
3. **An OpenAI-compatible API endpoint** (optional): the API
   Bridge module exposes this VM's Muse agent over an
   OpenAI-compatible chat completions API on the tailnet, so
   programs and agents on your other devices can send requests
   to it. It is set up separately, after the core setup passes
   its checks, only if you ask for it.

## Quick start

[QUICKSTART.md](QUICKSTART.md) is the short step-by-step for the
person doing the setup: the Tailscale policy, the setup prompt, the
checks, and how to use the API Bridge. In outline:

Installation is performed by a Muse agent, not manually:

1. Copy the prompt block from [SYSTEM_PROMPT.md](SYSTEM_PROMPT.md)
   and send it to Muse in chat. Nothing in the block needs
   editing.
2. Muse clones this repository and follows [INSTALL.md](INSTALL.md).
3. The process pauses at five points for user action:
   - **The hostname.** Muse proposes a name for the VM on your
     tailnet (`muse-vm`, or the name saved by an earlier install
     on this VM). Keep it or give another, then confirm. Give each
     VM its own name if you set up several. Muse saves the name on
     the VM, and recovery reuses it.
   - **Permissions settings.** In the Muse web app or the Mac app
     (the iPhone and Android apps do not have this screen), under
     Settings > Permissions > Manage permissions > Direct network
     protocols, switch **Other TCP connections** and **External
     DNS lookups** from Deny to Ask. The remaining protocol rows
     are not needed for this setup.
   - **The ACL policy.** Save the receive-only policy described
     under Security below in the Tailscale admin console, and tell
     Muse it is saved. This comes before the login: the VM joins
     with the tag the policy defines. A tailnet that already has
     the policy (from an earlier VM) needs nothing here.
   - **Tailscale login approval.** Open the login link provided by
     Muse and approve the VM in a browser.
   - **Connection prompt approvals.** On first start, Tailscale
     contacts its relay servers worldwide to select the fastest one.
     Each new address generates an approval prompt. The set is
     finite; once approved, the prompts stop. Keeping only the
     relay regions near you makes the set smaller ("Fewer
     connection prompts" in [QUICKSTART.md](QUICKSTART.md)).
4. The core setup ends there. The optional OpenAI-compatible
   API bridge (INSTALL.md section 11) is a separate step: send
   the second prompt block in SYSTEM_PROMPT.md if you want it.

After installation, the setup is self-maintaining: reboots and VM
replacements recover automatically.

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

Userspace mode adds no network interface, and under the required
policy the VM initiates nothing on the tailnet. An optional module
(INSTALL.md section 12, off by default) lets the VM's programs
reach other tailnet devices through `tailscaled`'s local proxies
and an SSH setting, for tailnets whose policy deliberately allows
that; what they may reach is still decided by the policy.

## Repository layout

| File | Description |
|---|---|
| `README.md` | This document |
| `QUICKSTART.md` | Short step-by-step for the user: Tailscale policy, setup, checks, using the API Bridge |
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
which programs you point at the bridge. The receive-only policy
below is what keeps the agent, whatever it is told, from reaching
your other devices.

## Security

The VM joins the tailnet as `tag:muse`, not under the account
owner's identity: you approve its login, and from then on the tag
is its identity and the policy below decides what it can do. The
Tailscale node key persists in `~/.local/state/tailscale/`; to
revoke the VM's access permanently, delete the node in the
Tailscale admin console or delete that state directory.

### Required: apply the receive-only ACL policy

The policy makes the VM a pure target: `tag:muse` appears as a
source in no rule, so the VM can initiate nothing on the tailnet,
while the owner's devices reach it on two ports, 22 for SSH and
8080 for the API Bridge, and keep reaching each other on any port.
Tailscale enforces this outside the VM, so nothing running on the
VM can lift it. The policy includes tests, so a later edit that
breaks either property causes Tailscale to refuse the save.

The policy is saved before the VM joins, because the VM joins
with `--advertise-tags=tag:muse` and Tailscale refuses a tag the
policy does not define. A VM that joined without the tag would be
a normal tailnet member with the account owner's full access; the
setup never does that, and the health check (`doctor.sh`) fails a
node that does not carry the tag.

Several VMs use the same tag, each with its own hostname. The
policy is written once: it covers every `tag:muse` device, and
those devices cannot reach each other either.

To apply it, the user works in the Tailscale admin console,
under **Access Controls** (the policy editor). Which path to
take depends on the state of the existing policy. The
complete example policy is
[files/tailscale/policy.jsonc](files/tailscale/policy.jsonc),
written in Tailscale's `grants` syntax.

**If the tailnet holds only your own devices, none of them
tagged, and the policy has no rules you wrote**, replace the
policy wholesale with the contents of that file. Then replace
`your-own-login@example.com` in its `tests` section with your
own Tailscale login, in both places.

**Otherwise, merge.** Merging adds entries and changes one
thing: a rule whose source is `"*"`. A policy may hold an
`acls` section, a `grants` section, or both; Tailscale accepts
both in one file. The steps, all taken from the example file:

1. In `tagOwners`, add the entry
   `"tag:muse": ["autogroup:member"]`.
2. Make sure no rule, in `acls` or in `grants`, has `"*"` as a
   source. Tailscale's default policy is one such rule, in
   `acls`: `"src": ["*"]` to `"dst": ["*:*"]`, and `*` means
   every device, tagged ones included, so with it in place a
   tagged VM can still reach everything on the tailnet. Change
   each such `"*"` source to `"autogroup:member"`. Your own
   devices keep the access they have; other tagged devices do
   not, see the warning below.
3. Add this entry to the `grants` array, creating the array if
   the policy has none:

   ```jsonc
   {
       "src": ["autogroup:member"],
       "dst": ["tag:muse"],
       "ip":  ["tcp:22", "tcp:8080"],
   },
   ```

   It lets your devices reach the VM for SSH and the API
   Bridge, and nothing else. Without the bridge, `"tcp:22"`
   alone is enough.
4. Add this entry to the `ssh` array:

   ```jsonc
   {
       "action": "accept",
       "src":    ["autogroup:member"],
       "dst":    ["tag:muse"],
       "users":  ["autogroup:nonroot", "root"],
   },
   ```

   The example file's second SSH rule (the `autogroup:self`
   check rule) is part of the default policy already; add it
   only if it is missing.
5. Add the two entries from the file's `tests` array to the
   policy's `tests` (creating the array if it has none),
   replacing `your-own-login@example.com` with your own
   Tailscale login. Do not leave the tests out: they are what
   proves the VM can reach nothing, and what stops a later
   edit from undoing it.

The property that must hold on either path, and the whole
mechanism of the policy: `tag:muse` appears as a source in no
rule anywhere.

Either way, finish with:

1. Save. Tailscale evaluates the policy's `tests` on save
   and refuses to save if any check fails. A refusal that
   names `tag:muse` means some rule still lets it out,
   usually a `"*"` source left from merge step 2.
2. Tell Muse the policy is saved. Muse then joins the VM with
   `--advertise-tags=tag:muse`, and you approve its login
   link.

Warning, for both paths: a tagged device other than a Muse VM
(a server, say) is reached by no rule of the example policy
and is a source in none, so after replacing the policy, or
after merge step 2, it is cut off. Give each such tag grants
of its own: one with your devices as the source and the tag
as the destination, and one with the tag as the source for
whatever it must reach. Do not add `tag:muse` as a source.

## Optional module: outbound tailnet access

Off by default, and not part of the core setup. For tailnets
whose policy deliberately lets a Muse VM initiate connections
(for example, several VMs that should reach each other), this
module installs local proxies in `tailscaled` and SSH settings
that route through it. It changes nothing on its own: under the
required receive-only policy every such connection still fails,
because `tag:muse` is a source in no rule. Enabling it means
editing that policy to name what the VM may reach, which gives
up the receive-only property for exactly those destinations.
INSTALL.md section 12 covers it.

## Translations

The English documents in this repository are the canonical
version. Community translations are welcome and are maintained
by their translators, in their own forks or as
`README.<language>.md` / `QUICKSTART.<language>.md` files that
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
