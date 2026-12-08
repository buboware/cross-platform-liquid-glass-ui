#include "sg_host_adapter.h"
#include <stdlib.h>
#include <string.h>

struct sg_glass_layer {sg_glass_services services;pg_scene *scene;pg_gl *renderer;int busy;};
static void invalidate(void *user,pg_rect rect){(void)rect;sg_glass_layer *l=user;if(l->services.schedule_redraw){l->busy++;l->services.schedule_redraw(l->services.user);l->busy--;}}
static void action(void *user,pg_id id,pg_action event){sg_glass_layer *l=user;if(l->services.control_action){l->busy++;l->services.control_action(l->services.user,id,event);l->busy--;}}
static void focus(void *user,pg_id id,pg_rect rect,int editable){sg_glass_layer *l=user;if(l->services.text_input_focus){l->busy++;l->services.text_input_focus(l->services.user,id,rect,editable);l->busy--;}}
static void content(void *user,const pg_content *c){sg_glass_layer *l=user;if(l->services.draw_native_content){l->busy++;l->services.draw_native_content(l->services.user,c);l->busy--;}}
sg_glass_layer *sg_glass_create(const sg_glass_services *services,char *error,size_t capacity){
    if(!services||!services->get_gl_proc)return NULL;sg_glass_layer *l=calloc(1,sizeof(*l));if(!l)return NULL;l->services=*services;
    pg_host host={PG_ABI_VERSION,l,invalidate,action,focus};l->scene=pg_scene_create(&host);
    if(l->scene)l->renderer=pg_gl_create(services->get_gl_proc,services->user,error,capacity);
    if(!l->scene||!l->renderer){sg_glass_destroy(l);return NULL;}return l;
}
void sg_glass_destroy(sg_glass_layer *l){if(!l||l->busy)return;if(l->renderer)pg_gl_destroy(l->renderer);if(l->scene)pg_scene_destroy(l->scene);free(l);}
pg_scene *sg_glass_controls(sg_glass_layer *l){return l?l->scene:NULL;}
void sg_glass_resize(sg_glass_layer *l,float w,float h){if(l&&!l->busy)pg_scene_resize(l->scene,w,h);}
int sg_glass_set_backdrop(sg_glass_layer *l,uint32_t texture,int w,int h,int bottom_left,uint64_t revision){
    if(!l||l->busy)return 0;int ok=pg_gl_use_background_texture(l->renderer,texture,w,h,bottom_left,revision);
    if(ok)invalidate(l,(pg_rect){0});return ok;
}
int sg_glass_dispatch(sg_glass_layer *l,const pg_event *event){if(!l||l->busy)return 0;l->busy++;int result=pg_scene_event(l->scene,event);l->busy--;return result;}
int sg_glass_present(sg_glass_layer *l,double elapsed,uint32_t target,int w,int h,int *animate){
    if(!l||l->busy)return 0;l->busy++;int active=pg_scene_update(l->scene,elapsed);if(animate)*animate=active;
    if(!pg_gl_render(l->renderer,l->scene,target,w,h,1)){l->busy--;return 0;}
    if(l->services.draw_native_content)pg_scene_visit_content(l->scene,l,content);
    l->busy--;return 1;
}
void sg_glass_stats(sg_glass_layer *l,pg_gl_stats *out){if(l)pg_gl_get_stats(l->renderer,out);}
