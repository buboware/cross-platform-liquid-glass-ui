/* Shared Prism motion contract. Exact analytical spring, no frame-rate integration drift. */
#ifndef PG_DYNAMICS_H
#define PG_DYNAMICS_H
#include <math.h>
#define PG_SPRING_STIFFNESS 300.0
#define PG_SPRING_DAMPING 26.0
#define PG_MAX_ELAPSED .06
#define PG_POSITION_EPS .001
#define PG_VELOCITY_EPS .01
static inline int pg_spring_step(double *value,double *velocity,double target,double elapsed,double stiffness,double damping){
    double t=fmax(0.,fmin(PG_MAX_ELAPSED,elapsed)),x=*value-target,a=damping*.5,d=stiffness-a*a,y,v;
    if(d>1e-9){double w=sqrt(d),c=cos(w*t),q=sin(w*t)/w,e=exp(-a*t);y=e*(x*c+(*velocity+a*x)*q);v=e*(*velocity*c-(a*(*velocity)+stiffness*x)*q);}
    else if(d< -1e-9){double w=sqrt(-d),r1=-stiffness/(a+w),r2=-a-w,b=(*velocity-r1*x)/(r2-r1),k=x-b,e1=exp(r1*t),e2=exp(r2*t);y=k*e1+b*e2;v=r1*k*e1+r2*b*e2;}
    else{double e=exp(-a*t),q=*velocity+a*x;y=e*(x+q*t);v=e*(*velocity-a*q*t);}
    if(fabs(y)<PG_POSITION_EPS&&fabs(v)<PG_VELOCITY_EPS){*value=target;*velocity=0;return 0;}
    *value=target+y;*velocity=v;return 1;
}
#define PG_TAP_FLOOR .16
#define PG_CYCLE 1.9
#define PG_PI 3.14159265358979323846
static inline double pg_clamp(double x,double lo,double hi){return fmax(lo,fmin(hi,x));}
static inline double pg_wrap(double x,double period){
    if(!isfinite(x)||!isfinite(period)||period<=0)return 0;
    double r=fmod(x,period);return r<0?r+period:r==0?0:r;
}
static inline int pg_progress_step(double *p,double *v,double target,double elapsed){
    double d=target-*p,sign=d<0?-1:1;*v=sign*pg_clamp(*v*sign,0,14*fabs(d));
    return pg_spring_step(p,v,target,elapsed,196,28);
}
static inline void pg_spinner_state(double seconds,int reduced,double *tail,double *sweep,double *thickness,double *flow){
    if(reduced){*tail=-1.12;*sweep=3.8;*thickness=1;*flow=0;return;}
    double p=pg_wrap(pg_wrap(seconds,PG_CYCLE)*2*PG_PI/PG_CYCLE+PG_PI*.19,2*PG_PI);*sweep=2.86+1.96*sin(p);
    *tail=p-*sweep*.5;*thickness=pg_clamp(pow(2.86/ *sweep,.10),.90,1.07);*flow=cos(p);
}
static inline void pg_progress_state(double value,double seconds,double velocity,int reduced,double *begin,double *end,double *speed,double *phase){
    if(value>=0){*begin=0;*end=pg_clamp(value,0,1);*speed=reduced?0:velocity;*phase=pg_wrap(seconds,1.1)/1.1;return;}
    double t=reduced?.5:pg_wrap(pg_wrap(seconds,PG_CYCLE)/PG_CYCLE+.16,1),len=.14+.28*pow(sin(PG_PI*t),2),centre=-.08+1.16*t;
    *begin=centre-len*.5;*end=centre+len*.5;*speed=reduced?0:(1.16+.14*PG_PI*sin(2*PG_PI*t))/PG_CYCLE;*phase=t;
}
#endif
