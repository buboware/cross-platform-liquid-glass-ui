import fs from 'node:fs';
import vm from 'node:vm';
import crypto from 'node:crypto';
const reference=process.argv[2];
if(!reference)throw new Error('Pass the exact reference HTML path');
const html=fs.readFileSync(reference,'utf8');
const shared=html.slice(html.indexOf('  function makeSpring('),html.indexOf('  function resolveFluidTarget('));
const buttons=html.slice(html.indexOf('  function buttonSpring('),html.indexOf('  function releaseLensGestures('));
if(!shared.includes('function tickSprings')||!buttons.includes('wave=.92*m'))throw new Error('Unexpected HTML reference');
const cases=[];
for(const layer of ['base','light','field']){
 const context=vm.createContext({Math,console});
 const setup=`
 let now=0;const performance={now:()=>now};const requestAnimationFrame=()=>1;
 const clamp=(x,a,b)=>Math.min(b,Math.max(a,x));
 const state={elasticity:1.05,motionScale:1};let springFrame=0,lastSpringTime=0;
 const springs=new Map(),buttonSprings=new WeakMap(),originalStyle=new WeakMap(),pressedButtons=new Set();
 const reduced=()=>false,wakeOptics=()=>{},clearFluid=()=>{},setFluid=()=>{},isOpticalSurface=()=>true;
 const fluidContainerSelector='container',fluidButtonSelector='button';
 class Element{};
 const el=new Element();Object.assign(el,{dataset:{lgLayer:${JSON.stringify(layer)}},isConnected:true,style:{transform:''},offsetWidth:200,
 matches(s){return s==='button';},getBoundingClientRect(){return {left:0,top:0,width:200,height:56};}});
 `;
 vm.runInContext(setup+shared+buttons,context);
 vm.runInContext('pressButton(el,true,{clientX:134,clientY:17.92});',context);
 const frames=[];
 for(let frame=1;frame<=100;frame++){
  if(frame===13)vm.runInContext('pressButton(el,false)',context);
  vm.runInContext('now+=1000/60;tickSprings(now)',context);
  const row=vm.runInContext(`(()=>{const s=buttonSprings.get(el);return {values:{...s.values},velocity:{...s.velocity},reflection:{...s.reflection},phase:s.phase,active:s.active};})()`,context);
  frames.push(JSON.parse(JSON.stringify(row)));
 }
 cases.push({layer,pressFrames:12,dt:1/60,point:[.67,.32],frames});
}
const report={referenceSHA256:crypto.createHash('sha256').update(html).digest('hex'),method:'Executed makeSpring/stepReflection/runSpring/tickSprings/buttonSpring/pressButton extracted from original HTML in Node; deterministic DOM geometry fixture.',swiftExecution:'Not executed: Swift compiler / Apple SDK unavailable in this environment.',cases};
const output=new URL('../Tests/PrismGlassTests/Fixtures/html_jelly.json',import.meta.url);
fs.writeFileSync(output,JSON.stringify(report,null,2)+'\n');
console.log(JSON.stringify({referenceSHA256:report.referenceSHA256,cases:cases.length,frames:cases.reduce((n,c)=>n+c.frames.length,0),output:output.pathname,swiftExecuted:false}));
