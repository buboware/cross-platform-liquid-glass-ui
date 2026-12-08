#include "prismglass.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

typedef struct { int activated,changed,focused,invalidations; } counts;
static void invalidate(void *u,pg_rect r){(void)r;((counts *)u)->invalidations++;}
static void action(void *u,pg_id id,pg_action a){(void)id;counts *c=u;if(a==PG_ACTIVATED)c->activated++;if(a==PG_CHANGED)c->changed++;if(a==PG_FOCUSED)c->focused++;}
static pg_id create(pg_scene *s,pg_kind kind,pg_id parent,pg_rect rect,const char *label){
    pg_control_desc d={0};d.kind=kind;d.parent=parent;d.rect=rect;d.label=label;d.maximum=100;d.step=1;return pg_control_create(s,&d);
}
static void event(pg_scene *s,pg_event_kind kind,float x,float y,int key,uint32_t modifiers,const char *text){
    pg_event e={0};e.kind=kind;e.x=x;e.y=y;e.key=key;e.button=1;e.modifiers=modifiers;e.text=text;pg_scene_event(s,&e);
}
static void click(pg_scene *s,float x,float y){event(s,PG_POINTER_DOWN,x,y,0,0,NULL);event(s,PG_POINTER_UP,x,y,0,0,NULL);}
static pg_content get(pg_scene *s,pg_id id){pg_content c;assert(pg_control_get(s,id,&c));return c;}

int main(void){
    counts c={0};pg_host host={PG_ABI_VERSION,&c,invalidate,action,NULL};pg_scene *s=pg_scene_create(&host);assert(s);
    pg_scene_resize(s,800,600);pg_id panel=create(s,PG_PANEL,0,(pg_rect){20,20,400,500},"Panel");assert(panel);
    pg_id button=create(s,PG_BUTTON,panel,(pg_rect){20,20,200,44},"Action");assert(button);
    for(int i=0;i<10000;i++)click(s,100,60);assert(c.activated==10000);
    event(s,PG_POINTER_DOWN,100,60,0,0,NULL);event(s,PG_POINTER_MOVE,700,50,0,0,NULL);event(s,PG_POINTER_UP,700,50,0,0,NULL);assert(c.activated==10000);
    pg_control_set_flags(s,button,PG_DISABLED);click(s,100,60);assert(c.activated==10000);
    pg_control_set_flags(s,button,0);assert(pg_scene_set_focus(s,button));event(s,PG_KEY_DOWN,0,0,PG_KEY_SPACE,0,NULL);event(s,PG_KEY_UP,0,0,PG_KEY_SPACE,0,NULL);assert(c.activated==10001);
    pg_id toggle=create(s,PG_TOGGLE,panel,(pg_rect){20,85,220,40},"Switch");click(s,70,120);assert(get(s,toggle).flags&PG_CHECKED);
    event(s,PG_KEY_DOWN,0,0,PG_KEY_SPACE,0,NULL);event(s,PG_KEY_UP,0,0,PG_KEY_SPACE,0,NULL);assert(!(get(s,toggle).flags&PG_CHECKED));
    pg_id a=create(s,PG_RADIO,panel,(pg_rect){20,140,100,40},"One"),b=create(s,PG_RADIO,panel,(pg_rect){130,140,100,40},"Two");
    click(s,55,180);assert(get(s,a).flags&PG_CHECKED);click(s,165,180);assert(!(get(s,a).flags&PG_CHECKED));assert(get(s,b).flags&PG_CHECKED);
    assert(pg_control_set_flags(s,a,PG_CHECKED));assert(get(s,a).flags&PG_CHECKED);assert(!(get(s,b).flags&PG_CHECKED));
    {pg_control_desc radio={0};radio.kind=PG_RADIO;radio.parent=panel;radio.rect=(pg_rect){240,140,100,40};radio.label="Three";radio.flags=PG_CHECKED;
     pg_id third=pg_control_create(s,&radio);assert(third);assert(get(s,third).flags&PG_CHECKED);assert(!(get(s,a).flags&PG_CHECKED));assert(pg_control_remove(s,third));}
    pg_id slider=create(s,PG_SLIDER,panel,(pg_rect){20,200,300,44},"Slider");
    event(s,PG_POINTER_DOWN,70,240,0,0,NULL);event(s,PG_POINTER_MOVE,700,240,0,0,NULL);event(s,PG_POINTER_UP,700,240,0,0,NULL);assert(get(s,slider).value==100);
    event(s,PG_KEY_DOWN,0,0,PG_KEY_LEFT,0,NULL);assert(get(s,slider).value==99);event(s,PG_KEY_DOWN,0,0,PG_KEY_HOME,0,NULL);assert(get(s,slider).value==0);
    pg_id field=create(s,PG_FIELD,panel,(pg_rect){20,260,300,44},"Text");assert(pg_scene_set_focus(s,field));
    event(s,PG_TEXT_COMMIT,0,0,0,0,"路标😀é");assert(!strcmp(get(s,field).text,"路标😀é"));
    event(s,PG_KEY_DOWN,0,0,PG_KEY_BACKSPACE,0,NULL);assert(!strcmp(get(s,field).text,"路标😀"));
    event(s,PG_KEY_DOWN,0,0,PG_KEY_LEFT,PG_MOD_SHIFT,NULL);event(s,PG_TEXT_COMMIT,0,0,0,0,"限速50");assert(!strcmp(get(s,field).text,"路标限速50"));
    event(s,PG_KEY_DOWN,0,0,'a',PG_MOD_CONTROL,NULL);event(s,PG_TEXT_COMMIT,0,0,0,0,"✓");assert(!strcmp(get(s,field).text,"✓"));
    assert(!pg_control_set_text(s,field,"\xF0\x80\x80\x80"));assert(!strcmp(get(s,field).text,"✓"));
    pg_control_set_flags(s,field,PG_READ_ONLY);event(s,PG_TEXT_COMMIT,0,0,0,0,"x");assert(!strcmp(get(s,field).text,"✓"));pg_control_set_flags(s,field,0);
    assert(pg_scene_set_focus(s,button));event(s,PG_KEY_DOWN,0,0,PG_KEY_TAB,0,NULL);assert(pg_scene_focus(s)==toggle);event(s,PG_KEY_DOWN,0,0,PG_KEY_TAB,PG_MOD_SHIFT,NULL);assert(pg_scene_focus(s)==button);
    event(s,PG_KEY_DOWN,0,0,PG_KEY_SPACE,0,NULL);event(s,PG_KEY_DOWN,0,0,PG_KEY_TAB,0,NULL);assert(pg_scene_focus(s)==toggle);
    event(s,PG_KEY_UP,0,0,PG_KEY_SPACE,0,NULL);assert(!get(s,button).pressed);assert(!(get(s,toggle).flags&PG_CHECKED));
    event(s,PG_KEY_DOWN,0,0,PG_KEY_SPACE,0,NULL);event(s,PG_KEY_UP,0,0,PG_KEY_SPACE,0,NULL);assert(get(s,toggle).flags&PG_CHECKED);
    assert(pg_control_set_volume(s,button,1.3f));assert(!pg_control_set_volume(s,button,NAN));assert(!pg_control_set_volume(s,button,2.0f));
    pg_control_set_flags(s,panel,PG_DISABLED);assert(pg_scene_focus(s)==0);int previous=c.activated;click(s,100,60);assert(c.activated==previous);pg_control_set_flags(s,panel,0);
    pg_scene_set_reduced_motion(s,1);click(s,100,60);assert(!pg_scene_update(s,1.0/60));pg_scene_set_reduced_motion(s,0);
    click(s,100,60);for(int i=0;i<400;i++)pg_scene_update(s,1.0/120);assert(!pg_scene_update(s,1.0/120));
    assert(pg_scene_set_focus(s,field));assert(pg_control_remove(s,panel));assert(!pg_control_get(s,button,&(pg_content){0}));assert(pg_scene_focus(s)==0);
    pg_id recycled=create(s,PG_BUTTON,0,(pg_rect){0,0,50,30},"Reused");assert(recycled!=panel);assert(!pg_control_set_value(s,panel,1));
    pg_control_desc bad={0};bad.kind=PG_BUTTON;bad.parent=button;bad.rect=(pg_rect){0,0,5,5};assert(!pg_control_create(s,&bad));
    bad.parent=0;bad.rect.w=NAN;assert(!pg_control_create(s,&bad));
    pg_scene_destroy(s);
    printf("{\"suite\":\"native_c_controls\",\"status\":\"passed\",\"click_stress\":10000,\"cases\":21,\"callbacks\":%d}\n",c.activated);return 0;
}
