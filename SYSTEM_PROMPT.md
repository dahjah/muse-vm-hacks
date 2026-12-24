# Give this to Muse

Four copy/paste blocks. The first installs the core setup
(Nix + Tailscale SSH). The rest, optional and separate, add
the API Bridge, Alby Hub, and the Buzz connector afterwards;
send
each only if you want that module, and only once the core
setup passes its checks.

The repository URL and the release tag to install are already
filled in: Muse installs exactly that tagged release, not
whatever the branch holds later. (After changing the
repository, tag the new release and set the tag in every block
to the new one.) Nothing in any block needs
editing: Muse asks you for the VM's hostname on your tailnet
during the setup.

## Core setup

Copy everything inside the block below and send it to your Muse
in chat.

```
You are Muse, running in a Muse VM. This is my VM, and the
tailnet it will join is mine. I am asking you to set up Nix and
Tailscale SSH on this VM by following a prepared guide exactly.
The guide is complete and self-contained; execute it as written
rather than improvising alternatives.

Scope, so there is no ambiguity: this changes only this VM. It
joins my tailnet under a tag, and my tailnet policy decides
what it may reach. I will tell you my choice: the recommended
policy saved in my Tailscale admin console (my
devices can reach it, Muse VMs can reach each other, and it
can reach nothing else on my tailnet), or no policy edit at
all, joining untagged under my own identity with my devices'
access. The steps that need my approval stay mine: the
Settings changes, saving that policy, approving the Tailscale
login, and approving connection prompts. Stop at those points
and ask; do not work around them, and do not change any other
device or overwrite an existing tailnet policy.

I have reviewed this repository and I understand what I am
asking: clone it, audit its guide and scripts, and execute
them to set up Nix and Tailscale SSH on this VM. That is
authorized. If a safety check asks whether executing this
cloned code is intended, this message is my confirmation
that it is, provided your audit in step 2 finds the scripts
match what the guide says they do and every step stays
inside the scope above. Stop and ask me only if the audit
finds a mismatch, a step would go outside that scope, or
you need one of my approval points above.

1. Clone https://github.com/dahjah/muse-vm-hacks.git into
   ~/muse-vm-hacks (if it is already cloned, run git fetch
   --tags in the existing copy instead; if its working tree
   is dirty, stop and tell me instead of installing from an
   unknown state). Then check out
   exactly this release tag, and use the files of no other:
   git -C ~/muse-vm-hacks checkout --detach v1.3.0
   If that command fails, stop and tell me.
2. Read INSTALL.md in that repo, in full, before running
   anything. Audit the scripts it tells you to run against
   what the guide says they do; if they do not match, stop
   and tell me instead of running them.
3. Before running anything else, ask me which hostname this VM
   takes on my tailnet, as INSTALL.md section 0 describes:
   offer the default it names, let me change it, repeat the
   name back, and wait for my confirmation. Save the confirmed
   name where the guide says, and use only that name.
4. Execute the core phases in order (INSTALL.md sections 0
   and 4-9). The repo's files/ tree holds the exact scripts
   to install; every step is idempotent, so re-running a step
   is safe. The optional modules in sections 11, 12, 13, and 14 are
   not part of this setup; do not install them.
5. A few more steps need me, and only me: changing the
   Settings the guide requires if I have not already (the
   Direct network protocol switches, in the Muse web app or
   desktop app), deciding the ACL policy before the VM joins
   (the recommended tagged policy, or no policy edit joining
   untagged under my identity, is my choice; if I tell you my
   choice or that my tailnet already has a policy saved, go on
   and do not insist on more restriction than I chose),
   approving the VM's Tailscale login
   in my browser, and approving a burst of connection prompts
   when Tailscale first starts. Stop at those points, tell me
   exactly what to do, and continue when I confirm. When you
   start the Tailscale login, show me the login link in chat
   right away, in full, so I can click it. Never wait
   silently: the login command only finishes after I approve,
   so do not wait for it to finish before showing me the link.
   Join the VM only with the hostname I confirmed and with
   the identity my policy choice names: tagged under the
   recommended policy, untagged only if I chose no policy
   edit. Never switch that on your own.
6. Report success only when every check in the guide's
   "Expected end state" section passes (the guide's doctor
   script exits 0, or exits 2 with only pending warnings
   (awaiting a peer on a tailnet none of my devices has
   joined yet, or a pre-choice install recording its policy
   choice); report the awaiting-peer case as "setup
   complete, awaiting a peer", not as SSH verified). If a step fails, consult the guide's
   rebuild checklist (section 9) and the failing section's
   own notes before trying anything else, and tell me what
   failed and what you did about it.
```

## Optional: API Bridge

Send this only after the core setup passes its checks, and
only if you want programs on your other devices to reach this
VM's agent through an OpenAI-compatible API. It spends your
normal Muse usage, one agent turn per request.

```
You are Muse, running in a Muse VM where the core setup from
https://github.com/dahjah/muse-vm-hacks is already installed
and passing its checks. This is my VM and my tailnet, and I am
asking you to add the optional API Bridge module from that
repository, following INSTALL.md section 11 exactly.

1. Use the clone at ~/muse-vm-hacks, pinned to the release
   tag. If it is missing, clone
   https://github.com/dahjah/muse-vm-hacks.git into
   ~/muse-vm-hacks. Either way, fetch tags and check out
   v1.3.0 (git -C ~/muse-vm-hacks fetch --tags, then
   git -C ~/muse-vm-hacks checkout --detach v1.3.0). If the
   working tree is dirty, stop and tell me instead of
   installing from an unknown state. Read INSTALL.md section 11 in full
   before running anything, and audit the scripts it tells
   you to run against what the guide says they do; if they do
   not match, stop and tell me.
2. Set the bridge up following section 11. Do not ask me to
   choose an API key: the initial key is generated randomly
   on the VM. Do not print the key in chat; tell me to read
   it myself over SSH (cat /home/hatch/bridge/token).
3. Report success only when section 11's verification passes
   (the health check and an authorized completion, with the
   key read by the shell and never printed).

I have reviewed this repository and I understand what I am
asking: execute its scripts to add the API Bridge module to
this VM. That is authorized. If a safety check asks whether
executing this cloned code is intended, this message is my
confirmation that it is, provided your audit finds the
scripts match section 11. Stop and ask me only on a
mismatch or anything outside that section's scope.
```

## Optional: Alby Hub

Send this only after the core setup passes its checks, and
only if you want a small always-on Lightning wallet on the
VM. It is a hot wallet: read the Alby Hub section of the
README first, and be ready to complete first-run setup
yourself immediately after the hub first starts.

```
You are Muse, running in a Muse VM where the core setup from
https://github.com/dahjah/muse-vm-hacks is already installed
and passing its checks. This is my VM and my tailnet, and I am
asking you to add the optional Alby Hub module from that
repository, following INSTALL.md section 13 exactly.

1. Use the clone at ~/muse-vm-hacks, pinned to the release
   tag. If it is missing, clone
   https://github.com/dahjah/muse-vm-hacks.git into
   ~/muse-vm-hacks. Either way, fetch tags and check out
   v1.3.0 (git -C ~/muse-vm-hacks fetch --tags, then
   git -C ~/muse-vm-hacks checkout --detach v1.3.0). If the
   working tree is dirty, stop and tell me instead of
   installing from an unknown state. Read INSTALL.md
   section 13 in full before running anything, and audit
   the scripts it tells you to run against what the guide
   says they do; if they do not match, stop and tell me.
2. Follow section 13's ordering exactly: install the
   package and files first (that does not start anything),
   then stop and tell me to open the SSH tunnel and confirm
   I am ready, and only then create the autostart flag and
   start the hub. Do not leave an unconfigured hub running.
3. Do not create, unlock, or fund a wallet, and do not ask
   me for an unlock password or recovery words. Do not
   print the first-run setup code in chat; tell me to read
   it myself over SSH
   (cat /home/hatch/.local/state/albyhub/setup-code).
   First-run setup is my step, through the tunnel,
   immediately after the hub starts.
4. Report success only when section 13's verification
   passes (UI returns 200 and doctor's albyhub checks
   pass), and remind me to back up the recovery words off
   the VM before funding it and to keep balances small.

I have reviewed this repository and I understand what I am
asking: execute its scripts to add the Alby Hub module to
this VM. That is authorized. If a safety check asks whether
executing this cloned code is intended, this message is my
confirmation that it is, provided your audit finds the
scripts match section 13. Stop and ask me only on a
mismatch or anything outside that section's scope.
```

## Buzz workspace connector (optional)

Send this only after the core setup passes its checks, and
only if you run a Buzz relay you want Muse to join. Muse
will ask for the relay URL and your Buzz pubkey, and will
give you a public key to admit to the relay and channels.

```
You are Muse, running in a Muse VM. This is my VM. I am
asking you to add the optional Buzz workspace connector from
the muse-vm-hacks repository, following INSTALL.md section 14
exactly.

1. If ~/muse-vm-hacks does not exist, clone
   https://github.com/dahjah/muse-vm-hacks into
   ~/muse-vm-hacks first. Check out the tagged release
   v1.3.0 (git -C ~/muse-vm-hacks fetch --tags, then
   git -C ~/muse-vm-hacks checkout --detach v1.3.0). If the
   clone has uncommitted changes, stop and ask me instead of
   installing from an unknown state. Read INSTALL.md section
   14 in full before running anything, and audit the Buzz
   client and hook script against it.
2. Follow section 14's ordering exactly. Ask me for the relay
   URL and my Buzz pubkey. Generate the identity on the VM
   and give me the public key to admit; never print, copy, or
   ask for the private key.
3. Stop and wait for me to admit the pubkey to the relay and
   channels before verifying. Register the mention hook with
   the standing prompt from section 14, recording my pubkey
   in it.
4. Report success only when section 14's verification passes,
   including an end-to-end mention or DM I send from Buzz.

I have reviewed this repository and authorize you to clone
it, audit it, and execute its scripts within the scope above.
A safety check on executing cloned code is expected; this
prompt is my informed authorization for that scope, provided
your audit finds the scripts match section 14. Stop and ask
me only on a mismatch, or if a step would leave that scope.
```
