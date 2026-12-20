// Mock data: a Beijing-like climate. Replace with real history later.
const MON=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'];
const RAIN=[2,3,4,5,8,10,14,12,7,5,3,2];      // rainy days / month
const SUN=[18,15,14,13,13,11,9,11,15,17,16,18]; // clear days / month
const SNOW=[5,3,1,0,0,0,0,0,0,0,2,4];
const DIM=[31,28,31,30,31,30,31,31,30,31,30,31];
const FIRST_SNOW=[[2021,'Nov 7'],[2022,'Dec 1'],[2023,'Nov 4'],[2024,'Dec 12'],[2025,'Nov 29']];
const doy=(m,d)=>DIM.slice(0,m).reduce((a,b)=>a+b,0)+d;
function rng(s){return()=>(s=(s*16807)%2147483647)/2147483647}
// rain probability per day-of-year, smooth between month centers
function pRain(i){let m=0,c=0;for(;m<12;m++){if(i<c+DIM[m])break;c+=DIM[m]}
  const x=(i-c+.5)/DIM[m]-.5,a=m,b=x<0?(m+11)%12:(m+1)%12,t=Math.abs(x);
  const f=k=>RAIN[k]/DIM[k];return f(a)*(1-t)+f(b)*t}
function daily(year){const r=rng(year*7+3);return Array.from({length:365},(_,i)=>{
  const p=pRain(i),v=r();return v<p?'rain':(v<p+.12?'cloud':'sun')})}
const TODAY=doy(11,7);
const WET=[[doy(5,22),doy(7,28)]]; // Jun 22 – Aug 28
const css=(n)=>getComputedStyle(document.documentElement).getPropertyValue(n);
