const test = require('node:test');
const assert = require('node:assert/strict');
const {execFileSync} = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const publish = require('./screenshots.cjs');

const head = 'a'.repeat(40);
const base = 'b'.repeat(40);
const start = '<!-- factory:ui-screenshots:start -->';
const end = '<!-- factory:ui-screenshots:end -->';
const plannedSkip = [{name: 'plan', conclusion: 'success'}, {name: 'screenshots', conclusion: 'skipped'}];

function fixture({jobs = [], artifacts = [], zip, body = 'Description', latest = [], changedHead = false} = {}) {
  const calls = [];
  const run = {
    id: 42, run_attempt: 1, event: 'pull_request', conclusion: 'success',
    path: '.github/workflows/pr-screenshots.yml', head_sha: head,
    head_repository: {full_name: 'owner/repo'}, pull_requests: [{number: 7}],
  };
  const pr = {
    number: 7, state: 'open', body, base: {ref: 'main'},
    head: {sha: head, ref: 'topic', repo: {full_name: 'owner/repo'}},
  };
  let prReads = 0;
  const listArtifacts = () => {};
  const listJobs = () => {};
  const listRuns = () => {};
  const updates = [];
  const blobs = [];
  return {
    calls, updates, blobs,
    github: {
      rest: {
        git: {
          getRef: async () => { throw {status: 404}; },
          createBlob: async ({content}) => { blobs.push(content); return {data: {sha: 'blob'}}; },
          createTree: async () => ({data: {sha: 'tree'}}),
          createCommit: async () => ({data: {sha: 'c'.repeat(40)}}),
          createRef: async () => {},
        },
        actions: {
          listWorkflowRunArtifacts: listArtifacts, listJobsForWorkflowRun: listJobs,
          listWorkflowRuns: listRuns, downloadArtifact: async () => ({data: zip}),
        },
        pulls: {
          get: async () => {
            if (++prReads > 1 && changedHead) return {data: {...pr, head: {...pr.head, sha: base}}};
            return {data: pr};
          },
          update: async ({body: newBody}) => { updates.push(newBody); pr.body = newBody; },
        },
      },
      paginate: async (method, options) => {
        calls.push(options);
        if (method === listArtifacts) return zip ? [{id: 2, name: 'pr-screenshots', size_in_bytes: zip.length}] : artifacts;
        if (method === listJobs) return jobs;
        if (method === listRuns) return latest;
        throw Error('Unexpected API call');
      },
    },
    context: {repo: {owner: 'owner', repo: 'repo'}, eventName: 'workflow_run', payload: {workflow_run: run}},
    core: {info: () => {}},
  };
}

function zipOf(files) {
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'screenshot-test-'));
  try {
    for (const [name, value] of Object.entries(files)) {
      const destination = path.join(temporary, name);
      fs.mkdirSync(path.dirname(destination), {recursive: true});
      fs.writeFileSync(destination, Buffer.isBuffer(value) ? value : JSON.stringify(value));
    }
    execFileSync('zip', ['-q', 'artifact.zip', ...Object.keys(files)], {cwd: temporary});
    return fs.readFileSync(path.join(temporary, 'artifact.zip'));
  } finally {
    fs.rmSync(temporary, {recursive: true, force: true});
  }
}

function capture({changed = true} = {}) {
  const files = {'context.json': {pr: 7, head, base, base_ref: 'main', capture: true}};
  const add = (phase, scene, language, bytes, pixel) => {
    const file = `${scene}@${language}.png`;
    // The publisher checks provenance, sizes and checksums; the capture tool tests decoded PNGs.
    const data = Buffer.alloc(2000, bytes);
    Buffer.from('89504e470d0a1a0a', 'hex').copy(data);
    data.writeUInt32BE(1360, 16);
    data.writeUInt32BE(900, 20);
    files[`${phase}/${file}`] = data;
    files[`${phase}/manifest.json`].images.push({
      scene, language, file, size: [1360, 900],
      sha256: crypto.createHash('sha256').update(data).digest('hex'),
      pixel_sha256: pixel.repeat(64),
    });
  };
  for (const phase of ['before', 'after']) {
    files[`${phase}/manifest.json`] = {phase, images: [], unavailable: []};
    for (const language of ['de', 'en']) add(phase, 'launch', language, phase === 'before' ? 1 : 2, 'a');
    add(phase, 'payments', 'de', phase === 'before' ? 3 : 4, changed && phase === 'after' ? 'c' : 'b');
  }
  if (changed) {
    files['before/manifest.json'].unavailable.push({scene: 'walkthrough', language: 'de'});
    add('after', 'walkthrough', 'de', 5, 'd');
  }
  return zipOf(files);
}

test('only GitHub-confirmed legacy capture skips may omit artifacts', async () => {
  const input = fixture({jobs: plannedSkip});
  await publish(input);
  assert.equal(input.calls[1].filter, 'latest');
  assert.deepEqual(input.updates, []);
  for (const jobs of [[], [{name: 'plan', conclusion: 'failure'}, {name: 'screenshots', conclusion: 'skipped'}],
    [{name: 'plan', conclusion: 'success'}, {name: 'screenshots', conclusion: 'failure'}],
    [{name: 'plan', conclusion: 'success'}, {name: 'screenshots', conclusion: 'success'}]]) {
    await assert.rejects(publish(fixture({jobs})), /Missing or oversized screenshot artifact/);
  }
});

test('oversized or expired artifacts cannot bypass validation', async () => {
  await assert.rejects(publish(fixture({artifacts: [{name: 'pr-screenshots', size_in_bytes: 81 * 1024 * 1024}]})), /oversized/);
  await assert.rejects(publish(fixture({artifacts: [{name: 'pr-screenshots', expired: true}]})), /Missing/);
});

test('description replaces the managed section with changed and new scenes only', async () => {
  const input = fixture({zip: capture(), body: `Description\n\n${start}\nOld images\n${end}\n\nAuthor notes`});
  await publish(input);
  assert.equal(input.updates.length, 1);
  const [updated] = input.updates;
  assert.ok(updated.startsWith(`Description\n\n${start}\n## UI screenshots\n`));
  assert.ok(updated.endsWith(`${end}\n\nAuthor notes`));
  assert.match(updated, /!\[payments@de before\].+!\[payments@de after\]/);
  assert.match(updated, /walkthrough@de \| New scene \| !\[walkthrough@de after\]/);
  assert.doesNotMatch(updated, /Old images|launch@/);
  assert.equal(input.blobs.length, 3);
  await publish(input);
  assert.equal(input.updates.length, 1, 'rerunning the same evidence does not rewrite the PR');
});

test('an unchanged render or a verified skip removes an old section without storing images', async () => {
  const skip = zipOf({'context.json': {pr: 7, head, base_ref: 'main', capture: false}});
  for (const zip of [skip, capture({changed: false})]) {
    const input = fixture({zip, jobs: plannedSkip, body: `Description\n\n${start}\nOld images\n${end}`});
    await publish(input);
    assert.deepEqual(input.updates, ['Description']);
    assert.deepEqual(input.blobs, []);
  }
  await assert.rejects(publish(fixture({zip: skip})), /unverified capture skip/);
});

test('a superseded run cannot overwrite the description', async () => {
  const latest = [{id: 43, head_repository: {full_name: 'owner/repo'}, pull_requests: [{number: 7}]}];
  const zip = capture();
  const superseded = fixture({zip, latest});
  await publish(superseded);
  assert.deepEqual(superseded.blobs, []);
  assert.deepEqual(superseded.updates, []);
  const pushedDuringPublication = fixture({zip, changedHead: true});
  await publish(pushedDuringPublication);
  assert.deepEqual(pushedDuringPublication.updates, []);
});
