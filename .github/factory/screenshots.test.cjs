const test = require('node:test');
const assert = require('node:assert/strict');
const publish = require('./screenshots.cjs');

function fixture(jobs, artifacts = []) {
  const calls = [];
  const listArtifacts = () => {};
  const listJobs = () => {};
  return {
    calls,
    github: {
      rest: {
        git: {getRef: async () => { throw {status: 404}; }},
        actions: {listWorkflowRunArtifacts: listArtifacts, listJobsForWorkflowRun: listJobs},
      },
      paginate: async (method, options) => {
        calls.push(options);
        if (method === listArtifacts) return artifacts;
        if (method === listJobs) return jobs;
        throw Error('Unexpected API call');
      },
    },
    context: {repo: {owner: 'owner', repo: 'repo'}, eventName: 'workflow_run', payload: {
      workflow_run: {id: 42, event: 'pull_request', conclusion: 'success', path: '.github/workflows/pr-screenshots.yml'},
    }},
    core: {info: () => {}},
  };
}

test('only GitHub-confirmed intentional capture skips may omit artifacts', async () => {
  const input = fixture([{name: 'plan', conclusion: 'success'}, {name: 'screenshots', conclusion: 'skipped'}]);
  await publish(input);
  assert.equal(input.calls[1].filter, 'latest');
  for (const jobs of [[], [{name: 'plan', conclusion: 'failure'}, {name: 'screenshots', conclusion: 'skipped'}],
    [{name: 'plan', conclusion: 'success'}, {name: 'screenshots', conclusion: 'failure'}],
    [{name: 'plan', conclusion: 'success'}, {name: 'screenshots', conclusion: 'success'}]]) {
    await assert.rejects(publish(fixture(jobs)), /Missing or oversized screenshot artifact/);
  }
});

test('oversized or expired artifacts cannot bypass validation', async () => {
  await assert.rejects(publish(fixture([], [{name: 'pr-screenshots', size_in_bytes: 81 * 1024 * 1024}])), /oversized/);
  await assert.rejects(publish(fixture([], [{name: 'pr-screenshots', expired: true}])), /Missing/);
});
