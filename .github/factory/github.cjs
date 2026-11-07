// Used only from a checkout of the default branch in privileged jobs.
const policy = require('./policy.cjs');
async function apiContext(github, context) {
  const repo = context.repo;
  const all = (method, params) => github.paginate(method, {...repo, per_page:100, ...params});
  const issue = async number => (await github.rest.issues.get({...repo, issue_number:number})).data;
  const events = number => all(github.rest.issues.listEvents, {issue_number:number});
  const add = (number, labels) => github.rest.issues.addLabels({...repo, issue_number:number, labels});
  const remove = async (number, name) => { try { await github.rest.issues.removeLabel({...repo, issue_number:number, name}); } catch(e) { if(e.status!==404) throw e; } };
  const comment = (number, body) => github.rest.issues.createComment({...repo, issue_number:number, body});
  return {repo, all, issue, events, add, remove, comment};
}
async function linkedIssues(github, context, number) {
  const data = await github.graphql(`query($owner:String!,$name:String!,$number:Int!) { repository(owner:$owner,name:$name) { pullRequest(number:$number) { closingIssuesReferences(first:10) { nodes { number repository { nameWithOwner } } pageInfo { hasNextPage } } } } }`, {...context.repo, name:context.repo.repo, number});
  const refs = data.repository.pullRequest.closingIssuesReferences;
  if (refs.pageInfo.hasNextPage) throw Error('Too many closing issues');
  return refs.nodes.filter(x => x.repository.nameWithOwner === `${context.repo.owner}/${context.repo.repo}`);
}
async function successfulChecks(github, context, pr) {
  const {all} = await apiContext(github, context);
  const latest = new Map();
  for (const path of ['native.yml','pr-screenshots.yml']) {
    const runs = await all(github.rest.actions.listWorkflowRuns, {workflow_id:path, event:'pull_request', head_sha:pr.head.sha});
    const run = runs.sort((a,b) => b.id-a.id)[0];
    if (!run || run.status !== 'completed' || run.conclusion !== 'success' || run.head_repository.full_name !== pr.head.repo.full_name) return false;
    latest.set(path, run);
  }
  // Factory review/control jobs themselves can be running on this SHA. The
  // two required workflow results are checked above; GitHub's protected merge
  // endpoint enforces every additional branch/ruleset check without a bypass.
  const status = (await github.rest.repos.getCombinedStatusForRef({...context.repo, ref:pr.head.sha})).data;
  return status.total_count === 0 || status.state === 'success';
}
async function guardIssue({github, context, core}) {
  const {issue, events} = await apiContext(github, context);
  const current = await issue(context.issue.number);
  const pin = require('../../tools/oracle/upstream.json');
  const sender = context.payload.label?.name === 'factory:oracle-ready' ? (await events(current.number)).filter(x=>x.event==='labeled' && x.label?.name==='factory:go').at(-1)?.actor?.login : context.actor;
  if (!policy.canStart(current, sender, context.repo.owner, process.env.FACTORY_APP_LOGIN, pin.autoGo)) throw Error('Unauthorized or stopped implementation');
  core.info('Owner/App authorization verified against live issue state');
}
async function control({github, context, core}) {
  const {all, issue, events, add, remove, comment} = await apiContext(github, context);
  let numbers = [];
  if (context.payload.workflow_run) {
    const run = context.payload.workflow_run;
    if (run.event !== 'pull_request' || run.repository?.full_name !== `${context.repo.owner}/${context.repo.repo}`) return;
    numbers = run.pull_requests.map(x=>x.number);
    if (!numbers.length) numbers = (await all(github.rest.pulls.list,{state:'open'})).filter(x=>x.head.sha===run.head_sha).map(x=>x.number);
  } else if (context.payload.pull_request) numbers = [context.payload.pull_request.number];
  for (const number of numbers) {
    const pr = (await github.rest.pulls.get({...context.repo,pull_number:number})).data;
    if (pr.state !== 'open' || pr.head.repo.full_name !== `${context.repo.owner}/${context.repo.repo}` || !policy.labels(pr).has('factory')) continue;
    const names = policy.labels(pr);
    if (context.payload.workflow_run && context.payload.workflow_run.head_sha !== pr.head.sha) continue;
    if (context.payload.action === 'synchronize') {
      await remove(number,'factory:approved'); await remove(number,'factory:checks-passed');
    }
    if (names.has('needs-human')) continue;
    const failed = context.payload.workflow_run && ['failure','timed_out','cancelled'].includes(context.payload.workflow_run.conclusion);
    if (failed || names.has('factory:changes-requested')) {
      if (names.has('factory:fix-ready')) continue;
      const attempt = policy.nextAttempt(await events(number));
      await remove(number,'factory:approved'); await remove(number,'factory:checks-passed');
      if (attempt > 2) {
        await add(number,['needs-human']);
        await comment(number,'The factory stopped after two reserved fix rounds. An owner must take over.');
      } else {
        await add(number,[`factory:attempt-${attempt}`,'factory:fix-ready']);
      }
    } else if (names.has('factory:review') && await successfulChecks(github,context,pr)) {
      await add(number,['factory:checks-passed']);
    }
    core.info(`Evaluated factory PR #${number} at ${pr.head.sha}`);
  }
}
async function merge({github, context, core}) {
  if (process.env.FACTORY_AUTO_MERGE !== 'true') { core.info('Shadow mode: owner merges'); return; }
  const {all, events} = await apiContext(github,context);
  const number = context.payload.pull_request?.number;
  const prs = number ? [(await github.rest.pulls.get({...context.repo,pull_number:number})).data] : await all(github.rest.pulls.list,{state:'open'});
  for (const pr of prs) {
    const names = policy.labels(pr);
    if (pr.state !== 'open' || pr.draft || pr.base.ref !== 'main' || pr.head.repo.full_name !== `${context.repo.owner}/${context.repo.repo}` || pr.user.login !== process.env.FACTORY_APP_LOGIN || !names.has('factory') || !names.has('factory:approved') || names.has('needs-human') || names.has('factory:changes-requested') || names.has('factory:fix-ready')) continue;
    if (pr.mergeable_state !== 'clean') continue;
    const reviews = await all(github.rest.pulls.listReviews,{pull_number:pr.number});
    const approvals = policy.approvingReviews(reviews,pr.head.sha,pr.user.login);
    const trusted = approvals.some(x=>[context.repo.owner, 'github-actions[bot]', process.env.FACTORY_REVIEW_APP_LOGIN].filter(Boolean).includes(x.user.login));
    if (!trusted || !await successfulChecks(github,context,pr)) continue;
    const linked = await linkedIssues(github,context,pr.number);
    if (linked.length !== 1) continue;
    const target = (await github.rest.issues.get({...context.repo,issue_number:linked[0].number})).data;
    const lastGo = (await events(target.number)).filter(x=>x.event==='labeled' && x.label?.name==='factory:go').at(-1);
    if (!lastGo || !policy.canStart(target,lastGo.actor.login,context.repo.owner,process.env.FACTORY_APP_LOGIN,require('../../tools/oracle/upstream.json').autoGo)) continue;
    const changedFiles = await all(github.rest.pulls.listFiles,{pull_number:pr.number});
    const protectedChange = changedFiles.some(x=>/(^|\/)AGENTS\.md$/.test(x.filename) || /^(\.github\/|factory\/|tools\/oracle\/upstream\.json$|native\/Package\.swift$)/.test(x.filename));
    if ((names.has('upstream') || protectedChange) && !approvals.some(x=>x.user.login===context.repo.owner)) continue;
    // SHA precondition prevents merging a commit pushed after the checks above.
    const merged = await github.rest.pulls.merge({...context.repo,pull_number:pr.number,merge_method:'squash',sha:pr.head.sha});
    if (merged.data.merged) await github.rest.git.deleteRef({...context.repo,ref:`heads/${pr.head.ref}`});
  }
}
async function release({github, context, core}) {
  const pr = (await github.rest.pulls.get({...context.repo,pull_number:context.issue.number})).data;
  if (!pr.merged || !policy.labels(pr).has('factory') || pr.base.ref !== 'main' || pr.user.login !== process.env.FACTORY_APP_LOGIN) return;
  const {all, issue, events, comment} = await apiContext(github,context);
  const linked = await linkedIssues(github,context,pr.number);
  if (linked.length !== 1) throw Error('A release requires exactly one linked issue');
  const target = await issue(linked[0].number);
  const bump = policy.releaseBump(target,await events(target.number),context.repo.owner);
  if (!bump) { core.info('release:none'); return; }
  const tags = await all(github.rest.repos.listTags,{});
  // Idempotent reruns must not mint another version for the same merge commit.
  let tag = tags.find(x=>policy.version(x.name) && x.commit.sha===pr.merge_commit_sha)?.name;
  if (!tag) {
    tag = policy.nextVersion(tags.map(x=>x.name),bump);
    await github.rest.git.createRef({...context.repo,ref:`refs/tags/${tag}`,sha:pr.merge_commit_sha});
  }
  for (const number of [target.number,pr.number]) {
    const body = `Factory release: ${tag} on ${pr.merge_commit_sha}. The native tag workflow publishes the verified assets.`;
    const comments = await all(github.rest.issues.listComments,{issue_number:number});
    if (!comments.some(x=>x.body===body)) await comment(number,body);
  }
}
module.exports = {apiContext, linkedIssues, successfulChecks, guardIssue, control, merge, release};
