const P=(t,s)=>'<div class="row sp" style="margin-bottom:6px"><span style="color:#2563eb">‹ Sleep</span><span class=mut style="font-size:13px">'+t+'</span><span></span></div><h1>Sleep</h1><div class=mut style="font-size:13px;margin:2px 0 10px">'+s+'</div>';
const hm=m=>Math.floor(m/60)+' h '+(m%60?String(m%60).padStart(2,'0')+' m':'');
const clk=m=>{m=((m%1440)+1440)%1440;let h=Math.floor(m/60),mm=m%60;return(h%12||12)+':'+String(mm).padStart(2,'0')+(h<12?' AM':' PM')};
const day=m=>m>=1440?'tomorrow':'today';
function ring(a,len,size=240){const r=size/2-18,c=size/2,pt=(m,rr)=>{const t=(m/1440)*2*Math.PI-Math.PI/2;return[c+rr*Math.cos(t),c+rr*Math.sin(t)]};
let s=`<svg width=${size} height=${size}><circle cx=${c} cy=${c} r=${r} fill=none stroke="rgba(15,23,42,.08)" stroke-width=22 />`;
for(let h=0;h<24;h+=6){const[x,y]=pt(h*60,r+22);s+=`<text x=${x} y=${y+4} font-size=10 text-anchor=middle fill="#64748b">${['12a','6a','12p','6p'][h/6]}</text>`}
const arc=(m0,l,rr,col,w,dash)=>{const L=Math.min(l,1440),[x0,y0]=pt(m0,rr),[x1,y1]=pt(m0+L,rr);return `<path d="M${x0} ${y0} A${rr} ${rr} 0 ${L>720?1:0} 1 ${x1} ${y1}" fill=none stroke="${col}" stroke-width=${w} stroke-linecap=round ${dash?'stroke-dasharray="2 6"':''}/>`};
s+=arc(a,len,r,'#6366f1',22);
if(len>1440)s+=arc(a,len-1440,r-17,'#a5b4fc',9);
const[bx,by]=pt(a,r),[wx,wy]=pt(a+len,r);
s+=`<circle cx=${bx} cy=${by} r=13 fill=#fff stroke=#4f46e5 stroke-width=3 /><text x=${bx} y=${by+4} font-size=11 text-anchor=middle>🛏</text><circle cx=${wx} cy=${wy} r=13 fill=#fff stroke=#4f46e5 stroke-width=3 /><text x=${wx} y=${wy+4} font-size=11 text-anchor=middle>⏰</text>`;
return s+'</svg>'}
const E=(a,len)=>({a,len,w:a+len});
const wheel=(items,w=1)=>'<div style="flex:'+w+';height:150px;overflow:hidden;position:relative;text-align:center;border-radius:14px;background:var(--card);display:flex;flex-direction:column;justify-content:center"><div style="position:absolute;left:5px;right:5px;top:55px;height:40px;border-radius:10px;background:rgba(99,102,241,.16)"></div>'+items.map((t,i)=>`<div style="height:30px;line-height:30px;position:relative;font-size:${i==2?21:15}px;font-weight:${i==2?700:400};opacity:${i==2?1:.55-Math.abs(i-2)*.15}">${t}</div>`).join('')+'</div>';
const fmt=m=>clk(m);
const around=(m,step,n=5)=>Array.from({length:n},(_,i)=>m+(i-2)*step);
const tm=(m,step=5)=>wheel(around(m,step).map(clk));
const note=(t,c='#eef2ff')=>`<div class=card style="background:${c};font-size:13px;margin:10px 0">${t}</div>`;
const read=(ic,l,t,d)=>`<div class=ban style="background:var(--card)"><small>${l}</small><b>${t}</b><i>${d}</i></div>`;
