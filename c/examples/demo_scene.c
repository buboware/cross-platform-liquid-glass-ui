#include "demo_scene.h"
#include <string.h>
static pg_id add(pg_scene *s,pg_kind kind,pg_id parent,pg_rect rect,const char *label,float value,uint32_t flags){
    pg_control_desc d={0};d.kind=kind;d.parent=parent;d.rect=rect;d.label=label;d.value=value;d.maximum=1;d.step=.01f;d.flags=flags;
    return pg_control_create(s,&d);
}
int demo_build_scene(pg_scene *s,demo_controls *c){
    memset(c,0,sizeof(*c));pg_scene_resize(s,1024,720);pg_scene_set_appearance(s,1,0,PG_BALANCED);
    add(s,PG_BUTTON,0,(pg_rect){34,27,48,44},"←",0,0);add(s,PG_BUTTON,0,(pg_rect){90,27,48,44},"→",0,0);
    pg_id address=add(s,PG_FIELD,0,(pg_rect){158,27,615,44},"sg://review/sign-evidence",0,0);pg_control_set_text(s,address,"sg://review/sign-evidence");
    c->quality=add(s,PG_SEGMENTED,0,(pg_rect){790,27,200,44},"简洁|标准|细致",1,0);
    c->panel=add(s,PG_PANEL,0,(pg_rect){335,124,655,546},"现场证据",0,0);
    c->view=add(s,PG_BUTTON,c->panel,(pg_rect){28,66,599,52},"查看原图",0,0);
    c->next=add(s,PG_BUTTON,c->panel,(pg_rect){28,136,288,52},"下一处差异",0,0);
    c->export_csv=add(s,PG_BUTTON,c->panel,(pg_rect){332,136,295,52},"导出 CSV…",0,0);
    c->review=add(s,PG_BUTTON,c->panel,(pg_rect){28,206,599,52},"盲审影像",0,0);
    c->evidence=add(s,PG_BUTTON,c->panel,(pg_rect){28,276,599,52},"3D 现场证据",0,0);
    c->toggle=add(s,PG_TOGGLE,c->panel,(pg_rect){30,346,250,42},"自动匹配",1,PG_CHECKED);
    c->slider=add(s,PG_SLIDER,c->panel,(pg_rect){290,346,331,42},"强度",.64f,0);
    c->field=add(s,PG_FIELD,c->panel,(pg_rect){28,420,599,48},"评审备注…",0,0);
    c->progress=add(s,PG_PROGRESS,c->panel,(pg_rect){31,494,550,16},"",.42f,0);
    c->spinner=add(s,PG_SPINNER,c->panel,(pg_rect){587,486,32,32},"",0,0);
    add(s,PG_CHECKBOX,0,(pg_rect){40,266,250,40},"启用玻璃",1,PG_CHECKED);
    add(s,PG_RADIO,0,(pg_rect){40,322,120,40},"照片",1,PG_CHECKED);
    add(s,PG_RADIO,0,(pg_rect){170,322,120,40},"地图",0,0);
    return c->panel&&c->field;
}
