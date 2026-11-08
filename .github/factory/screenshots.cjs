// Privileged publication reads artifact bytes only; it never checks out/runs PR code.
const {execFileSync} = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const {approvingReviews} = require('./policy.cjs');
module.exports = async ({github, context, core}) => {
  const repo = context.repo;
  const branch = 'factory-screenshots';
  let ref, previous;
  try {
    ref = (await github.rest.git.getRef({...repo,ref:`heads/${branch}`})).data;
    previous = (await github.rest.git.getCommit({...repo,commit_sha:ref.object.sha})).data;
  } catch(e) { if(e.status!==404) throw e; }
  if (context.eventName === 'pull_request_target') {
    if (!previous) return;
    const currentTree = (await github.rest.git.getTree({...repo,tree_sha:previous.tree.sha})).data;
    if (!currentTree.tree.some(x=>x.path===`pr-${context.issue.number}` && x.type==='tree')) return;
    const tree = await github.rest.git.createTree({...repo,base_tree:previous.tree.sha,tree:[{path:`pr-${context.issue.number}`,mode:'040000',type:'tree',sha:null}]});
    const commit = await github.rest.git.createCommit({...repo,message:`Remove screenshots for PR #${context.issue.number}`,tree:tree.data.sha,parents:[ref.object.sha]});
    await github.rest.git.updateRef({...repo,ref:`heads/${branch}`,sha:commit.data.sha,force:false});
    return;
  }
  const run = context.payload.workflow_run;
  if (run.event !== 'pull_request' || run.conclusion !== 'success' || run.path !== '.github/workflows/pr-screenshots.yml') return;
  const artifacts = await github.paginate(github.rest.actions.listWorkflowRunArtifacts,{...repo,run_id:run.id,per_page:100});
  const artifact = artifacts.find(x=>x.name==='pr-screenshots' && !x.expired);
  if (!artifact) {
    const jobs = await github.paginate(github.rest.actions.listJobsForWorkflowRun,{...repo,run_id:run.id,filter:'latest',per_page:100});
    if (jobs.some(x=>x.name==='plan' && x.conclusion==='success') &&
        jobs.some(x=>x.name==='screenshots' && x.conclusion==='skipped')) {
      core.info('Screenshot planner deliberately skipped capture; no images to publish');
      return;
    }
  }
  if (!artifact || artifact.size_in_bytes > 80*1024*1024) throw Error('Missing or oversized screenshot artifact');
  const zip = await github.rest.actions.downloadArtifact({...repo,artifact_id:artifact.id,archive_format:'zip'});
  const temporary = fs.mkdtempSync(path.join(os.tmpdir(),'factory-images-'));
  try {
    const archive = path.join(temporary,'images.zip'); fs.writeFileSync(archive,Buffer.from(zip.data));
    const entries = execFileSync('unzip',['-Z1',archive],{encoding:'utf8',maxBuffer:100000}).trim().split('\n').filter(x=>!x.endsWith('/'));
    const allowed = /^(context\.json|(?:before|after)\/(?:manifest\.json|[a-z][a-z-]*@(de|en)\.png))$/;
    if (entries.length > 100 || new Set(entries).size!==entries.length || entries.some(x=>!allowed.test(x))) throw Error('Unexpected screenshot artifact paths');
    const read = name => {
      if (!entries.includes(name)) throw Error(`Missing artifact member ${name}`);
      return execFileSync('unzip',['-p',archive,name],{maxBuffer:12*1024*1024});
    };
    const metadata = JSON.parse(read('context.json'));
    if (!Number.isSafeInteger(metadata.pr) || !/^[a-f0-9]{40}$/.test(metadata.head) || !/^[a-f0-9]{40}$/.test(metadata.base) || metadata.head!==run.head_sha) throw Error('Invalid screenshot provenance');
    const pr = (await github.rest.pulls.get({...repo,pull_number:metadata.pr})).data;
    if (pr.state!=='open' || pr.head.sha!==metadata.head) return;
    // Authenticate association through GitHub, never trust the artifact PR number.
    const associated = await github.paginate(github.rest.repos.listPullRequestsAssociatedWithCommit,{...repo,commit_sha:run.head_sha,per_page:100});
    if (!associated.some(x=>x.number===pr.number) || run.head_repository.full_name!==pr.head.repo.full_name) throw Error('Run is not associated with this PR');
    if (pr.head.repo.full_name!==`${repo.owner}/${repo.repo}`) {
      const reviews = await github.paginate(github.rest.pulls.listReviews,{...repo,pull_number:pr.number,per_page:100});
      if (!approvingReviews(reviews,pr.head.sha,pr.user.login).some(x=>x.user.login===repo.owner)) {
        core.info('Fork images remain in the read-only artifact until owner approval of this head'); return;
      }
    }
    const treeEntries = [];
    const images = new Map();
    for (const phase of ['before','after']) {
      const manifest = JSON.parse(read(`${phase}/manifest.json`));
      if (manifest.phase!==phase || !Array.isArray(manifest.images) || manifest.images.length>40) throw Error('Invalid screenshot manifest');
      for (const item of manifest.images) {
        if (!/^[a-z][a-z-]*@(de|en)\.png$/.test(item.file) || item.file!==`${item.scene}@${item.language}.png`) throw Error('Invalid scene filename');
        const name = `${phase}/${item.file}`;
        const data = read(name);
        if (data.subarray(0,8).toString('hex')!=='89504e470d0a1a0a' || data.length<2000 || data.length>10*1024*1024 || crypto.createHash('sha256').update(data).digest('hex')!==item.sha256) throw Error('Invalid PNG/hash');
        const width=data.readUInt32BE(16),height=data.readUInt32BE(20);
        if(width<800 || width>6000 || height<500 || height>4000 || width!==item.size[0] || height!==item.size[1]) throw Error('Invalid PNG dimensions');
        const blob = await github.rest.git.createBlob({...repo,content:data.toString('base64'),encoding:'base64'});
        treeEntries.push({path:`pr-${pr.number}/${pr.head.sha}/${name}`,mode:'100644',type:'blob',sha:blob.data.sha});
        images.set(`${phase}/${item.scene}@${item.language}`,name);
      }
      if(phase==='after' && (!images.has('after/launch@de') || !images.has('after/launch@en'))) throw Error('Missing bilingual launch smoke');
    }
    const tree = await github.rest.git.createTree({...repo,...(previous?{base_tree:previous.tree.sha}:{}),tree:treeEntries});
    const commit = await github.rest.git.createCommit({...repo,message:`Screenshots for #${pr.number} at ${pr.head.sha}`,tree:tree.data.sha,parents:ref?[ref.object.sha]:[]});
    if(ref) await github.rest.git.updateRef({...repo,ref:`heads/${branch}`,sha:commit.data.sha,force:false});
    else await github.rest.git.createRef({...repo,ref:`refs/heads/${branch}`,sha:commit.data.sha});
    const url = name => `https://github.com/${repo.owner}/${repo.repo}/blob/${commit.data.sha}/pr-${pr.number}/${pr.head.sha}/${name}?raw=true`;
    const rows = [...images.keys()].filter(x=>x.startsWith('after/')).sort().map(key=>{
      const scene=key.slice(6), before=images.get(`before/${scene}`);
      return `| ${scene} | ${before?`![Before](${url(before)})`:'Scene unavailable in merge base'} | ![After](${url(images.get(key))}) |`;
    });
    core.setOutput('pr',String(pr.number));
    core.setOutput('body',`<!-- factory:screenshots-comment -->\nScreenshots for ${pr.head.sha}; merge base ${metadata.base}.\n\n| Scene | Before | After |\n|---|---|---|\n${rows.join('\n')}`);
  } finally { fs.rmSync(temporary,{recursive:true,force:true}); }
};
