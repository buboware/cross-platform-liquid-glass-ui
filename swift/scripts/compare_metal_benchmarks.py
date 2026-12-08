"""Compare two real Apple benchmark runs; does not synthesize missing GPU timings.
Optional PNG comparison needs Pillow. Missing pixel comparison is reported explicitly.
"""
from pathlib import Path
import argparse,json
p=argparse.ArgumentParser()
p.add_argument('baseline',type=Path);p.add_argument('candidate',type=Path);p.add_argument('output',type=Path)
a=p.parse_args()
base=json.loads((a.baseline/'metal-performance.json').read_text())
new=json.loads((a.candidate/'metal-performance.json').read_text())
for key in ('device','logicalSize','drawableSize','quality'):
    if base[key]!=new[key]:raise SystemExit(f'Incomparable {key}: {base[key]!r} vs {new[key]!r}')
try:
    from PIL import Image
except ImportError:
    Image=None
if len(base['cases'])!=len(new['cases']):raise SystemExit('Different scenario counts cannot be compared.')
rows=[]
for b,n in zip(base['cases'],new['cases']):
    assert b['scenario']==n['scenario'] and b['frames']==n['frames'] and b['warmupFrames']==n['warmupFrames']
    row={'scenario':b['scenario'],'timings':{}}
    for metric in ('cpuSubmitMilliseconds','blockingCompletedFrameMilliseconds'):
        old=b[metric]['median'];value=n[metric]['median']
        row['timings'][metric]={'baselineMedian':old,'candidateMedian':value,'ratioBaselineOverCandidate':old/value if value else None}
    if Image:
        x=Image.open(a.baseline/(b['scenario']+'.png')).convert('RGBA');y=Image.open(a.candidate/(b['scenario']+'.png')).convert('RGBA')
        assert x.size==y.size
        delta=[abs(i-j) for i,j in zip(x.tobytes(),y.tobytes())]
        row['pixels']={'executed':True,'maxRGBA8Difference':max(delta,default=0),'meanRGBA8Difference':sum(delta)/len(delta),'withinOneStep':max(delta,default=0)<=1}
    else:row['pixels']={'executed':False,'reason':'Install Pillow and run this comparison again.'}
    rows.append(row)
report={'executed':True,'device':new['device'],'scope':'Sequential real Apple release builds; repeat with reversed order for thermally sensitive targets. This is not a cross-platform FPS guarantee.','cases':rows,'baselineReport':str(a.baseline/'metal-performance.json'),'candidateReport':str(a.candidate/'metal-performance.json')}
a.output.write_text(json.dumps(report,indent=2)+'\n');print(json.dumps(report,indent=2))
if any(row.get('pixels',{}).get('withinOneStep') is False for row in rows):raise SystemExit('Optical comparison exceeded 1/255: investigate before accepting speed results.')
