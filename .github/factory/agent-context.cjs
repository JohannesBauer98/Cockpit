// Read-only preflight for labeled PR agents. Run before any untrusted checkout.
module.exports = async ({github, context, core}, kind) => {
  const {labels} = require('./policy.cjs');
  const {successfulChecks, linkedIssues} = require('./github.cjs');
  const pr = (await github.rest.pulls.get({...context.repo,pull_number:context.issue.number})).data;
  const names = labels(pr);
  if (pr.state !== 'open' || pr.head.repo.full_name !== `${context.repo.owner}/${context.repo.repo}` ||
      pr.user.login !== process.env.FACTORY_APP_LOGIN || !names.has('factory') || names.has('needs-human')) throw Error('Not an active factory PR');
  if (kind === 'review') {
    if (!names.has('factory:checks-passed') || !await successfulChecks(github,context,pr)) throw Error('Current head lacks successful native and screenshot runs');
    const runs = await github.paginate(github.rest.actions.listWorkflowRuns,{...context.repo,workflow_id:'pr-screenshots.yml',head_sha:pr.head.sha,event:'pull_request',per_page:100});
    core.setOutput('screenshot_run',String(runs.sort((a,b)=>b.id-a.id)[0].id));
  } else {
    if (!names.has('factory:fix-ready') || !['factory:attempt-1','factory:attempt-2'].some(x=>names.has(x))) throw Error('No reserved fix round');
    const refs = await linkedIssues(github,context,pr.number);
    if(refs.length!==1) throw Error('Fix requires one owner-authorized linked issue');
    const issue = (await github.rest.issues.get({...context.repo,issue_number:refs[0].number})).data;
    const events = await github.paginate(github.rest.issues.listEvents,{...context.repo,issue_number:issue.number,per_page:100});
    const last = events.filter(x=>x.event==='labeled' && x.label?.name==='factory:go').at(-1);
    if(!last || !require('./policy.cjs').canStart(issue,last.actor.login,context.repo.owner,process.env.FACTORY_APP_LOGIN,require('../../tools/oracle/upstream.json').autoGo)) throw Error('Implementation authorization was revoked');
  }
  core.setOutput('head',pr.head.sha);
};
