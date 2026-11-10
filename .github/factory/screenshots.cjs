// Privileged publication reads artifact bytes only; it never checks out/runs PR code.
const {execFileSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const {approvingReviews} = require('./policy.cjs');

const branch = 'factory-screenshots';
const workflow = 'pr-screenshots.yml';
const startMarker = '<!-- factory:ui-screenshots:start -->';
const endMarker = '<!-- factory:ui-screenshots:end -->';
const sha = /^[a-f0-9]{40}$/;
const digest = /^[a-f0-9]{64}$/;
const filename = /^[a-z][a-z-]*@(de|en)\.png$/;
const maxImages = 160; // Per revision; the byte limits also bound archive and image size.

function withScreenshotSection(body, section) {
  const markers = [...body.matchAll(/^<!-- factory:ui-screenshots:(start|end) -->\r?$/gm)];
  const block = section ? `${startMarker}\n${section}\n${endMarker}` : '';
  if (!markers.length) {
    if (!block) return body;
    return body ? `${body}\n\n${block}` : block;
  }
  if (markers.length !== 2 || markers[0][1] !== 'start' || markers[1][1] !== 'end') {
    throw Error('Malformed screenshot section in PR description');
  }
  let start = markers[0].index;
  const end = markers[1].index + markers[1][0].trimEnd().length;
  if (!block && end === body.length && body.slice(Math.max(0, start - 2), start) === '\n\n') start -= 2;
  return body.slice(0, start) + block + body.slice(end);
}

async function getImageBranch(git, repo) {
  const ref = await git.getRef({...repo, ref: `heads/${branch}`}).catch(error => {
    if (error.status === 404) return null;
    throw error;
  });
  return ref ? (await git.getCommit({...repo, commit_sha: ref.data.object.sha})).data : null;
}

async function removeClosedImages(git, repo, prNumber) {
  const previous = await getImageBranch(git, repo);
  if (!previous) return;
  const directory = `pr-${prNumber}`;
  const {data} = await git.getTree({...repo, tree_sha: previous.tree.sha});
  if (!data.tree.some(item => item.path === directory && item.type === 'tree')) return;
  const {data: tree} = await git.createTree({
    ...repo, base_tree: previous.tree.sha,
    tree: [{path: directory, mode: '040000', type: 'tree', sha: null}],
  });
  const {data: commit} = await git.createCommit({
    ...repo, message: `Remove screenshots for PR #${prNumber}`, tree: tree.sha, parents: [previous.sha],
  });
  await git.updateRef({...repo, ref: `heads/${branch}`, sha: commit.sha, force: false});
}

async function captureSkipped(github, repo, run) {
  const jobs = await github.paginate(github.rest.actions.listJobsForWorkflowRun, {
    ...repo, run_id: run.id, filter: 'latest', per_page: 100,
  });
  return jobs.some(job => job.name === 'plan' && job.conclusion === 'success') &&
    jobs.some(job => job.name === 'screenshots' && job.conclusion === 'skipped');
}

function readImages(read, phase) {
  const manifest = JSON.parse(read(`${phase}/manifest.json`));
  if (manifest.phase !== phase || !Array.isArray(manifest.images) || manifest.images.length > maxImages) {
    throw Error('Invalid screenshot manifest');
  }
  const images = new Map();
  for (const item of manifest.images) {
    const {file, scene, language, pixel_sha256: pixels} = item;
    if (!filename.test(file) || file !== `${scene}@${language}.png` || images.has(file) ||
        (pixels !== undefined && !digest.test(pixels))) {
      throw Error('Invalid screenshot manifest entry');
    }
    const data = read(`${phase}/${file}`);
    if (data.subarray(0, 8).toString('hex') !== '89504e470d0a1a0a' || data.length < 2000 ||
        data.length > 10 * 1024 * 1024 || crypto.createHash('sha256').update(data).digest('hex') !== item.sha256) {
      throw Error('Invalid PNG/hash');
    }
    const width = data.readUInt32BE(16), height = data.readUInt32BE(20);
    if (width < 800 || width > 6000 || height < 500 || height > 4000 ||
        width !== item.size?.[0] || height !== item.size?.[1]) {
      throw Error('Invalid PNG dimensions');
    }
    images.set(file, {data, pixels, sha256: item.sha256});
  }
  return {images, unavailable: manifest.unavailable};
}

function changedImages(read) {
  const {images: before, unavailable} = readImages(read, 'before');
  const {images: after} = readImages(read, 'after');
  if (!after.has('launch@de.png') || !after.has('launch@en.png')) throw Error('Missing bilingual launch smoke');
  const missing = new Set((unavailable ?? []).map(item => `${item.scene}@${item.language}.png`));
  return [...after.keys()].sort().flatMap(file => {
    const left = before.get(file), right = after.get(file);
    if (!left && !missing.has(file)) throw Error(`Missing before screenshot: ${file}`);
    const identical = left && (left.sha256 === right.sha256 || (left.pixels && left.pixels === right.pixels));
    return identical ? [] : [{file, before: left, after: right}];
  });
}

async function storeImages(git, repo, pr, changes) {
  const previous = await getImageBranch(git, repo);
  const directory = `pr-${pr.number}/${pr.head.sha}`;
  const entries = [];
  for (const change of changes) {
    for (const phase of ['before', 'after']) {
      if (!change[phase]) continue;
      const {data: blob} = await git.createBlob({
        ...repo, content: change[phase].data.toString('base64'), encoding: 'base64',
      });
      entries.push({path: `${directory}/${phase}/${change.file}`, mode: '100644', type: 'blob', sha: blob.sha});
    }
  }
  const {data: tree} = await git.createTree({...repo, ...(previous ? {base_tree: previous.tree.sha} : {}), tree: entries});
  let revision = previous?.sha;
  if (tree.sha !== previous?.tree.sha) {
    const {data: commit} = await git.createCommit({
      ...repo, message: `Screenshots for #${pr.number} at ${pr.head.sha}`,
      tree: tree.sha, parents: previous ? [previous.sha] : [],
    });
    revision = commit.sha;
    if (previous) await git.updateRef({...repo, ref: `heads/${branch}`, sha: revision, force: false});
    else await git.createRef({...repo, ref: `refs/heads/${branch}`, sha: revision});
  }
  return (phase, file) => `https://github.com/${repo.owner}/${repo.repo}/blob/${revision}/${directory}/${phase}/${file}?raw=true`;
}

function renderSection(pr, base, changes, imageUrl) {
  const rows = changes.map(({file, before}) => {
    const scene = file.slice(0, -4);
    const left = before ? `![${scene} before](${imageUrl('before', file)})` : 'New scene';
    return `| ${scene} | ${left} | ![${scene} after](${imageUrl('after', file)}) |`;
  });
  return [
    '## UI screenshots',
    '',
    `PR commit \`${pr.head.sha}\`, compared with merge base \`${base}\`.`,
    '',
    '| Scene | Before | After |',
    '| --- | --- | --- |',
    ...rows,
  ].join('\n');
}

module.exports = async ({github, context, core}) => {
  const repo = context.repo;
  const {git, actions, pulls, repos} = github.rest;
  if (context.eventName === 'pull_request_target') {
    return removeClosedImages(git, repo, context.issue.number);
  }
  const run = context.payload.workflow_run;
  if (run.event !== 'pull_request' || run.conclusion !== 'success' || run.path !== `.github/workflows/${workflow}`) return;

  const artifacts = await github.paginate(actions.listWorkflowRunArtifacts, {...repo, run_id: run.id, per_page: 100});
  const artifact = artifacts.find(item => item.name === 'pr-screenshots' && !item.expired);
  if (!artifact && await captureSkipped(github, repo, run)) {
    // Runs from before the planner uploaded skip metadata have no description to update.
    core.info('Screenshot capture was deliberately skipped without a plan artifact');
    return;
  }
  if (!artifact || artifact.size_in_bytes > 80 * 1024 * 1024) throw Error('Missing or oversized screenshot artifact');
  const zip = await actions.downloadArtifact({...repo, artifact_id: artifact.id, archive_format: 'zip'});
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(), 'factory-images-'));
  try {
    const archive = path.join(temporary, 'images.zip');
    fs.writeFileSync(archive, Buffer.from(zip.data));
    const entries = execFileSync('unzip', ['-Z1', archive], {encoding: 'utf8', maxBuffer: 100000})
      .trim().split('\n').filter(entry => !entry.endsWith('/'));
    const allowed = /^(context\.json|(?:before|after)\/(?:manifest\.json|[a-z][a-z-]*@(de|en)\.png))$/;
    if (entries.length > 2 * maxImages + 3 || new Set(entries).size !== entries.length ||
        entries.some(entry => !allowed.test(entry))) throw Error('Unexpected screenshot artifact paths');
    const read = name => {
      if (!entries.includes(name)) throw Error(`Missing artifact member ${name}`);
      return execFileSync('unzip', ['-p', archive, name], {maxBuffer: 12 * 1024 * 1024});
    };

    const metadata = JSON.parse(read('context.json'));
    const skipped = metadata.capture === false;
    if (!Number.isSafeInteger(metadata.pr) || metadata.pr <= 0 || !sha.test(metadata.head) ||
        metadata.head !== run.head_sha || (!skipped && !sha.test(metadata.base))) {
      throw Error('Invalid screenshot provenance');
    }
    const getPR = async () => (await pulls.get({...repo, pull_number: metadata.pr})).data;
    const current = pr => pr.state === 'open' && pr.head.sha === run.head_sha &&
      pr.head.repo?.full_name === run.head_repository?.full_name &&
      (!metadata.base_ref || metadata.base_ref === pr.base.ref);
    const pr = await getPR();
    if (!current(pr)) return;

    // Authenticate the association through GitHub, never through the archive alone.
    const associated = run.pull_requests?.length ? run.pull_requests : await github.paginate(
      repos.listPullRequestsAssociatedWithCommit, {...repo, commit_sha: run.head_sha, per_page: 100},
    );
    if (!associated.some(item => item.number === pr.number)) throw Error('Run is not associated with this PR');
    if (pr.head.repo.full_name !== `${repo.owner}/${repo.repo}`) {
      const reviews = await github.paginate(pulls.listReviews, {...repo, pull_number: pr.number, per_page: 100});
      if (!approvingReviews(reviews, pr.head.sha, pr.user.login).some(review => review.user.login === repo.owner)) {
        core.info('Fork images remain in the read-only artifact until owner approval of this head');
        return;
      }
    }

    if (skipped && (entries.length !== 1 || !await captureSkipped(github, repo, run))) {
      throw Error('Screenshot artifact claims an unverified capture skip');
    }
    const changes = skipped ? [] : changedImages(read);
    const latest = await github.paginate(actions.listWorkflowRuns, {
      ...repo, workflow_id: workflow, event: 'pull_request', head_sha: run.head_sha, branch: pr.head.ref, per_page: 100,
    });
    // An edit to the scene selection can create a newer run for the same commit.
    if (latest.some(item => item.head_repository?.full_name === pr.head.repo.full_name &&
        (!item.pull_requests?.length || item.pull_requests.some(link => link.number === pr.number)) &&
        (item.id > run.id || (item.id === run.id && item.run_attempt > run.run_attempt)))) return;

    const section = changes.length ? renderSection(pr, metadata.base, changes, await storeImages(git, repo, pr, changes)) : '';
    const live = await getPR();
    if (!current(live)) return;
    const body = withScreenshotSection(live.body ?? '', section);
    if (body !== (live.body ?? '')) await pulls.update({...repo, pull_number: pr.number, body});
  } finally {
    fs.rmSync(temporary, {recursive: true, force: true});
  }
};
