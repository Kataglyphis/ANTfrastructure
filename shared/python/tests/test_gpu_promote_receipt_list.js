// Runs the step of gpu-promote.yml that lists the filed hand receipts, with a fake GitHub.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const workflow = fs.readFileSync(path.join(__dirname, '../../../.github/workflows/gpu-promote.yml'), 'utf8');
const match = workflow.match(/          script: \|\r?\n([\s\S]*?)\r?\n\r?\n      - name: Pick the newest/);
assert(match, 'missing the script that lists the receipts');
const source = match[1].split(/\r?\n/).map(line => line.replace(/^ {12}/, '')).join('\n');
const AsyncFunction = Object.getPrototypeOf(async function () {}).constructor;
const list = new AsyncFunction('github', 'context', 'process', 'require', source);

const repo = {owner: 'Owner', repo: 'App'};
const wanted = 'gpu-hand-receipt-4711-2-linux-nvidia-x64';
const run = (id, change = {}) => ({
  id, path: '.github/workflows/gpu-receipt.yml', repository: {full_name: 'Owner/App'},
  actor: {login: 'Owner'}, triggering_actor: {login: 'someone'}, ...change
});
const artifact = (id, change = {}) => ({id, name: wanted, expired: false, ...change});

async function filed(runs, artifacts) {
  const temp = fs.mkdtempSync(path.join(os.tmpdir(), 'gpu-hand-runs-'));
  const actions = {
    listWorkflowRuns: 'runs',
    listWorkflowRunArtifacts: async args => {
      const {run_id: id, ...rest} = args;
      assert.deepEqual(rest, {...repo, name: wanted});
      return {data: {artifacts: artifacts[id] ?? []}};
    }
  };
  const paginate = async (method, args) => {
    assert.equal(method, 'runs');
    assert.deepEqual(args, {...repo, workflow_id: 'gpu-receipt.yml', event: 'workflow_dispatch', status: 'success', per_page: 100});
    return runs;
  };
  const env = {RECEIPT_WORKFLOW: 'gpu-receipt.yml', HAND_RECEIPT: wanted, RUNNER_TEMP: temp};
  await list({rest: {actions}, paginate}, {repo}, {env}, require);
  return JSON.parse(fs.readFileSync(path.join(temp, 'hand-runs.json'), 'utf8'));
}

(async () => {
  assert.deepEqual(await filed([run(9), run(8)], {9: [artifact(90)], 8: [artifact(80)]}), [
    {run_id: 9, artifact_id: 90, actor: 'Owner', triggering_actor: 'someone'},
    {run_id: 8, artifact_id: 80, actor: 'Owner', triggering_actor: 'someone'}
  ]);
  const one = {9: [artifact(90)]};
  assert.deepEqual(await filed([], {}), []);
  assert.deepEqual(await filed([run(9)], {}), []);
  assert.deepEqual(await filed([run(9, {path: '.github/workflows/other.yml'})], one), []);
  assert.deepEqual(await filed([run(9, {repository: {full_name: 'Fork/App'}})], one), []);
  assert.deepEqual(await filed([run(9)], {9: [artifact(90, {expired: true})]}), []);
  assert.deepEqual(await filed([run(9)], {9: [artifact(90, {name: `${wanted}-old`})]}), []);
  assert.deepEqual(await filed([run(9)], {9: [artifact(90), artifact(91)]}), []);
  // A deleted account has no login, and the choice after this step then takes the run for nobody's.
  assert.deepEqual(await filed([run(9, {actor: null, triggering_actor: undefined})], one), [
    {run_id: 9, artifact_id: 90, actor: '', triggering_actor: ''}
  ]);
  process.stdout.write('GPU hand receipt list fixtures passed\n');
})().catch(error => { process.stderr.write(`${error.stack}\n`); process.exitCode = 1; });
