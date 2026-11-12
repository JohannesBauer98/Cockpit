const test = require('node:test');
const assert = require('node:assert/strict');
const p = require('./policy.cjs');
const issue = (labels=['factory:go'], author='outsider') => ({state:'open',user:{login:author},labels});
test('only the owner can start an ordinary issue',()=>{
  assert.equal(p.canStart(issue(),'owner','owner','factory[bot]',false),true);
  for(const sender of ['outsider','factory[bot]','github-actions[bot]']) assert.equal(p.canStart(issue(),sender,'owner','factory[bot]',true),false);
});
test('upstream automatic start requires every independent guard',()=>{
  const upstream=issue(['factory:go','factory','upstream'],'factory[bot]');
  assert.equal(p.canStart(upstream,'factory[bot]','owner','factory[bot]',true),true);
  assert.equal(p.canStart(upstream,'factory[bot]','owner','factory[bot]',false),false);
  assert.equal(p.canStart({...upstream,user:{login:'outsider'}},'factory[bot]','owner','factory[bot]',true),false);
  assert.equal(p.canStart({...upstream,labels:[...upstream.labels,'needs-human']},'owner','owner','factory[bot]',true),false);
});
test('release recommendations cannot authorize a tag',()=>{
  const target=issue(['release:minor']);
  const event=actor=>[{event:'labeled',label:{name:'release:minor'},actor:{login:actor}}];
  assert.equal(p.releaseBump(target,event('owner'),'owner'),'minor');
  assert.throws(()=>p.releaseBump(target,event('factory[bot]'),'owner'),/authorized/);
  assert.throws(()=>p.releaseBump(target,[],'owner'),/authorized/);
  assert.equal(p.releaseBump(issue([]),[],'owner'),null);
  assert.equal(p.releaseBump(issue(['release:none']),[],'owner'),null);
  assert.throws(()=>p.releaseBump(issue(['release:minor','release:patch']),event('owner'),'owner'),/Conflicting/);
});
test('stable versions are numeric and missed upstream releases are sequential',()=>{
  assert.equal(p.nextUpstream(['0.92.0','0.91.0-RC1','0.91.0','v1.0.0'],'0.90.0'),'0.91.0');
  assert.equal(p.nextVersion(['v0.9.9','v0.10.1','v99.0.0-rc1'],'patch'),'v0.10.2');
  assert.equal(p.nextVersion([],'major'),'v0.1.0');
  assert.equal(p.nextVersion(['v1.2.3'],'minor'),'v1.3.0');
  assert.equal(p.nextVersion(['v1.2.3'],'major'),'v2.0.0');
  assert.throws(()=>p.nextVersion([],'shell-command'));
});
test('approval cannot survive a new commit, self review or a later blocker',()=>{
  const review=(login,state,commit_id='new')=>({user:{login},state,commit_id});
  assert.equal(p.approvingReviews([review('reviewer','APPROVED','old')],'new','author').length,0);
  assert.equal(p.approvingReviews([review('author','APPROVED')],'new','author').length,0);
  assert.equal(p.approvingReviews([review('reviewer','APPROVED'),review('reviewer','CHANGES_REQUESTED')],'new','author').length,0);
  assert.equal(p.approvingReviews([review('reviewer','APPROVED'),review('reviewer','COMMENTED')],'new','author').length,1);
});
test('removing attempt labels cannot reset the fix budget',()=>{
  const events=[{event:'labeled',label:{name:'factory:attempt-1'}},{event:'unlabeled',label:{name:'factory:attempt-1'}},{event:'labeled',label:{name:'factory:attempt-2'}}];
  assert.equal(p.nextAttempt(events),3);
});
test('unknown/stale upstream marker is rejected before cloning',()=>{
  const {target}=require('./upstream.cjs');
  const pin={version:'0.90.0',sourceCommit:'a'.repeat(40)};
  const data={oldVersion:pin.version,oldCommit:pin.sourceCommit,tag:'0.91.0',newCommit:'b'.repeat(40)};
  const body=x=>`<!-- factory:upstream ${JSON.stringify(x)} -->`;
  assert.equal(target(body(data),pin).newCommit,data.newCommit);
  assert.throws(()=>target(body({...data,newCommit:'$(execute)'}),pin));
  assert.throws(()=>target(body({...data,oldVersion:'0.89.0'}),pin));
});
test('CI gate uses latest runs at the exact head and rejects a failed rerun',async()=>{
  const {successfulChecks}=require('./github.cjs');
  const context={repo:{owner:'owner',repo:'repo'}};
  const pr={head:{sha:'head',repo:{full_name:'owner/repo'}}};
  const runs=[{id:2,status:'completed',conclusion:'success',head_repository:{full_name:'owner/repo'}},{id:1,status:'completed',conclusion:'failure',head_repository:{full_name:'owner/repo'}}];
  const methods={listWorkflowRuns:()=>{},listForRef:()=>{},getCombinedStatusForRef:async()=>({data:{total_count:0}})};
  const github={rest:{actions:methods,checks:methods,repos:methods},paginate:async(method,args)=>{
    if(method===methods.listWorkflowRuns) { assert.equal(args.head_sha,'head'); assert.equal(args.workflow_id,'native.yml'); return runs; }
    return [{status:'completed',conclusion:'success'}];
  }};
  assert.equal(await successfulChecks(github,context,pr),true);
  runs[0].conclusion='failure';
  assert.equal(await successfulChecks(github,context,pr),false);
});
test('merge is disabled in shadow mode and requires an owner for policy edits',async()=>{
  const {merge}=require('./github.cjs');
  const saved={...process.env};
  process.env.FACTORY_APP_LOGIN='factory[bot]';
  const pr={number:7,state:'open',draft:false,base:{ref:'main'},head:{sha:'head',ref:'factory-7',repo:{full_name:'owner/repo'}},user:{login:'factory[bot]'},labels:['factory','factory:approved'],mergeable_state:'clean'};
  const context={repo:{owner:'owner',repo:'repo'},payload:{pull_request:{number:7}}};
  let merged=0;
  const methods={get:async()=>({data:pr}),list:()=>{},listReviews:()=>{},listFiles:()=>{},listEvents:()=>{},listWorkflowRuns:()=>{},
    getCombinedStatusForRef:async()=>({data:{total_count:0}}),merge:async args=>{assert.equal(args.sha,'head');assert.equal(args.merge_method,'squash');merged++;return {data:{merged:true}};},deleteRef:async()=>{}};
  let reviews=[{user:{login:'github-actions[bot]'},state:'APPROVED',commit_id:'head'}];
  const target=issue(['factory:go']);target.number=8;
  const github={rest:{pulls:methods,issues:{...methods,get:async()=>({data:target})},actions:methods,repos:methods,git:methods},
    graphql:async()=>({repository:{pullRequest:{closingIssuesReferences:{nodes:[{number:8,repository:{nameWithOwner:'owner/repo'}}],pageInfo:{hasNextPage:false}}}}}),
    paginate:async(method)=>{
      if(method===methods.listReviews)return reviews;
      if(method===methods.listFiles)return [{filename:'AGENTS.md'}];
      if(method===methods.listEvents)return [{event:'labeled',label:{name:'factory:go'},actor:{login:'owner'}}];
      if(method===methods.listWorkflowRuns)return [{id:1,status:'completed',conclusion:'success',head_repository:{full_name:'owner/repo'}}];
      return [];
    }};
  try {
    delete process.env.FACTORY_AUTO_MERGE;
    await merge({github,context,core:{info:()=>{}}});assert.equal(merged,0);
    process.env.FACTORY_AUTO_MERGE='true';
    await merge({github,context,core:{info:()=>{}}});assert.equal(merged,0);
    reviews.push({user:{login:'owner'},state:'APPROVED',commit_id:'head'});
    await merge({github,context,core:{info:()=>{}}});assert.equal(merged,1);
    pr.mergeable_state='blocked';
    await merge({github,context,core:{info:()=>{}}});assert.equal(merged,1);
  } finally {
    for(const key of ['FACTORY_APP_LOGIN','FACTORY_AUTO_MERGE']) saved[key]===undefined?delete process.env[key]:process.env[key]=saved[key];
  }
});
