/* PrismGlass 2.4 shared optical motion. Generated contract: shared/contract.json. */
(function(root){
  const clamp=(v,a,b)=>Math.max(a,Math.min(b,v));
  function wrap(seconds,period){if(!Number.isFinite(seconds)||!Number.isFinite(period)||period<=0)return 0;const r=seconds%period;return r<0?r+period:(r===0?0:r);}
  function spring(value,velocity,target,elapsed,k=300,damping=26){
    const t=clamp(elapsed,0,.06),x=value-target,a=damping*.5,d=k-a*a;
    let y,v;
    if(d>1e-9){const w=Math.sqrt(d),c=Math.cos(w*t),q=Math.sin(w*t)/w,e=Math.exp(-a*t);y=e*(x*c+(velocity+a*x)*q);v=e*(velocity*c-(a*velocity+k*x)*q);}
    else if(d< -1e-9){const w=Math.sqrt(-d),r1=-k/(a+w),r2=-a-w,b=(velocity-r1*x)/(r2-r1),h=x-b,e1=Math.exp(r1*t),e2=Math.exp(r2*t);y=h*e1+b*e2;v=r1*h*e1+r2*b*e2;}
    else {const e=Math.exp(-a*t),q=velocity+a*x;y=e*(x+q*t);v=e*(velocity-a*q*t);}
    if(Math.abs(y)<.001&&Math.abs(v)<.01)return [target,0,false];return[target+y,v,true];
  }
  function progressStep(value,velocity,target,elapsed){const d=target-value,sign=d<0?-1:1;return spring(value,sign*clamp(velocity*sign,0,14*Math.abs(d)),target,elapsed,196,28);}
  function spinner(seconds,reduced=false){if(reduced)return[-1.12,3.8,1,0];const p=wrap(wrap(seconds,1.9)*2*Math.PI/1.9+Math.PI*.19,2*Math.PI),s=2.86+1.96*Math.sin(p);return[p-s*.5,s,clamp(Math.pow(2.86/s,.10),.90,1.07),Math.cos(p)];}
  function progress(value,seconds,velocity=0,reduced=false){if(value>=0)return[0,clamp(value,0,1),reduced?0:velocity,wrap(seconds,1.1)/1.1];const t=reduced?.5:wrap(wrap(seconds,1.9)/1.9+.16,1),length=.14+.28*Math.pow(Math.sin(Math.PI*t),2),centre=-.08+1.16*t;return[centre-length*.5,centre+length*.5,reduced?0:(1.16+.14*Math.PI*Math.sin(2*Math.PI*t))/1.9,t];}
  root.PrismMotion=Object.freeze({spring,progressStep,spinner,progress,wrap,tapFloor:.16});
})(typeof window!=="undefined"?window:globalThis);
