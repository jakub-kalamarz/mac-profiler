import Foundation

/// A self-contained stats.html next to samples.jsonl: data and ECharts are inlined, so it makes no network calls.
public enum StatsPage {
    public static func write(_ samples: [Sample], mac: CurrentMac, verdict: Verdict?, pick: Pick?,
                             to url: URL = Store.url.deletingLastPathComponent().appendingPathComponent("stats.html")) throws -> URL {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .millisecondsSince1970
        let data = String(decoding: try e.encode(samples), as: UTF8.self)
        let meta = String(decoding: try JSONSerialization.data(withJSONObject: summary(samples, mac: mac, verdict: verdict, pick: pick)), as: UTF8.self)
        let lib = try String(contentsOf: Bundle.module.url(forResource: "echarts.min", withExtension: "js")!, encoding: .utf8)
        // data last-but-one and the library last, so placeholders can't be matched inside them
        let html = template
            .replacingOccurrences(of: "__META__", with: meta.replacingOccurrences(of: "</", with: "<\\/"))
            .replacingOccurrences(of: "__DATA__", with: data.replacingOccurrences(of: "</", with: "<\\/"))
            .replacingOccurrences(of: "__ECHARTS__", with: lib)
        try html.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func summary(_ s: [Sample], mac: CurrentMac, verdict v: Verdict?, pick p: Pick?) -> [String: Any] {
        var m: [String: Any] = ["chip": mac.chip.replacingOccurrences(of: "Apple ", with: ""), "ram": mac.ramGB, "cores": mac.cores,
                                "hours": hoursCollected(s), "needHours": minDays * 24]
        guard let v else {
            m["state"] = "learning"; m["title"] = "Learning how you use this Mac"
            m["detail"] = "The verdict comes after \(Int(minDays)) days of samples. Keep Profiler running."
            return m
        }
        m["state"] = v.needsNewMac ? "upgrade" : "ok"
        m["title"] = v.needsNewMac ? "Short on " + v.reasons.map(\.rawValue).joined(separator: ", ") : "Your Mac is enough. Keep it."
        m["detail"] = v.needsNewMac
            ? (p.map { "Suggested: \($0.model.name) \($0.model.chip) · \($0.ramGB) GB RAM · \($0.ssdLabel) SSD · from $\($0.model.priceUSD)" } ?? "No model in the lineup meets these needs.")
            : "No sustained shortage of memory, CPU or disk."
        if let p { m["buy"] = p.amazonURL.absoluteString }
        if v.replaceBattery { m["battery"] = "Battery is worn: replace the battery, not the Mac." }
        return m
    }

    static let template = #"""
<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Profiler Report</title>
<style>
:root{--bg:#f5f5f7;--card:#fff;--fg:#1d1d1f;--mute:#6e6e73;--line:rgba(0,0,0,.07);--track:rgba(0,0,0,.06);--shadow:0 1px 2px rgba(0,0,0,.04),0 8px 28px rgba(0,0,0,.06);
  --blue:#0a84ff;--purple:#bf5af2;--orange:#ff9f0a;--green:#30d158;--red:#ff453a;--teal:#64d2ff;--indigo:#5e5ce6}
@media (prefers-color-scheme:dark){:root{--bg:#000;--card:#141416;--fg:#f5f5f7;--mute:#98989d;--line:rgba(255,255,255,.08);--track:rgba(255,255,255,.08);--shadow:0 0 0 1px rgba(255,255,255,.06)}}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--fg);font:15px/1.45 -apple-system,BlinkMacSystemFont,"SF Pro Text",system-ui,sans-serif;-webkit-font-smoothing:antialiased}
main{max-width:1180px;margin:0 auto;padding:28px 20px 60px}
.hero{position:relative;overflow:hidden;border-radius:28px;padding:36px;background:var(--card);box-shadow:var(--shadow);display:grid;grid-template-columns:1.2fr 1fr;gap:32px;align-items:center}
.hero:before{content:"";position:absolute;inset:-40%;background:radial-gradient(40% 50% at 15% 20%,rgba(10,132,255,.20),transparent 70%),radial-gradient(35% 45% at 85% 10%,rgba(191,90,242,.18),transparent 70%),radial-gradient(40% 40% at 70% 90%,rgba(48,209,88,.12),transparent 70%);pointer-events:none}
.hero>*{position:relative}
.eyebrow{font-size:12px;font-weight:600;letter-spacing:.08em;text-transform:uppercase;color:var(--mute)}
h1{font:700 52px/1.05 -apple-system,"SF Pro Display",system-ui;letter-spacing:-.03em;margin:6px 0 8px;background:linear-gradient(90deg,var(--fg),var(--fg) 40%,var(--blue) 75%,var(--purple));-webkit-background-clip:text;background-clip:text;color:transparent}
.spec{color:var(--mute);font-variant-numeric:tabular-nums}
.verdict{margin-top:22px;display:flex;gap:14px;align-items:flex-start;padding:16px 18px;border-radius:18px;background:var(--track)}
.verdict .icon{flex:none;width:36px;height:36px;border-radius:12px;display:grid;place-items:center;color:#fff;font-weight:700;font-size:18px}
.verdict b{display:block;font-size:17px}.verdict span{color:var(--mute);font-size:14px}
.verdict a{display:inline-block;margin-top:8px;color:var(--blue);font-weight:600;text-decoration:none;font-size:14px}.verdict a:hover{text-decoration:underline}
.ok .icon{background:linear-gradient(135deg,#34c759,#30d158)}.upgrade .icon{background:linear-gradient(135deg,#ff9f0a,#ff453a)}.learning .icon{background:linear-gradient(135deg,#0a84ff,#5e5ce6)}
.progress{height:6px;border-radius:3px;background:var(--track);margin-top:10px;overflow:hidden}.progress i{display:block;height:100%;background:linear-gradient(90deg,var(--blue),var(--purple));border-radius:3px}
.rings{display:grid;grid-template-columns:repeat(2,1fr);gap:8px}
.ring{text-align:center}.ring .g{height:132px}.ring .l{font-weight:600;font-size:14px;margin-top:-6px}.ring small{display:block;color:var(--mute);font-weight:400;font-size:12px}
.bar{display:flex;justify-content:space-between;align-items:center;gap:12px;margin:28px 2px 14px;flex-wrap:wrap}
.bar h2{margin:0;font-size:22px;letter-spacing:-.01em}
.seg{display:inline-flex;background:var(--track);border-radius:10px;padding:3px}
.seg button{border:0;background:none;color:var(--fg);padding:6px 14px;border-radius:8px;font:500 13px/1 inherit;cursor:pointer}
.seg button.on{background:var(--card);box-shadow:0 1px 3px rgba(0,0,0,.15)}
.kpis{display:grid;grid-template-columns:repeat(6,1fr);gap:12px}
.card{background:var(--card);border-radius:22px;box-shadow:var(--shadow);padding:18px 20px}
.kpi .v{font:700 26px/1.1 -apple-system,"SF Pro Display",system-ui;letter-spacing:-.02em;font-variant-numeric:tabular-nums;margin-top:4px}
.kpi .k{color:var(--mute);font-size:12px;font-weight:500}.kpi .s{height:40px;margin:8px -6px -6px}
.grid{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-top:12px}
.full{margin-top:12px}
.head{display:flex;justify-content:space-between;align-items:baseline;gap:12px;flex-wrap:wrap;margin-bottom:6px}
.head h3{margin:0;font-size:15px}.head .sub{color:var(--mute);font-size:13px}
.legend{display:flex;gap:14px;font-size:12px;color:var(--mute)}.legend i{display:inline-block;width:10px;height:10px;border-radius:3px;margin-right:5px;vertical-align:-1px}
.c-tl{height:190px}.c-tl.last{height:230px}.c-md{height:320px}
.sep{border-top:1px solid var(--line);margin:14px 0}
.insights{list-style:none;margin:0;padding:0;display:grid;gap:10px}
.insights li{display:flex;gap:12px;align-items:center;padding:12px 14px;border-radius:14px;background:var(--track)}
.insights .e{flex:none;width:34px;height:34px;border-radius:10px;display:grid;place-items:center;font-size:17px;background:var(--card)}
.insights b{font-variant-numeric:tabular-nums}.insights span{color:var(--mute);font-size:13px;display:block}
.empty{color:var(--mute);text-align:center;padding:60px 0}
footer{color:var(--mute);font-size:12px;text-align:center;margin-top:32px}
@media (max-width:900px){.hero{grid-template-columns:1fr;padding:24px}.kpis{grid-template-columns:repeat(3,1fr)}.grid{grid-template-columns:1fr}h1{font-size:40px}}
@media (max-width:520px){.kpis{grid-template-columns:repeat(2,1fr)}main{padding:16px 16px 40px}}
</style></head><body><main>
<section class="hero">
  <div>
    <div class="eyebrow">Profiler report</div>
    <h1 id="chip"></h1>
    <div class="spec" id="spec"></div>
    <div class="verdict" id="verdict"></div>
  </div>
  <div class="rings" id="rings"></div>
</section>
<div class="bar"><h2>How you use it</h2>
  <div class="seg" id="range"><button data-h="24">24 hours</button><button data-h="168" class="on">7 days</button><button data-h="720">30 days</button></div></div>
<div id="out"></div>
<footer id="foot"></footer>
</main>
<script>__ECHARTS__</script>
<script>
const D=__DATA__, M=__META__;
const dark=matchMedia('(prefers-color-scheme: dark)');
const css=v=>getComputedStyle(document.documentElement).getPropertyValue(v).trim();
const $=s=>document.querySelector(s);
const HOUR=3600e3, DAYS=['Mon','Tue','Wed','Thu','Fri','Sat','Sun'];
let hours=168, heat='cpu', charts=[];

const f1=v=>v.toFixed(1), pct=v=>Math.round(v)+'%';
const fmtMB=mb=>!mb?'0':mb>=1024?(mb/1024).toFixed(1)+' GB':mb>=10?mb.toFixed(0)+' MB':mb.toFixed(1)+' MB';
const fmtT=(t,o)=>new Date(t).toLocaleString([],o||{weekday:'short',hour:'2-digit',minute:'2-digit'});
const p95=a=>{if(!a.length)return 0;const s=[...a].sort((x,y)=>x-y);return s[Math.min(s.length-1,Math.floor(s.length*.95))]};
const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
const grad=(c,a=.35)=>new echarts.graphic.LinearGradient(0,0,0,1,[{offset:0,color:hexA(c,a)},{offset:1,color:hexA(c,0)}]);
function hexA(h,a){const n=parseInt(h.slice(1),16);return `rgba(${n>>16},${n>>8&255},${n&255},${a})`}

function mk(el,opt){const c=echarts.init(typeof el==='string'?$(el):el,null,{renderer:'canvas'});c.setOption({textStyle:{fontFamily:'-apple-system,BlinkMacSystemFont,system-ui'},animationDuration:700,...opt});charts.push(c);return c}
function tip(extra){return{trigger:'axis',backgroundColor:css('--card'),borderColor:css('--line'),borderWidth:1,padding:[8,12],textStyle:{color:css('--fg'),fontSize:12},extraCssText:'border-radius:12px;box-shadow:0 8px 24px rgba(0,0,0,.18)',axisPointer:{type:'line',lineStyle:{color:css('--mute'),type:'dashed'}},...extra}}
function axes(yfmt,ymax,interval){const mute=css('--mute'),line=css('--line');return{
  xAxis:{type:'time',axisLine:{lineStyle:{color:line}},axisTick:{show:false},axisLabel:{color:mute,hideOverlap:true},splitLine:{show:false}},
  yAxis:{type:'value',max:ymax,interval,splitNumber:3,axisLabel:{color:mute,formatter:yfmt},splitLine:{lineStyle:{color:line}}}}}

// Samples as [t,v] with a null after each gap (Mac asleep, app closed), so lines break instead of bridging.
function series(S,f){const out=[];let prev=null;for(const s of S){if(prev&&s.t-prev>5*60e3)out.push([prev+60e3,null]);out.push([s.t,f(s)]);prev=s.t}return out}
function buckets(S,size,start){const m=new Map();for(const s of S){const k=Math.floor((s.t-start)/size);let b=m.get(k);if(!b)m.set(k,b={t:start+k*size+size/2,n:0,mem:0,swap:0,swapMax:0,p:0,e:0,press:0,in:0,out:0});
  b.n++;b.mem+=s.usedMemGB;b.swap+=s.swapGB;b.swapMax=Math.max(b.swapMax,s.swapGB);b.p+=s.cpuP;b.e+=s.cpuE;b.press+=s.pressure>=2;b.in+=s.netInMB||0;b.out+=s.netOutMB||0}
  return[...m.values()].sort((a,b)=>a.t-b.t)}

function hero(S){
  $('#chip').textContent=M.chip;
  const span=D.length?`${fmtT(D[0].t,{month:'short',day:'numeric'})} – ${fmtT(D.at(-1).t,{month:'short',day:'numeric'})}`:'no samples yet';
  $('#spec').textContent=`${M.ram} GB memory · ${M.cores} CPU cores · ${D.length.toLocaleString()} samples · ${span}`;
  const icon={ok:'✓',upgrade:'!',learning:'…'}[M.state];
  $('#verdict').className='verdict '+M.state;
  $('#verdict').innerHTML=`<div class="icon">${icon}</div><div><b>${esc(M.title)}</b><span>${esc(M.detail)}</span>`
    +(M.state==='learning'?`<div class="progress"><i style="width:${Math.min(100,M.hours/M.needHours*100)}%"></i></div><span>${Math.floor(M.hours)} of ${M.needHours} hours collected</span>`:'')
    +(M.battery?`<span style="display:block;margin-top:6px;color:var(--orange)">${esc(M.battery)}</span>`:'')
    +(M.buy?`<br><a href="${esc(M.buy)}" target="_blank" rel="noopener">Find it on Amazon →</a>`:'')+'</div>';
  const last=D.at(-1)||{};
  const rings=[
    ['Memory','p95 used + swap vs RAM',S.length?p95(S.map(s=>s.usedMemGB+s.swapGB))/M.ram*100:0,v=>v<75?'--green':v<100?'--orange':'--red'],
    ['CPU','p95 performance cores',S.length?p95(S.map(s=>s.cpuP))*100:0,v=>v<60?'--green':v<85?'--orange':'--red'],
    ['Disk','space used',last.diskTotalGB?(1-last.diskFreeGB/last.diskTotalGB)*100:0,v=>v<80?'--blue':v<90?'--orange':'--red'],
    last.batteryHealth!=null?['Battery',`health · ${last.batteryCycles??0} cycles`,last.batteryHealth*100,v=>v>=85?'--green':v>=80?'--orange':'--red']
      :['Calm','time without memory pressure',S.length?S.filter(s=>s.pressure<2).length/S.length*100:100,v=>v>=95?'--green':v>=90?'--orange':'--red']];
  $('#rings').innerHTML=rings.map((r,i)=>`<div class="ring"><div class="g" id="ring${i}"></div><div class="l">${r[0]}<small>${r[1]}</small></div></div>`).join('');
  rings.forEach((r,i)=>{const c=css(r[3](r[2]));mk('#ring'+i,{series:[{type:'gauge',startAngle:220,endAngle:-40,min:0,max:100,radius:'88%',
    progress:{show:true,roundCap:true,width:12,itemStyle:{color:new echarts.graphic.LinearGradient(0,0,1,0,[{offset:0,color:hexA(c,.55)},{offset:1,color:c}])}},
    axisLine:{roundCap:true,lineStyle:{width:12,color:[[1,css('--track')]]}},pointer:{show:false},axisTick:{show:false},splitLine:{show:false},axisLabel:{show:false},
    title:{show:false},detail:{offsetCenter:[0,'5%'],formatter:()=>Math.round(r[2])+'%',color:css('--fg'),fontSize:24,fontWeight:700},
    data:[{value:Math.min(r[2],100)}]}]})});
}

function render(){
  charts.forEach(c=>c.dispose());charts=[];
  const end=D.length?D.at(-1).t:Date.now(), start=end-hours*HOUR, S=D.filter(s=>s.t>=start);
  hero(S);
  $('#foot').textContent=`Generated ${new Date().toLocaleString()} · All data stays on this Mac`;
  if(S.length<2){$('#out').innerHTML='<div class="card empty">Not enough samples in this range yet. Profiler records one per minute while it runs.</div>';return}

  const hb=buckets(S,hours<=24?15*60e3:hours<=168?HOUR:4*HOUR,start), sum=f=>S.reduce((a,s)=>a+(f(s)||0),0);
  const kpis=[
    ['Avg memory',f1(sum(s=>s.usedMemGB)/S.length)+' GB',hb.map(b=>[b.t,b.mem/b.n]),'--blue'],
    ['Peak swap',f1(Math.max(...S.map(s=>s.swapGB)))+' GB',hb.map(b=>[b.t,b.swapMax]),'--orange'],
    ['Under pressure',f1(S.filter(s=>s.pressure>=2).length/S.length*100)+'%',hb.map(b=>[b.t,b.press/b.n*100]),'--red'],
    ['Avg P-cores',pct(sum(s=>s.cpuP)/S.length*100),hb.map(b=>[b.t,b.p/b.n*100]),'--purple'],
    ['Downloaded',fmtMB(sum(s=>s.netInMB)),hb.map(b=>[b.t,b.in]),'--green'],
    ['Uploaded',fmtMB(sum(s=>s.netOutMB)),hb.map(b=>[b.t,b.out]),'--teal']];
  $('#out').innerHTML=`<div class="kpis">${kpis.map((k,i)=>`<div class="card kpi"><div class="k">${k[0]}</div><div class="v">${k[1]}</div><div class="s" id="sp${i}"></div></div>`).join('')}</div>
  <div class="card full">
    <div class="head"><h3>Memory</h3><div class="legend"><span><i style="background:var(--blue)"></i>Used</span><span><i style="background:var(--orange)"></i>Swap</span><span><i style="background:${hexA(css('--red'),.35)}"></i>Memory pressure</span></div></div>
    <div class="c-tl" id="tl-mem"></div><div class="sep"></div>
    <div class="head"><h3>CPU</h3><div class="legend"><span><i style="background:var(--purple)"></i>Performance cores</span><span><i style="background:var(--green)"></i>Efficiency cores</span></div></div>
    <div class="c-tl" id="tl-cpu"></div><div class="sep"></div>
    <div class="head"><h3>Network</h3><div class="legend"><span><i style="background:var(--green)"></i>Download</span><span><i style="background:var(--teal)"></i>Upload</span></div></div>
    <div class="c-tl last" id="tl-net"></div>
  </div>
  <div class="grid">
    <div class="card"><div class="head"><h3>Weekly rhythm</h3><div class="seg" id="heatSeg"><button data-k="cpu">CPU</button><button data-k="mem">Memory</button><button data-k="net">Network</button></div></div><div class="c-md" id="heat" style="height:440px"></div></div>
    <div class="card"><div class="head"><h3>Highlights</h3><span class="sub">${S.length.toLocaleString()} samples</span></div><ul class="insights" id="ins"></ul></div>
  </div>
  <div class="grid">
    <div class="card"><div class="head"><h3>Top apps by CPU</h3><span class="sub">avg % of one core</span></div><div class="c-md" id="appsCpu"></div></div>
    <div class="card"><div class="head"><h3>Where memory goes</h3><span class="sub">avg footprint</span></div><div class="c-md" id="appsMem"></div></div>
  </div>`;

  kpis.forEach((k,i)=>mk('#sp'+i,{grid:{left:0,right:0,top:2,bottom:0},xAxis:{type:'time',show:false},yAxis:{type:'value',show:false,min:0},
    series:[{type:'line',data:k[2],showSymbol:false,smooth:.3,lineStyle:{width:1.5,color:css(k[3])},areaStyle:{color:grad(css(k[3]),.3)}}]}));
  timelines(S,hb);
  heatmap(S);
  apps(S);
  insights(S,hb);
}

function timelines(S,hb){
  const blue=css('--blue'),orange=css('--orange'),purple=css('--purple'),green=css('--green'),teal=css('--teal'),red=css('--red');
  const grid={left:52,right:12,top:10,bottom:24};
  // memory pressure as red bands behind the lines
  const bands=[];let run=null;
  const pad=hours*HOUR/600;
  for(const s of S){if(s.pressure>=2){if(run&&s.t-run[1].xAxis<=15*60e3)run[1].xAxis=s.t+pad;else bands.push(run=[{xAxis:s.t-pad},{xAxis:s.t+pad}])}}
  const line=(name,data,c,area=true,w=1.6)=>({name,type:'line',data,showSymbol:false,sampling:'lttb',lineStyle:{width:w,color:c},itemStyle:{color:c},areaStyle:area?{color:grad(c)}:undefined,emphasis:{disabled:true}});
  const mem=mk('#tl-mem',{grid,tooltip:tip({valueFormatter:v=>v==null?'–':f1(v)+' GB'}),...axes('{value} GB',v=>Math.ceil(Math.max(v.max*1.05,M.ram*1.15))),
    series:[{...line('Used',series(S,s=>s.usedMemGB),blue),
        markLine:{silent:true,symbol:'none',lineStyle:{color:red,type:[6,4],opacity:.7},label:{position:'insideEndTop',color:red,formatter:`${M.ram} GB RAM`},data:[{yAxis:M.ram}]},
        markArea:{silent:true,itemStyle:{color:hexA(red,.16)},data:bands.slice(0,400)}},
      line('Swap',series(S,s=>s.swapGB),orange)]});
  const cpu=mk('#tl-cpu',{grid,tooltip:tip({valueFormatter:v=>v==null?'–':pct(v)}),...axes('{value}%',100,50),
    series:[line('P-cores',series(S,s=>s.cpuP*100),purple),line('E-cores',series(S,s=>s.cpuE*100),green,false,1.2)]});
  const net=mk('#tl-net',{grid:{...grid,bottom:62},tooltip:tip({valueFormatter:v=>fmtMB(Math.abs(v))}),...axes(v=>fmtMB(Math.abs(v))),
    dataZoom:[{type:'slider',height:24,bottom:8,borderColor:'transparent',backgroundColor:css('--track'),fillerColor:hexA(blue,.15),
      dataBackground:{lineStyle:{color:hexA(blue,.5)},areaStyle:{color:hexA(blue,.15)}},selectedDataBackground:{lineStyle:{color:blue},areaStyle:{color:hexA(blue,.3)}},
      handleStyle:{color:css('--card'),borderColor:css('--mute')},moveHandleSize:0,textStyle:{color:css('--mute')},labelFormatter:v=>fmtT(v)}],
    series:[{name:'Download',type:'bar',stack:'n',data:hb.map(b=>[b.t,b.in]),itemStyle:{color:green,borderRadius:[3,3,0,0]},barMaxWidth:14},
      {name:'Upload',type:'bar',stack:'n',data:hb.map(b=>[b.t,-b.out]),itemStyle:{color:teal,borderRadius:[0,0,3,3]},barMaxWidth:14}]});
  [mem,cpu].forEach(c=>c.setOption({dataZoom:[{type:'inside',filterMode:'none'}]}));
  net.setOption({dataZoom:[{},{type:'inside',filterMode:'none'}]});
  [mem,cpu,net].forEach(c=>c.group='tl');echarts.connect('tl');
}

function heatmap(S){
  const m={};
  for(const s of S){const d=new Date(s.t),k=((d.getDay()+6)%7)*24+d.getHours(),v=heat==='cpu'?s.cpuP*100:heat==='mem'?s.usedMemGB:(s.netInMB||0)+(s.netOutMB||0);
    (m[k]??=[0,0])[0]+=v;m[k][1]++}
  const data=Object.entries(m).map(([k,[v,n]])=>[k%24,Math.floor(k/24),+(v/n).toFixed(2)]);
  const max=Math.max(...data.map(d=>d[2]),heat==='cpu'?20:1), unit={cpu:'%',mem:' GB',net:' MB/min'}[heat];
  mk('#heat',{tooltip:{...tip({trigger:'item'}),formatter:p=>`${DAYS[p.value[1]]} ${String(p.value[0]).padStart(2,'0')}:00<br><b>${p.value[2]}${unit}</b> avg`},
    grid:{left:38,right:8,top:6,bottom:52},
    xAxis:{type:'category',data:[...Array(24).keys()].map(h=>String(h).padStart(2,'0')),axisLine:{show:false},axisTick:{show:false},axisLabel:{color:css('--mute'),interval:2},splitArea:{show:false}},
    yAxis:{type:'category',data:DAYS,inverse:true,axisLine:{show:false},axisTick:{show:false},axisLabel:{color:css('--mute')}},
    visualMap:{min:0,max,calculable:false,text:[(+max).toFixed(heat==='cpu'?0:1)+unit,'0'],orient:'horizontal',left:'center',bottom:0,itemHeight:120,itemWidth:10,textStyle:{color:css('--mute')},
      inRange:{color:dark.matches?['#1c1c3a','#3634a3','#5e5ce6','#bf5af2','#ff375f']:['#eef0ff','#b8b6ff','#5e5ce6','#bf5af2','#ff375f']}},
    series:[{type:'heatmap',data,itemStyle:{borderColor:css('--card'),borderWidth:3,borderRadius:5},emphasis:{itemStyle:{borderColor:css('--fg'),borderWidth:1}}}]});
  document.querySelectorAll('#heatSeg button').forEach(b=>{b.classList.toggle('on',b.dataset.k===heat);b.onclick=()=>{heat=b.dataset.k;const i=charts.findIndex(c=>c.getDom().id==='heat');charts[i].dispose();charts.splice(i,1);heatmap(S)}});
}

function appStats(S){
  const m={};
  for(const s of S)for(const a of s.apps||[]){const r=m[a.name]??={name:a.name,cpu:0,mem:0,peak:0};r.cpu+=a.cpu;r.mem+=a.memGB;r.peak=Math.max(r.peak,a.memGB)}
  // apps only count in samples where they made the top 10, so these averages are lower bounds
  return Object.values(m).map(r=>({...r,cpu:r.cpu/S.length*100,mem:r.mem/S.length}));
}

function apps(S){
  const A=appStats(S);
  if(!A.length){['#appsCpu','#appsMem'].forEach(id=>$(id).innerHTML='<div class="empty">Per-app data is recorded from this version on.</div>');return}
  const top=[...A].sort((a,b)=>b.cpu-a.cpu).slice(0,10).reverse();
  mk('#appsCpu',{grid:{left:8,right:48,top:4,bottom:4,containLabel:true},tooltip:{...tip({trigger:'item'}),formatter:p=>`${esc(p.name)}<br><b>${f1(p.value)}%</b> of one core on average`},
    xAxis:{type:'value',show:false},yAxis:{type:'category',data:top.map(a=>a.name),axisLine:{show:false},axisTick:{show:false},axisLabel:{color:css('--fg'),fontSize:12,width:130,overflow:'truncate'}},
    series:[{type:'bar',data:top.map(a=>+a.cpu.toFixed(1)),barWidth:14,showBackground:true,backgroundStyle:{color:css('--track'),borderRadius:7},
      itemStyle:{borderRadius:7,color:new echarts.graphic.LinearGradient(0,0,1,0,[{offset:0,color:css('--indigo')},{offset:1,color:css('--purple')}])},
      label:{show:true,position:'right',color:css('--mute'),formatter:p=>p.value+'%'}}]});
  const pal=['--blue','--purple','--indigo','--teal','--green','--orange','--red'].map(css);
  const mem=[...A].sort((a,b)=>b.mem-a.mem).slice(0,14);
  mk('#appsMem',{tooltip:{...tip({trigger:'item'}),formatter:p=>`${esc(p.name)}<br><b>${f1(p.value)} GB</b> avg · ${f1(p.data.peak)} GB peak`},
    series:[{type:'treemap',roam:false,nodeClick:false,breadcrumb:{show:false},width:'100%',height:'100%',
      itemStyle:{borderColor:css('--card'),borderWidth:3,gapWidth:3,borderRadius:10},
      label:{color:'#fff',fontSize:12,fontWeight:600,formatter:p=>`${p.name}\n{s|${f1(p.value)} GB}`,rich:{s:{color:'rgba(255,255,255,.8)',fontSize:11,fontWeight:400,lineHeight:18}}},
      data:mem.map((a,i)=>({name:a.name,value:+a.mem.toFixed(2),peak:a.peak,itemStyle:{color:new echarts.graphic.LinearGradient(0,0,1,1,[{offset:0,color:pal[i%pal.length]},{offset:1,color:hexA(pal[i%pal.length],.7)}])}}))}]});
}

function insights(S,hb){
  const byHour=Array.from({length:24},()=>[0,0]);for(const s of S){const h=new Date(s.t).getHours();byHour[h][0]+=s.cpuP;byHour[h][1]++}
  const busy=byHour.map(([v,n],h)=>[n?v/n:0,h]).sort((a,b)=>b[0]-a[0])[0];
  const peak=S.reduce((a,s)=>s.usedMemGB+s.swapGB>a.usedMemGB+a.swapGB?s:a);
  let streak=0,cur=0,prev=null;
  for(const s of S){const cont=prev&&s.t-prev<=5*60e3;cur=s.pressure>=2?(cont?cur+(s.t-prev)/60e3:1):0;prev=s.t;streak=Math.max(streak,cur)}
  const dl=hb.reduce((a,b)=>b.in>a.in?b:a,hb[0]);
  const A=appStats(S), cpuHog=[...A].sort((a,b)=>b.cpu-a.cpu)[0], memHog=[...A].sort((a,b)=>b.peak-a.peak)[0];
  const up=S.length; // one sample per minute while running
  const rows=[
    ['⏱',`Busiest hour: <b>${String(busy[1]).padStart(2,'0')}:00</b>`,`performance cores ${pct(busy[0]*100)} busy on average`],
    ['📈',`Peak memory: <b>${f1(peak.usedMemGB+peak.swapGB)} GB</b>`,`used + swap, ${fmtT(peak.t)} · you have ${M.ram} GB`],
    ['🔥',streak?`Longest pressure streak: <b>${Math.round(streak)} min</b>`:'<b>No memory pressure</b>',streak?'macOS was squeezing memory for this long in one go':'macOS never had to squeeze memory in this range'],
    cpuHog&&['⚡',`Hungriest app: <b>${esc(cpuHog.name)}</b>`,`${f1(cpuHog.cpu)}% of a core on average`],
    memHog&&['🧠',`Biggest memory user: <b>${esc(memHog.name)}</b>`,`up to ${f1(memHog.peak)} GB at once`],
    dl&&dl.in>0&&['⬇️',`Heaviest download: <b>${fmtMB(dl.in)}</b>`,`around ${fmtT(dl.t)}`],
    ['💻',`Profiler ran <b>${Math.round(up/60)} h</b>`,`${Math.round(up/(hours*60)*100)}% of the selected range`]].filter(Boolean);
  $('#ins').innerHTML=rows.map(r=>`<li><div class="e">${r[0]}</div><div>${r[1]}<span>${r[2]}</span></div></li>`).join('');
}

document.querySelectorAll('#range button').forEach(b=>b.onclick=()=>{hours=+b.dataset.h;document.querySelectorAll('#range button').forEach(x=>x.classList.toggle('on',x===b));render()});
addEventListener('resize',()=>charts.forEach(c=>c.resize()));
dark.addEventListener('change',render);
render();
</script></body></html>
"""#
}
