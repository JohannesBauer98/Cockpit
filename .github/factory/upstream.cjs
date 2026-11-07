const fs = require('node:fs');
const {nextUpstream, labels} = require('./policy.cjs');
const {apiContext} = require('./github.cjs');
function target(body, pin) {
  const match = /<!-- factory:upstream (\{[^\n]+\}) -->/.exec(body || '');
  if (!match) throw Error('Missing upstream tracking metadata');
  const value = JSON.parse(match[1]);
  if (value.oldVersion!==pin.version || value.oldCommit!==pin.sourceCommit || !/^v?\d+\.\d+\.\d+$/.test(value.tag) || !/^[a-f0-9]{40}$/.test(value.newCommit) || !nextUpstream([value.tag],pin.version)) throw Error('Invalid upstream target or stale baseline');
  return value;
}
async function watch({github, context, core}) {
  const pin = require('../../tools/oracle/upstream.json');
  const {all} = await apiContext(github, context);
  // Evaluate children do not block the next tracking issue after its PR merges.
  const issues = await all(github.rest.issues.listForRepo,{state:'open',labels:'upstream'});
  if (issues.some(x=>!labels(x).has('upstream:evaluate'))) { core.info('An upstream tracking issue/PR is already open'); return; }
  const [owner,repo]=pin.repository.split('/');
  const tags = await github.paginate(github.rest.repos.listTags,{owner,repo,per_page:100});
  const tag = nextUpstream(tags.map(x=>x.name),pin.version);
  if(!tag) return;
  const commit = (await github.rest.repos.getCommit({owner,repo,ref:tag})).data.sha;
  const metadata = {oldVersion:pin.version,oldCommit:pin.sourceCommit,tag,newCommit:commit};
  const body = `<!-- factory:upstream ${JSON.stringify(metadata)} -->\n\nPort Portfolio Performance ${pin.version} → ${tag.replace(/^v/,'')}.\n\nOld commit: ${pin.sourceCommit}\nNew commit: ${commit}\n\n[Release notes](https://github.com/${pin.repository}/releases/tag/${tag}) · [Compare](https://github.com/${pin.repository}/compare/${pin.sourceCommit}...${commit})\n\nAnalyze through .github/factory/upstream-map.yml; keep evaluate items separate. The pin bump and public reference refresh are required even if no implemented behavior changed. Release default: none.`;
  await github.rest.issues.create({...context.repo,title:`Upstream: PP ${pin.version} → ${tag.replace(/^v/,'')}`,body,labels:['factory','upstream','upstream:analyze','release:none']});
}
async function prepare({github,context,core}) {
  const pin = require('../../tools/oracle/upstream.json');
  const issue = (await github.rest.issues.get({...context.repo,issue_number:context.issue.number})).data;
  if(issue.user.login!==process.env.FACTORY_APP_LOGIN || !labels(issue).has('upstream') || issue.state!=='open') throw Error('Not a factory upstream issue');
  const metadata = target(issue.body,pin);
  const [owner,repo]=pin.repository.split('/');
  const actual=(await github.rest.repos.getCommit({owner,repo,ref:metadata.tag})).data.sha;
  if(actual!==metadata.newCommit) throw Error('Upstream tag moved');
  fs.mkdirSync('work/upstream',{recursive:true});
  fs.writeFileSync('work/upstream/target.json',JSON.stringify(metadata,null,2));
  let notes='No release notes published.';
  try { notes=(await github.rest.repos.getReleaseByTag({owner,repo,tag:metadata.tag})).data.body || notes; } catch(e) { if(e.status!==404) throw e; }
  fs.writeFileSync('work/upstream/release-notes.md',notes);
  core.setOutput('version',metadata.tag.replace(/^v/,''));
  core.setOutput('commit',metadata.newCommit);
}
module.exports={target,watch,prepare};
