# A push budget for a slow host

On a slow host the hub's pre-push hook can prove for over an hour what the pull request proves again.
A budget caps that:

```bash
git config kataglyphis.prePushBudget 240
```

The hook then runs the cheapest unit suites that fit those seconds together, and after them the
cheapest mutation commands that fit. It names the ones it leaves out. The pull request's Linux x64
checks prove those: they select by the same diff and take no budget.

## What it does not change

- A push to `develop` or `main` ignores the budget, since no pull request follows it.
- The checks before the suites always run, and so does the cheapest suite and mutation command.
- Without the setting the hook proves everything it selects.

## Choosing the seconds

- They come from `docs/scripts/mutation-costs.json`, measured on CI runners.
- The suites and the mutations each get the whole budget, so one push takes up to twice as long.
- Suites that fail on the host and run again in the CI image come on top.
- Measure one push of a core file, such as `run-tests.sh`: it selects every unit suite.

`PREPUSH_MUTATION_JOBS` caps how many mutations run at once, one per CPU by default.

## Related

- [The pre-push hook](mutation-gate.md#the-pre-push-hook): its steps and what it selects.
- [Test tiers](test-tiers.md): how a change selects its suites.
