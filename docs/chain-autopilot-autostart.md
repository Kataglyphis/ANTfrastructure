# Chain autopilot autostart

A loop started with `run-user-unit.sh` is a transient unit. A reboot or `wsl --shutdown` removes
it, and on WSL nothing starts the distro again. Two scripts close both gaps: an enabled user unit
on the Linux side, and a logon task on the Windows side. The loop itself is
[the chain autopilot](linux-cross-builds.md#the-chain-autopilot).

## The Linux unit

Non-root, from a login shell, so the unit keeps a `PATH` that reaches nerdctl:

```bash
linux/host-config/autopilot-autostart.sh --install --arches arm64   # write, enable, start
linux/host-config/autopilot-autostart.sh                             # status
linux/host-config/autopilot-autostart.sh --uninstall
```

- The unit is `chain-autopilot.service`. It runs `chain-autopilot.sh run` from the runner
  checkout (`--runner`, default `~/ap-runner`). State goes to `--state-dir`, default
  `<runner>/logs/autopilot`. Without `--arches` the loop keeps its own rotation.
- A missing runner is added as a detached worktree of the checkout the installer runs from.
- The start step runs the installer's own copy, as the reclaim timer does. That checkout must stay.

### The runner moves only at a unit start

Each chain already gets its own worktree at the tip, so the runner carries only the loop. The start
step fetches the remote branch and detaches the runner there. It refuses three things, and the
unit then fails and retries:

- a runner with local changes;
- a failed fetch, so the runner never moves to a stale `FETCH_HEAD`;
- a state lock another loop holds, so the runner never moves under a running loop.

### Restarts and stop

- `Restart=on-failure` waits 5 minutes, growing to an hour. A failing loop never restarts in a
  hot loop, and the start limit is off, so a long outage does not end the retries.
- `chain-autopilot.sh stop` ends the loop with status 0, so the unit stays ended. The loop deletes
  the stop file when it starts, so the unit has `ConditionPathExists=!<state>/stop`: a stop request
  holds across a reboot too. `--install` clears it, because an install means run.
- `--install` never restarts a running unit: that would kill its chain. A new unit file applies at
  the next start.
- `--uninstall` disables and removes the unit and leaves a running loop alone.

### Linger

Without linger the user manager waits for a login, and a booted WSL never makes one. `--install`
turns linger on. When logind refuses, it fails with the fix: `sudo loginctl enable-linger <user>`.

## The Windows logon task

Non-admin pwsh:

```pwsh
pwsh -File windows\scripts\host\Install-WslAutostartTask.ps1 -Distro Ubuntu-26.04 -ReportOnly
pwsh -File windows\scripts\host\Install-WslAutostartTask.ps1 -Distro Ubuntu-26.04
pwsh -File windows\scripts\host\Install-WslAutostartTask.ps1 -Distro Ubuntu-26.04 -Uninstall
```

- The task `ANTfrastructure WSL autostart` runs `wsl.exe -d <distro> --exec /bin/true` at your
  logon, as you, without elevation. The distro's systemd then starts its enabled user units.
- `/bin/true` returns at once. The distro stays up only with `instanceIdleTimeout=-1` under
  `[general]` in `%USERPROFILE%\.wslconfig`. The script refuses to register without it.
- It also refuses a distro that is not registered for your user.

## What is not covered

- The task starts at logon, not at boot. After a reboot nothing runs until you log on.
- A chain that a reboot interrupts keeps its attempt record, so the loop does not retry that arch
  on the same commit.
- The suites stub systemd, logind, git and the Task Scheduler. A real boot is checked by hand:
  `systemctl --user status chain-autopilot` after `wsl --shutdown` and a logon.
