#include "prismglass.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <float.h>

typedef struct { unsigned activate, blur, focus, invalidations; int editable; } Counts;
static void action(void *u,pg_id id,pg_action a){(void)id;Counts *c=u;if(a==PG_ACTIVATED)c->activate++;if(a==PG_BLURRED)c->blur++;}
static void focus(void *u,pg_id id,pg_rect r,int editable){(void)id;(void)r;Counts *c=u;c->focus++;c->editable=editable;}
static void invalidate(void *u,pg_rect r){(void)r;((Counts*)u)->invalidations++;}
static pg_id add(pg_scene *s,pg_kind k,pg_id parent,pg_rect r,float lo,float hi,float step,unsigned flags){pg_control_desc d={0};d.kind=k;d.parent=parent;d.rect=r;d.minimum=lo;d.maximum=hi;d.step=step;d.value=lo;d.flags=flags;d.label="One|Two|Three";return pg_control_create(s,&d);}
static int ev(pg_scene *s,pg_event_kind k,float x,float y,int key){pg_event e={0};e.kind=k;e.x=x;e.y=y;e.key=key;e.button=1;return pg_scene_event(s,&e);}
static pg_content get(pg_scene*s,pg_id id){pg_content c;assert(pg_control_get(s,id,&c));return c;}
static double motion(pg_scene*s,pg_id id,int which){double a,b,c;assert(pg_control_get_motion(s,id,&a,&b,&c));return which==0?a:which==1?b:c;}
static unsigned errors=0,checks=0;
#define CHECK(cond) do{checks++;if(!(cond)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#cond);errors++;}}while(0)
int main(void){
 Counts c={0};pg_host h={PG_ABI_VERSION,&c,invalidate,action,focus};pg_scene*s=pg_scene_create(&h);assert(s);pg_scene_resize(s,500,400);
 pg_id panel=add(s,PG_PANEL,0,(pg_rect){20,20,420,330},0,1,1,0);
 pg_id button=add(s,PG_BUTTON,panel,(pg_rect){10,10,100,40},0,1,1,0);
 pg_id slider=add(s,PG_SLIDER,panel,(pg_rect){10,65,230,40},0,1,.3f,0);
 pg_id field=add(s,PG_FIELD,panel,(pg_rect){10,120,180,40},0,1,1,0);
 pg_id spinner=add(s,PG_SPINNER,panel,(pg_rect){10,180,42,42},0,1,1,PG_PAUSED);
 assert(panel&&button&&slider&&field&&spinner);
 // A layout/scroll change must clear focus and capture, including hidden ancestors.
 ev(s,PG_POINTER_DOWN,50,45,0);pg_scene_update(s,.04);CHECK(pg_scene_focus(s)==button);unsigned bl=c.blur;
 pg_control_set_rect(s,panel,(pg_rect){600,20,420,330});CHECK(pg_scene_focus(s)==0);CHECK(c.blur==bl+1);CHECK(motion(s,button,1)==0);CHECK(!get(s,button).pressed);
 pg_control_set_rect(s,panel,(pg_rect){20,20,420,330});unsigned a=c.activate;ev(s,PG_POINTER_UP,50,45,0);CHECK(c.activate==a);
 assert(pg_scene_set_focus(s,field));pg_scene_resize(s,10,10);CHECK(pg_scene_focus(s)==0);pg_scene_resize(s,500,400);
 // Only the key that started a keyboard activation can release it.
 assert(pg_scene_set_focus(s,button));a=c.activate;ev(s,PG_KEY_DOWN,0,0,PG_KEY_SPACE);ev(s,PG_KEY_UP,0,0,PG_KEY_ENTER);CHECK(c.activate==a);ev(s,PG_KEY_UP,0,0,PG_KEY_SPACE);CHECK(c.activate==a+1);
 // Pointer and keyboard must not double-activate one shared capture.
 a=c.activate;ev(s,PG_KEY_DOWN,0,0,PG_KEY_SPACE);ev(s,PG_POINTER_DOWN,50,45,0);ev(s,PG_KEY_UP,0,0,PG_KEY_SPACE);ev(s,PG_POINTER_UP,50,45,0);CHECK(c.activate==a+1);
 // A canceled gesture is not a successful tap and must not inject a new impulse.
 for(int i=0;i<120;i++)pg_scene_update(s,1./60);ev(s,PG_POINTER_DOWN,50,45,0);ev(s,PG_POINTER_CANCEL,0,0,0);CHECK(motion(s,button,1)==0);CHECK(!get(s,button).pressed);
 // Endpoint must be reachable even if step does not divide range.
 ev(s,PG_POINTER_DOWN,43,100,0);ev(s,PG_POINTER_UP,247,100,0);CHECK(get(s,slider).value==1.f);CHECK(motion(s,slider,0)==1.);
 // The optical selector follows a drag while the committed model stays put.
 pg_id segments=add(s,PG_SEGMENTED,panel,(pg_rect){100,230,240,40},0,2,1,0);assert(segments);
 a=c.activate;ev(s,PG_POINTER_DOWN,160,260,0);ev(s,PG_POINTER_MOVE,240,260,0);pg_scene_update(s,.04);
 CHECK(get(s,segments).value==0);CHECK(motion(s,segments,0)>0);CHECK(c.activate==a);
 ev(s,PG_POINTER_CANCEL,0,0,0);CHECK(get(s,segments).value==0);CHECK(motion(s,segments,0)==0);
 ev(s,PG_POINTER_DOWN,160,260,0);ev(s,PG_POINTER_MOVE,163,273,0);ev(s,PG_POINTER_UP,240,273,0);
 CHECK(get(s,segments).value==0);CHECK(c.activate==a);
 ev(s,PG_POINTER_DOWN,160,260,0);ev(s,PG_POINTER_MOVE,320,260,0);ev(s,PG_POINTER_UP,410,260,0);
 CHECK(get(s,segments).value==2);CHECK(c.activate==a+1);
 pg_scene_set_reduced_motion(s,1);
 ev(s,PG_POINTER_DOWN,320,260,0);ev(s,PG_POINTER_MOVE,240,260,0);
 CHECK(get(s,segments).value==2);CHECK(motion(s,segments,0)==1);
 ev(s,PG_FOCUS_LOST,0,0,0);CHECK(motion(s,segments,0)==2);
 pg_scene_set_reduced_motion(s,0);
 pg_id tiny=add(s,PG_SLIDER,panel,(pg_rect){250,65,130,40},0,1e-8f,1e-9f,0);assert(tiny);pg_control_set_value(s,tiny,1e-8f);CHECK(motion(s,tiny,0)==1.);
 // Extreme finite inputs may not create infinite range or normalized NaN.
 pg_id huge=add(s,PG_SLIDER,panel,(pg_rect){250,120,130,40},-FLT_MAX,FLT_MAX,1,0);assert(huge);pg_control_set_value(s,huge,FLT_MAX);CHECK(motion(s,huge,0)==1.);
 // Read-only toggle on a focused field must update the host IME mode.
 assert(pg_scene_set_focus(s,field));CHECK(c.editable==1);pg_control_set_flags(s,field,PG_READ_ONLY);CHECK(c.editable==0);pg_control_set_flags(s,field,0);CHECK(c.editable==1);
 // Repeated no-op flags should not trigger host repaint.
 unsigned n=c.invalidations;pg_control_set_flags(s,field,0);CHECK(c.invalidations==n);
 // Long-running loader phase remains bounded and pausing holds the same phase.
 pg_control_set_flags(s,spinner,0);for(int i=0;i<120000;i++)pg_scene_update(s,1./60);double ph=motion(s,spinner,2);CHECK(ph>=0&&ph<1.9);pg_control_set_flags(s,spinner,PG_PAUSED);for(int i=0;i<120;i++)pg_scene_update(s,1./60);CHECK(motion(s,spinner,2)==ph);
 // Negative/NaN event and invalid ranges are rejected rather than mutating state.
 CHECK(!pg_control_set_value(s,tiny,NAN));CHECK(!pg_scene_update(s,NAN));CHECK(!ev(s,PG_POINTER_DOWN,NAN,20,0));CHECK(!ev(s,(pg_event_kind)-1,50,45,0));
 pg_scene_destroy(s);printf("{\"checks\":%u,\"failures\":%u,\"long_running_ticks\":120000}\n",checks,errors);return errors?1:0;
}
