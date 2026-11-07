// Shared, deterministic policy. Nothing in issue bodies is an authorization.
const semver = /^v?(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)$/;
const labels = item => new Set((item.labels || []).map(x => typeof x === 'string' ? x : x.name));
const version = tag => semver.test(tag) ? tag.replace(/^v/, '').split('.').map(Number) : null;
const compare = (a, b) => { for (let i=0; i<3; i++) if (a[i] !== b[i]) return a[i]-b[i]; return 0; };
const nextUpstream = (tags, pin) => tags.filter(x => version(x)).sort((a,b) => compare(version(a),version(b))).find(x => compare(version(x),version(pin)) > 0);
function nextVersion(tags, bump) {
  if (!['patch','minor','major'].includes(bump)) throw Error('Invalid release increment');
  const versions = tags.map(version).filter(Boolean).sort(compare);
  if (!versions.length) return 'v0.1.0';
  const [a,b,c] = versions.at(-1);
  return 'v' + (bump === 'major' ? [a+1,0,0] : bump === 'minor' ? [a,b+1,0] : [a,b,c+1]).join('.');
}
function canStart(issue, sender, owner, app, autoGo) {
  const names = labels(issue);
  return issue.state === 'open' && !issue.pull_request && names.has('factory:go') && !names.has('needs-human') &&
    (sender === owner || (autoGo && app && sender === app && issue.user.login === app && names.has('upstream') && names.has('factory')));
}
function releaseBump(issue, events, owner) {
  const choices = [...labels(issue)].filter(x => x.startsWith('release:'));
  if (!choices.length) return null;
  if (choices.length !== 1) throw Error('Conflicting release labels require an owner decision');
  if (choices[0] === 'release:none') return null;
  const label = choices[0];
  const last = events.filter(x => ['labeled','unlabeled'].includes(x.event) && x.label?.name === label).at(-1);
  if (last?.event !== 'labeled' || last.actor?.login !== owner) throw Error('Release label was not authorized by the owner');
  const bump = label.slice(8);
  if (!['patch','minor','major'].includes(bump)) throw Error('Unknown release label');
  return bump;
}
function approvingReviews(reviews, sha, author) {
  const latest = new Map();
  for (const review of reviews) if (['APPROVED','CHANGES_REQUESTED','DISMISSED'].includes(review.state)) latest.set(review.user.login, review);
  return [...latest.values()].filter(x => x.state === 'APPROVED' && x.commit_id === sha && x.user.login !== author);
}
function nextAttempt(events) {
  // Count historical reservations, so deleting a label cannot reset the budget.
  const attempts = events.filter(x => x.event === 'labeled' && /^factory:attempt-[12]$/.test(x.label?.name || ''));
  return attempts.length + 1;
}
module.exports = {labels, version, compare, nextUpstream, nextVersion, canStart, releaseBump, approvingReviews, nextAttempt};
