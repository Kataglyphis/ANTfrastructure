# Scheduled Renovate report on the Snapdragon

Every third day the Snapdragon runs the Renovate fleet in report mode over every owned repository, and keeps the log. It applies nothing. `--apply` stays a manual step the owner asks for, as [dependency-updates.md](dependency-updates.md) says.

## What runs

Windows Task Scheduler starts `wsl.exe` every third day at 06:00 local time, counted from the first run. WSL runs `linux/scripts/renovate-scheduled-report.sh` in the hub clone, which calls:

```
renovate-fleet.sh --github-owned --checkout-dir <parent of the hub> --timeout 1800
```

| Exit | Meaning | Task result |
| --- | --- | --- |
| 0 | every repo completed, nothing waiting | success |
| 2 | every repo completed, an update waiting | success |
| 1 | a repo did not complete, or the run was interrupted | failure |

The wrapper stops the run after eight hours, and the task has the same limit.

## Where the result is

`logs/renovate-fleet-<UTC time>.log` in the hub clone. `logs/renovate-fleet-latest.log` points at the newest log. `logs/` is git-ignored.

## One-time setup on the Snapdragon

1. In WSL, clone every owned repository into one directory, the hub included. The fleet refuses to run while one is missing.

   ```
   mkdir -p ~/src && cd ~/src
   gh repo list Kataglyphis --source --no-archived --limit 200 --json name --jq '.[].name' |
     while read -r name; do gh repo clone "Kataglyphis/${name}" "${name}"; done
   ```

2. Log in to GitHub once with `gh auth login`. The fleet needs `gh`, `git`, `python3`, `flock` and `timeout`.
3. Run the report once by hand, then read its log:

   ```
   bash ~/src/ANTfrastructure/linux/scripts/renovate-scheduled-report.sh
   less ~/src/ANTfrastructure/logs/renovate-fleet-latest.log
   ```

4. Register the task from WSL, using PowerShell 7 on the Windows side. Add `-Distro <name>` when the WSL distro is not the default:

   ```
   pwsh.exe -NoProfile -File "$(wslpath -w ~/src/ANTfrastructure/windows/scripts/host/Install-RenovateReportTask.ps1)" -HubPath "$HOME/src/ANTfrastructure"
   ```

5. Start the task once from PowerShell with `Start-ScheduledTask -TaskName 'ANTfrastructure Renovate report'`, and check that `LastTaskResult` is 0. Run the installer with `-Remove` to delete the task.

## Limits

- The task runs only while the user is logged on. After a reboot it runs at the next logon if it missed its time.
- The Linux side is tested with a stub fleet run. The Renovate run on aarch64 WSL and the PowerShell installer on Windows are not tested yet. The first log is the check.
- A repo that cannot finish makes the run exit 1. Its log says why.
