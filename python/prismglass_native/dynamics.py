"""Generated motion contract: exact under/critical/overdamped step; no Qt dependency."""
import math
STIFFNESS=300.0
DAMPING=26.0
MAX_ELAPSED=.06
POSITION_EPS=.001
VELOCITY_EPS=.01

def spring_step(value,velocity,target,elapsed,stiffness=STIFFNESS,damping=DAMPING):
    if not all(math.isfinite(x) for x in (value,velocity,target,elapsed,stiffness,damping)) or stiffness<=0 or damping<0:
        raise ValueError("Invalid spring inputs")
    t=max(0.,min(MAX_ELAPSED,elapsed)); x=value-target; a=damping*.5; d=stiffness-a*a
    if d>1e-9:
        w=math.sqrt(d); c=math.cos(w*t); q=math.sin(w*t)/w; e=math.exp(-a*t)
        y=e*(x*c+(velocity+a*x)*q); v=e*(velocity*c-(a*velocity+stiffness*x)*q)
    elif d< -1e-9:
        w=math.sqrt(-d); r1=-stiffness/(a+w); r2=-a-w; b=(velocity-r1*x)/(r2-r1); k=x-b
        e1=math.exp(r1*t); e2=math.exp(r2*t); y=k*e1+b*e2; v=r1*k*e1+r2*b*e2
    else:
        e=math.exp(-a*t); q=velocity+a*x; y=e*(x+q*t); v=e*(velocity-a*q*t)
    if abs(y)<POSITION_EPS and abs(v)<VELOCITY_EPS: return target,0.,False
    return target+y,v,True

# The original web loader is one deforming solid, not a rotating image.
CYCLE=1.9
TAP_FLOOR=.16

def progress_step(value,velocity,target,elapsed):
    """Critically damped progress with bounded incoming slope; never overshoots."""
    delta=target-value
    velocity=math.copysign(min(max(0.,velocity*math.copysign(1.,delta)),14*abs(delta)),delta) if delta else 0.
    return spring_step(value,velocity,target,elapsed,196.,28.)

def wrap_phase(seconds, period):
    """Bound phase before scaling, including negative or invalid clocks."""
    if not math.isfinite(seconds) or not math.isfinite(period) or period<=0: return 0.
    r=math.fmod(seconds,period)
    return r+period if r<0 else (0. if r==0 else r)

def spinner_state(seconds,reduced=False):
    if reduced: return -1.12,3.8,1.,0.
    p=wrap_phase(wrap_phase(seconds,CYCLE)*math.tau/CYCLE+math.pi*.19,math.tau)
    sweep=2.86+1.96*math.sin(p)
    return p-sweep*.5,sweep,max(.90,min(1.07,(2.86/sweep)**.10)),math.cos(p)

def progress_state(value,seconds,velocity=0.,reduced=False):
    if value>=0: return 0.,max(0.,min(1.,value)),0. if reduced else velocity,wrap_phase(seconds,1.1)/1.1
    t=.5 if reduced else wrap_phase(wrap_phase(seconds,CYCLE)/CYCLE+.16,1)
    length=.14+.28*math.sin(math.pi*t)**2
    centre=-.08+1.16*t
    return centre-length*.5,centre+length*.5,0. if reduced else (1.16+.14*math.pi*math.sin(math.tau*t))/CYCLE,t
