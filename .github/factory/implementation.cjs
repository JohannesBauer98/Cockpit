module.exports = async ({github, context, core}) => {
  await require('./github.cjs').guardIssue({github,context,core});
  const issue=(await github.rest.issues.get({...context.repo,issue_number:context.issue.number})).data;
  const names=require('./policy.cjs').labels(issue);
  if(names.has('upstream') && !names.has('upstream:evaluate')) {
    const target=require('./upstream.cjs').target(issue.body,require('../../tools/oracle/upstream.json'));
    const runs=await github.paginate(github.rest.actions.listWorkflowRuns,{...context.repo,workflow_id:'upstream-oracle.yml',event:'issues',per_page:100});
    let run=runs.filter(x=>x.display_title===`upstream-oracle #${issue.number}`).sort((a,b)=>b.id-a.id)[0];
    // oracle-ready is emitted by the final notification job; allow that job to
    // finish before admitting its artifact. No agent runs during this wait.
    for(let attempt=0; run && run.status!=='completed' && attempt<10; attempt++) {
      await new Promise(resolve=>setTimeout(resolve,3000));
      run=(await github.rest.actions.getWorkflowRun({...context.repo,run_id:run.id})).data;
    }
    if(!run || run.status!=='completed' || run.conclusion!=='success') throw Error('No successful current upstream oracle run');
    core.setOutput('oracle_run',String(run.id));
    core.setOutput('target_commit',target.newCommit);
  }
};
