/* Stroke-rate detector for a phone fixed in a rowing boat.
   © 2026 SílviaCS. Tots els drets reservats.

   1. Resample to 25 Hz.
   2. Remove gravity and keep only the horizontal movement, then find the
      boat's fore-aft axis (the horizontal direction that moves most) so that
      waves (vertical) and roll matter less.
   3. Band-pass the fore-aft signal (0.15–3 Hz) and autocorrelate the last 10 s.
   4. Every repeat that could be a stroke period (15–48 spm) is a candidate,
      including half and double lags. Each candidate is scored by how well the
      signal repeats AND how close it is to the expected rate (the last stable
      rate, or the target before there is one). This stops the jumps to double
      or half the real rate that a long stroke (two pushes per stroke) or a
      short, choppy stroke can cause.
   5. The output is the median of the last 5 estimates. A big change is only
      accepted when it lasts 3 seconds, a jump to about double or half when it
      lasts 7 seconds. */
(function(root){
const HZ=25,WIN=10*HZ,MIN_SPM=15,MAX_SPM=48;
const MINL=Math.floor(60*HZ/MAX_SPM),MAXL=Math.ceil(60*HZ/MIN_SPM);

function Detector(){this.reset()}
Detector.prototype.reset=function(){
  this.t=null;this.acc=[0,0,0];this.gacc=[0,0,0];this.n=0;
  this.lin=[];this.grav=[0,0,0];this.gInit=false;
  this.raw=[];this.rate=null;this.pending=null;this.pendN=0;this.conf=0;this.still=false;this.ref=null;
};
/* t in ms; a = acceleration without gravity [x,y,z] (or null);
   g = acceleration including gravity [x,y,z] (or null) */
Detector.prototype.add=function(t,a,g){
  let lin=a,gv=null;
  if(g&&a)gv=[g[0]-a[0],g[1]-a[1],g[2]-a[2]];
  else if(g&&!a){                         // no separate gravity: low-pass it out
    if(!this.gInit){this.grav=g.slice();this.gInit=true}
    for(let i=0;i<3;i++)this.grav[i]+=0.02*(g[i]-this.grav[i]);
    gv=this.grav.slice();lin=[g[0]-gv[0],g[1]-gv[1],g[2]-gv[2]];
  }
  if(!lin)return;
  if(this.t==null)this.t=t;
  for(let i=0;i<3;i++){this.acc[i]+=lin[i]||0;if(gv)this.gacc[i]+=gv[i]}
  this.n++;
  while(t-this.t>=1000/HZ){
    const k=this.n||1,s=this.acc.map(v=>v/k),gg=this.gacc.map(v=>v/k);
    this.lin.push([s,gg]);if(this.lin.length>WIN+2*HZ)this.lin.shift();
    this.acc=[0,0,0];this.gacc=[0,0,0];this.n=0;this.t+=1000/HZ;
  }
};
function dot(a,b){return a[0]*b[0]+a[1]*b[1]+a[2]*b[2]}
function norm(a){const m=Math.hypot(a[0],a[1],a[2])||1;return[a[0]/m,a[1]/m,a[2]/m]}

/* fore-aft signal of the last WIN samples */
Detector.prototype.surge=function(){
  const L=this.lin.slice(-WIN);if(L.length<WIN)return null;
  let gs=[0,0,0];L.forEach(([,g])=>{gs[0]+=g[0];gs[1]+=g[1];gs[2]+=g[2]});
  const hasG=Math.hypot(...gs)>1;
  const up=hasG?norm(gs):null;
  const h=L.map(([s])=>{if(!up)return s;const d=dot(s,up);return[s[0]-d*up[0],s[1]-d*up[1],s[2]-d*up[2]]});
  const m=[0,0,0];h.forEach(v=>{m[0]+=v[0];m[1]+=v[1];m[2]+=v[2]});m.forEach((v,i)=>m[i]=v/h.length);
  const C=[[0,0,0],[0,0,0],[0,0,0]];
  h.forEach(v=>{const d=[v[0]-m[0],v[1]-m[1],v[2]-m[2]];for(let i=0;i<3;i++)for(let j=0;j<3;j++)C[i][j]+=d[i]*d[j]});
  let e=[1,0.7,0.3];for(let k=0;k<30;k++){e=norm([dot(C[0],e),dot(C[1],e),dot(C[2],e)])} // main axis
  let x=h.map(v=>dot(v,e));
  // band-pass: subtract a 3 s moving average, then smooth over 5 samples (~0.2 s)
  const n=x.length,W=3*HZ,hp=new Array(n);let s=0,q=[];
  const cs=[0];for(let i=0;i<n;i++)cs.push(cs[i]+x[i]);
  for(let i=0;i<n;i++){const a=Math.max(0,i-W/2|0),b=Math.min(n,i+W/2|0);hp[i]=x[i]-(cs[b]-cs[a])/(b-a)}
  const y=hp.map((_,i)=>{let t=0,c=0;for(let j=i-2;j<=i+2;j++)if(j>=0&&j<n){t+=hp[j];c++}return t/c});
  return y;
};

function autocorr(x){
  const n=x.length;let r0=0;for(const v of x)r0+=v*v;
  const ac=[];for(let L=0;L<=Math.min(2*MAXL+2,n-HZ);L++){let s=0;for(let i=L;i<n;i++)s+=x[i]*x[i-L];ac[L]=r0?s/r0*n/(n-L):0}
  return{ac,r0:r0/n};
}
function peakAt(ac,L){            // refine a lag to the local maximum nearby, sub-sample
  L=Math.round(L);for(let k=0;k<4;k++){if(ac[L+1]>ac[L])L++;else if(ac[L-1]>ac[L])L--;else break}
  const a=ac[L-1],b=ac[L],c=ac[L+1];if(a==null||c==null)return{L,v:b};
  const den=a-2*b+c,off=den?Math.max(-.5,Math.min(.5,0.5*(a-c)/den)):0;
  return{L:L+off,v:b};
}

/* one estimate from the current window; target = the cox's target rate */
Detector.prototype.estimate=function(target){
  const x=this.surge();if(!x)return{rate:null,conf:0,warming:true};
  const {ac,r0}=autocorr(x);
  if(r0<0.003)return{rate:null,conf:0,still:true};
  const peaks=[];
  for(let L=MINL;L<=MAXL;L++)if(ac[L]>ac[L-1]&&ac[L]>=ac[L+1]&&ac[L]>0.15)peaks.push(peakAt(ac,L));
  if(!peaks.length)return{rate:null,conf:0};
  // A lag and its double (or half) often repeat almost equally well: a long
  // stroke has two pushes, an uneven crew makes every other stroke stronger.
  // Among the near-equal candidates, take the one closest to the expected
  // rate: the target (set by the cox or by the series) or the rate the cox
  // tapped in. Those are never twice or half the real rate.
  const cands=peaks.map(p=>{
    let pen=0;const L2=2*p.L;
    if(L2<ac.length-1){const q=peakAt(ac,L2);pen=Math.max(0,q.v-p.v)}
    return{spm:60*HZ/p.L,v:p.v,s:p.v-0.15*pen};
  });
  const top=Math.max(...cands.map(c=>c.s));
  const ref=this.ref||target||26;
  let best=null;
  for(const c of cands){
    if(c.s<top-0.25)continue;
    const lt=Math.log(c.spm/ref),prior=Math.exp(-(lt*lt)/(2*0.3*0.3));
    const score=c.s+0.7*prior;
    if(!best||score>best.score)best={spm:c.spm,score,v:c.v};
  }
  return{rate:best.spm,conf:best.v};
};

/* call once a second; returns the smoothed rate shown to the cox */
Detector.prototype.tick=function(target){
  const r=this.estimate(target);this.conf=Math.max(0,Math.min(1,r.conf||0));this.still=!!r.still;this.warming=!!r.warming;
  if(!r.rate||r.conf<0.3){this.raw=[];this.miss=(this.miss||0)+1;if(this.miss>5)this.rate=null;return this.rate}
  this.miss=0;
  this.raw.push(r.rate);if(this.raw.length>5)this.raw.shift();
  const med=[...this.raw].sort((a,b)=>a-b)[this.raw.length>>1];
  if(this.rate==null){if(this.raw.length>=2)this.rate=med;return this.rate}
  if(Math.abs(med-this.rate)/this.rate>0.15){         // big change: must last 3 s
    if(this.pending&&Math.abs(med-this.pending)/this.pending<0.12)this.pendN++;else{this.pending=med;this.pendN=1}
    const ratio=med/this.rate,octave=Math.abs(Math.log2(ratio))>0.8; // ~double or half: be extra sure
    if(this.pendN>=(octave?7:3)){this.rate=med;this.pending=null;this.pendN=0}
  }else{this.pending=null;this.pendN=0;this.rate+=0.4*(med-this.rate)}
  return this.rate;
};
/* the cox can tap a few strokes to tell the detector roughly where the rate is */
Detector.prototype.setRef=function(spm){this.ref=spm;this.rate=spm;this.raw=[];this.pending=null};

if(typeof module!=='undefined')module.exports={Detector,HZ};else root.StrokeDetector=Detector;
})(this);
