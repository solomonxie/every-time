const SNOWR=SNOW.map((v,i)=>v/DIM[i]);
const pSnow=i=>{let m=0,c=0;for(;m<12;m++){if(i<c+DIM[m])break;c+=DIM[m]}const x=(i-c+.5)/DIM[m]-.5,b=x<0?(m+11)%12:(m+1)%12,t=Math.abs(x);return SNOWR[m]*(1-t)+SNOWR[b]*t}
const chance=(m,d,snow)=>Math.min(.95,(snow?pSnow(doy(m,d-1))*1.6:pRain(doy(m,d-1))*1.05)*(1+.25*Math.sin(m*7+d*3.1)));
const lerp=(a,b,f)=>a.map((v,i)=>Math.round(v+(b[i]-v)*f));
function heat(t,snow){const W=[255,199,102],M=[235,237,244],C=snow?[89,64,204]:[38,102,242];const c=t<.5?lerp(W,M,t*2):lerp(M,C,(t-.5)*2);return`rgb(${c})`}
const ICON=i=>SNOW[i]>=3?'❄️':RAIN[i]/DIM[i]>.3?'🌧':RAIN[i]/DIM[i]>.15?'⛅':'☀️';
const TINT=i=>{const r=RAIN[i]/DIM[i];return SNOW[i]>=3?'rgba(14,165,233,.15)':r>.3?'rgba(59,130,246,.15)':r>.15?'rgba(100,116,139,.12)':'rgba(245,158,11,.17)'};
const FULL=['January','February','March','April','May','June','July','August','September','October','November','December'];
function cal(mi,snow,o={}){const first=new Date(2026,mi,1).getDay(),ceil=snow?.4:.6,h=o.h||50;
 let s='<div class=cal>'+'SMTWTFS'.split('').map(x=>`<span class=wd>${x}</span>`).join('')+'<i></i>'.repeat(first);
 for(let d=1;d<=DIM[mi];d++){const c=chance(mi,d,snow),t=Math.min(1,c/ceil);
  s+=`<div class=cell style="height:${h}px;background:${heat(t,snow)};color:${t>.65?'#fff':'#111'};${mi==11&&d==17?'outline:2px solid #0f172a':''}">${d}<b>${Math.round(c*100)}</b></div>`}
 return s+'</div>'}
function legend(snow){return`<div class=leg style="background:linear-gradient(90deg,${[0,.25,.5,.75,1].map(t=>heat(t,snow)).join(',')})"></div><div class="row sp mut" style="font-size:10px;margin-top:4px"><span>Unlikely</span><span>${snow?40:60}%+ chance</span></div>`}
function banners(){return`<div class=row style="gap:10px"><div class="ban snow"><small>FIRST SNOW <span>❄️</span></small><b>Nov 29</b><i>Nov 4 – Dec 12</i></div><div class="ban rain"><small>RAINY SEASON <span>🌧</span></small><b>Jun – Aug</b><i>36 rainy days</i></div></div>`}
function tiles(sel,extra){return'<div class=tiles>'+MON.map((m,i)=>`<div class=tile style="background:${TINT(i)};${i==sel?'outline:2px solid var(--fg)':''}"><div class=m><span>${m}</span><span>${ICON(i)}</span></div>${extra?extra(i):`<div>${RAIN[i]} rain${SNOW[i]?` · ${SNOW[i]} snow`:''}</div>`}</div>`).join('')+'</div>'}
const head=(t='Rain or Shine')=>`<h1>${t}</h1><div class=row style="margin:10px 0 14px"><span class="pill on">📍 Beijing ▾</span><span class="pill mut">5 yrs</span></div>`;
const sum=mi=>`<div class=row style="gap:22px;margin:4px 0 12px"><div><div class=big style="color:#3b82f6">${RAIN[mi]}</div><div class=mut style="font-size:12px">rainy days</div></div>${SNOW[mi]?`<div><div class=big style="color:#0ea5e9">${SNOW[mi]}</div><div class=mut style="font-size:12px">snow days</div></div>`:''}</div>`;
const peak=(mi,snow)=>{let b=1,v=0;for(let d=1;d<=DIM[mi];d++){const c=chance(mi,d,snow);if(c>v){v=c;b=d}}return`<div class=card style="margin-top:12px"><div class=lbl style="margin:0 0 4px">${snow?'Snowiest':'Wettest'} day</div><b style="font-size:19px">${MON[mi]} ${b} · ${Math.round(v*100)}% chance</b></div>`};
const seg=(a,b,on)=>`<div class=seg><span class="${on?'':'on'}">${a}</span><span class="${on?'on':''}">${b}</span></div>`;
document.title='redesign';
