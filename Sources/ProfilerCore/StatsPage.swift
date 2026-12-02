import Foundation

/// A self-contained stats.html (data embedded, no network) next to samples.jsonl.
public enum StatsPage {
    public static func write(_ samples: [Sample], mac: CurrentMac) throws -> URL {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        let data = String(decoding: try e.encode(samples), as: UTF8.self).replacingOccurrences(of: "</", with: "<\\/")
        let title = "\(mac.chip.replacingOccurrences(of: "Apple ", with: "")) · \(mac.ramGB) GB · \(mac.cores) cores"
        let html = template
            .replacingOccurrences(of: "__TITLE__", with: title)
            .replacingOccurrences(of: "__RAM__", with: String(mac.ramGB))
            .replacingOccurrences(of: "__DATA__", with: data)
        let url = Store.url.deletingLastPathComponent().appendingPathComponent("stats.html")
        try html.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static let template = #"""
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Profiler Stats</title>
<style>
:root{--bg:#f6f6f7;--card:#fff;--fg:#1d1d1f;--mute:#86868b;--grid:#e5e5ea;--a:#0a84ff;--b:#ff9f0a;--c:#30d158;--d:#ff453a}
@media (prefers-color-scheme:dark){:root{--bg:#1c1c1e;--card:#2c2c2e;--fg:#f5f5f7;--mute:#98989d;--grid:#3a3a3c}}
*{box-sizing:border-box}body{margin:0;background:var(--bg);color:var(--fg);font:14px/1.4 -apple-system,BlinkMacSystemFont,sans-serif}
main{max-width:1000px;margin:0 auto;padding:24px 16px}
header{display:flex;flex-wrap:wrap;gap:12px;align-items:baseline;justify-content:space-between;margin-bottom:16px}
h1{font-size:22px;margin:0}h1 small{display:block;font-size:13px;font-weight:400;color:var(--mute)}
.seg{display:inline-flex;background:var(--grid);border-radius:8px;padding:2px}
.seg button{border:0;background:none;color:var(--fg);padding:5px 12px;border-radius:6px;font:inherit;cursor:pointer}
.seg button.on{background:var(--card);box-shadow:0 1px 2px #0002}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(150px,1fr));gap:12px;margin-bottom:12px}
.card{background:var(--card);border-radius:12px;padding:14px 16px;margin-bottom:12px}
.tile .v{font-size:22px;font-weight:600;font-variant-numeric:tabular-nums}.tile .k{color:var(--mute);font-size:12px}
h2{font-size:14px;margin:0 0 8px;display:flex;justify-content:space-between;gap:8px}h2 span{font-weight:400;color:var(--mute);font-variant-numeric:tabular-nums}
.key{font-size:12px;color:var(--mute);margin-top:4px}.key i{display:inline-block;width:10px;height:3px;border-radius:2px;margin:0 4px 2px 10px}
svg{display:block;width:100%;height:160px;overflow:visible}svg text{fill:var(--mute);font-size:10px}
table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}th,td{text-align:right;padding:6px 8px;border-bottom:1px solid var(--grid)}
th:first-child,td:first-child{text-align:left}th{color:var(--mute);font-weight:500;cursor:pointer;user-select:none}th.on{color:var(--fg)}
.track{display:inline-block;width:60px;margin-right:8px;vertical-align:middle}.bar{display:block;height:6px;border-radius:3px;background:var(--a)}
.empty{color:var(--mute);padding:40px 0;text-align:center}
</style></head><body><main>
<header><h1>Profiler Stats<small>__TITLE__</small></h1>
<div class="seg" id="range"><button data-h="24">24 h</button><button data-h="168" class="on">7 days</button><button data-h="720">30 days</button></div></header>
<div id="out"></div>
</main><script>
const DATA=__DATA__, RAM=__RAM__;
const $=s=>document.querySelector(s), css=v=>getComputedStyle(document.documentElement).getPropertyValue(v);
let hours=168, sortKey='cpu';

function render(){
  const end=DATA.length?DATA[DATA.length-1].t:Date.now(), start=end-hours*3600e3;
  const S=DATA.filter(s=>s.t>=start);
  if(S.length<2){$('#out').innerHTML='<div class="card empty">Not enough samples in this range yet. Profiler records one per minute while it runs.</div>';return}
  const sum=(f)=>S.reduce((a,s)=>a+(f(s)||0),0), avg=f=>sum(f)/S.length, max=f=>Math.max(...S.map(s=>f(s)||0));
  const share=f=>S.filter(f).length/S.length*100;
  const tiles=[
    ['Avg memory',avg(s=>s.usedMemGB).toFixed(1)+' GB'],['Peak swap',max(s=>s.swapGB).toFixed(1)+' GB'],
    ['Time under pressure',share(s=>s.pressure>=2).toFixed(1)+'%'],['Avg P-cores',(avg(s=>s.cpuP)*100).toFixed(0)+'%'],
    ['Downloaded',fmtMB(sum(s=>s.netInMB))],['Uploaded',fmtMB(sum(s=>s.netOutMB))]];
  $('#out').innerHTML=`<div class="tiles">${tiles.map(([k,v])=>`<div class="card tile"><div class="v">${v}</div><div class="k">${k}</div></div>`).join('')}</div>`
    +chartCard('mem','Memory (GB)',[['Used','--a'],['Swap','--b']])
    +chartCard('cpu','CPU busy (%)',[['P-cores','--a'],['E-cores','--c']])
    +chartCard('net','Network (MB/min)',[['In','--c'],['Out','--b']])
    +`<div class="card"><h2>Top apps <span>avg over ${S.length} samples</span></h2><div id="apps"></div></div>`;
  const B=bucket(S,start,end);
  chart('mem',B,[s=>s.usedMemGB,s=>s.swapGB],['--a','--b'],v=>v.toFixed(1)+' GB',RAM);
  chart('cpu',B,[s=>s.cpuP*100,s=>s.cpuE*100],['--a','--c'],v=>v.toFixed(0)+'%',100);
  chart('net',B,[s=>s.netInMB,s=>s.netOutMB],['--c','--b'],v=>v.toFixed(1)+' MB');
  apps(S);
}

function fmtMB(mb){return mb>=1024?(mb/1024).toFixed(1)+' GB':mb.toFixed(0)+' MB'}
function chartCard(id,title,keys){return `<div class="card"><h2>${title}<span id="${id}-read"></span></h2><svg id="${id}"></svg><div class="key">${keys.map(([n,c])=>`<i style="background:var(${c})"></i>${n}`).join('')}</div></div>`}

// Average samples into ~300 time buckets; empty buckets stay null so gaps show as breaks.
function bucket(S,start,end){
  const n=300, w=(end-start)/n, out=Array.from({length:n},(_,i)=>({t:start+(i+.5)*w,c:0}));
  for(const s of S){const b=out[Math.min(n-1,Math.floor((s.t-start)/w))];b.c++;
    for(const k of ['usedMemGB','swapGB','cpuP','cpuE','netInMB','netOutMB'])b[k]=(b[k]||0)+(s[k]||0)}
  return out.map(b=>b.c?Object.fromEntries(Object.entries(b).map(([k,v])=>[k,k==='t'||k==='c'?v:v/b.c])):null);
}

function chart(id,B,fs,colors,fmt,top){
  const svg=$('#'+id), W=svg.clientWidth, H=160, pad=18;
  const vals=B.flatMap(b=>b?fs.map(f=>f(b)):[]), y1=Math.max(top||0,...vals)*(top?1:1.05)||1;
  const x=i=>i/(B.length-1)*W, y=v=>H-pad-(v/y1)*(H-pad*2);
  let g='';
  for(const f of [0,.5,1]){const v=y1*f;g+=`<line x1="0" x2="${W}" y1="${y(v)}" y2="${y(v)}" stroke="${css('--grid')}"/><text x="0" y="${y(v)-3}">${fmt(v)}</text>`}
  if(top)g+=`<line x1="0" x2="${W}" y1="${y(top)}" y2="${y(top)}" stroke="${css('--d')}" stroke-dasharray="4 4" opacity=".6"/>`;
  fs.forEach((f,j)=>{let d='',pen='M';B.forEach((b,i)=>{if(!b){pen='M';return}d+=`${pen}${x(i).toFixed(1)},${y(f(b)).toFixed(1)}`;pen='L'});
    g+=`<path d="${d}" fill="none" stroke="${css(colors[j])}" stroke-width="1.5" stroke-linejoin="round"/>`});
  g+=`<text x="0" y="${H}">${label(B.find(b=>b)?.t)}</text><text x="${W}" y="${H}" text-anchor="end">${label(B.findLast(b=>b)?.t)}</text>`;
  g+=`<line id="${id}-cur" y1="0" y2="${H-pad}" stroke="${css('--mute')}" opacity="0"/>`;
  svg.innerHTML=g;
  svg.onmousemove=e=>{const r=svg.getBoundingClientRect(),i=Math.round((e.clientX-r.left)/W*(B.length-1)),b=B[i],cur=$('#'+id+'-cur');
    if(!b){cur.setAttribute('opacity',0);$('#'+id+'-read').textContent='';return}
    cur.setAttribute('x1',x(i));cur.setAttribute('x2',x(i));cur.setAttribute('opacity',.5);
    $('#'+id+'-read').textContent=label(b.t)+' · '+fs.map(f=>fmt(f(b))).join(' / ')};
  svg.onmouseleave=()=>{$('#'+id+'-cur').setAttribute('opacity',0);$('#'+id+'-read').textContent=''};
}
function label(t){return t?new Date(t).toLocaleString([], hours>24?{weekday:'short',hour:'2-digit',minute:'2-digit'}:{hour:'2-digit',minute:'2-digit'}):''}

function apps(S){
  const m={};
  for(const s of S)for(const a of s.apps||[]){const r=m[a.name]??={name:a.name,cpu:0,mem:0,peak:0};r.cpu+=a.cpu;r.mem+=a.memGB;r.peak=Math.max(r.peak,a.memGB)}
  // apps only count in samples where they made the top 10, so averages are a lower bound
  const rows=Object.values(m).map(r=>({...r,cpu:r.cpu/S.length*100,mem:r.mem/S.length})).sort((a,b)=>b[sortKey]-a[sortKey]).slice(0,15);
  if(!rows.length){$('#apps').innerHTML='<div class="empty">No per-app data yet (recorded since this version).</div>';return}
  const top=Math.max(...rows.map(r=>r[sortKey]))||1, cols=[['cpu','Avg CPU'],['mem','Avg memory'],['peak','Peak memory']];
  $('#apps').innerHTML=`<table><tr><th>App</th>${cols.map(([k,n])=>`<th data-k="${k}" class="${k===sortKey?'on':''}">${n}${k===sortKey?' ↓':''}</th>`).join('')}</tr>`
    +rows.map(r=>`<tr><td><span class="track"><span class="bar" style="width:${r[sortKey]/top*100}%"></span></span>${esc(r.name)}</td><td>${r.cpu.toFixed(1)}%</td><td>${r.mem.toFixed(2)} GB</td><td>${r.peak.toFixed(2)} GB</td></tr>`).join('')+'</table>';
  document.querySelectorAll('#apps th[data-k]').forEach(th=>th.onclick=()=>{sortKey=th.dataset.k;apps(S)});
}
function esc(s){return s.replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]))}

document.querySelectorAll('#range button').forEach(b=>b.onclick=()=>{hours=+b.dataset.h;document.querySelectorAll('#range button').forEach(x=>x.classList.toggle('on',x===b));render()});
addEventListener('resize',render);
render();
</script></body></html>
"""#
}
