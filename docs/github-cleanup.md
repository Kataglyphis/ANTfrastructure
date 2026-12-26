# The daily GitHub cleanup

`linux/scripts/github_cleanup.py` deletes what piles up in every active repository of the owner. A Windows task runs it each morning.
Forks, archived repositories and the three `onnxruntime` copies are left alone. A new repository is covered from its first day.

## What goes and what stays

| Kind | Goes | Stays |
| --- | --- | --- |
| Workflow runs, with logs | finished more than 30 days ago | the newest run of each workflow, a release's runs, a run whose artifact stays |
| Artifacts | older than 14 days | the newest of each name on a permanent branch, a release's artifacts |
| Caches | those of a closed pull request or a deleted branch | every other cache |
| Branches | every commit is in the default branch, and the last one is over 3 days old | permanent and protected branches, open pull requests, unmerged work |

Permanent branches are the default branch, `main`, `master`, `develop`, `gh-pages` and `release/*`. Releases and tags are never touched.
A branch with commits of its own is named in the report, never deleted.

## Run it

```bash
python linux/scripts/github_cleanup.py                     # report only
python linux/scripts/github_cleanup.py --repo OxidANT      # one repository
python linux/scripts/github_cleanup.py --apply             # delete
```

It uses the login of the GitHub CLI, or `GH_TOKEN`. GitHub allows 5000 requests an hour, shared with every other tool of that
login. The cleanup stops when 1500 are left, and the next run goes on. A delete that GitHub refuses makes the run fail.

## Install the task

On one Windows host, without admin rights:

```powershell
pwsh -File windows\scripts\host\Install-GithubCleanup.ps1               # daily at 05:15; a missed start is caught up
Unregister-ScheduledTask -TaskName 'ANTfrastructure GitHub cleanup'     # take the task off
```

The task runs a copy in `%LOCALAPPDATA%\ANTfrastructure\github-cleanup`, so run the installer again after a change to the script.
`last-run.log` in that folder holds the last report.

Container images have their own cleanup: `ghcr-cleanup.yml`, see [linux-host-setup.md § B8](linux-host-setup.md#b8-ghcr-registry-hygiene).
