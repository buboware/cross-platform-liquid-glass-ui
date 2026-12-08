#include <SDL.h>
#include "prismglass.h"
#include "demo_font.h"
#include "demo_scene.h"
#include "pg_gl_api.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    SDL_Window *window;
    pg_scene *scene;
    pg_gl *renderer;
    demo_font *font;
    demo_controls controls;
    pg_id pending_action;
    int repaint,quality_changed,activated,changed;
    char status[128];
} app;
static pg_gl_function load_gl(void *user,const char *name){
    (void)user;void *p=SDL_GL_GetProcAddress(name);pg_gl_function result=NULL;memcpy(&result,&p,sizeof(result));return result;
}
static void invalidate(void *user,pg_rect damage){(void)damage;((app *)user)->repaint=1;}
static void action(void *user,pg_id id,pg_action what){
    app *a=user;
    if(what==PG_ACTIVATED){a->pending_action=id;a->activated++;}
    if(what==PG_CHANGED){a->changed++;if(id==a->controls.quality)a->quality_changed=1;}
}
static void focus(void *user,pg_id id,pg_rect rect,int editable){
    (void)id;app *a=user;if(editable){SDL_Rect r={(int)rect.x,(int)rect.y,(int)rect.w,(int)rect.h};SDL_SetTextInputRect(&r);SDL_StartTextInput();}
    else SDL_StopTextInput();a->repaint=1;
}
static int load_background(app *a,const char *path){
    SDL_Surface *source=SDL_LoadBMP(path);if(!source){fprintf(stderr,"Background: %s\n",SDL_GetError());return 0;}
    SDL_Surface *rgba=SDL_ConvertSurfaceFormat(source,SDL_PIXELFORMAT_RGBA32,0);SDL_FreeSurface(source);if(!rgba)return 0;
    unsigned char *packed=malloc((size_t)rgba->w*rgba->h*4);if(!packed){SDL_FreeSurface(rgba);return 0;}
    for(int y=0;y<rgba->h;y++)memcpy(packed+(size_t)y*rgba->w*4,(unsigned char *)rgba->pixels+(size_t)y*rgba->pitch,(size_t)rgba->w*4);
    int result=pg_gl_upload_background(a->renderer,packed,rgba->w,rgba->h,1);free(packed);SDL_FreeSurface(rgba);return result;
}
static int screenshot(const char *path,int w,int h){
    void (PG_GL_CALL *read_pixels)(GLint,GLint,GLsizei,GLsizei,GLenum,GLenum,void *)=NULL;
    pg_gl_function fn=load_gl(NULL,"glReadPixels");memcpy(&read_pixels,&fn,sizeof(fn));
    unsigned char *pixels=malloc((size_t)w*h*4),*row=malloc((size_t)w*4);if(!pixels||!row){free(pixels);free(row);return 0;}
    read_pixels(0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,pixels);
    for(int y=0;y<h/2;y++){unsigned char *a=pixels+(size_t)y*w*4,*b=pixels+(size_t)(h-y-1)*w*4;memcpy(row,a,(size_t)w*4);memcpy(a,b,(size_t)w*4);memcpy(b,row,(size_t)w*4);}free(row);
    SDL_Surface *surface=SDL_CreateRGBSurfaceWithFormatFrom(pixels,w,h,32,w*4,SDL_PIXELFORMAT_RGBA32);int ok=surface&&SDL_SaveBMP(surface,path)==0;
    SDL_FreeSurface(surface);free(pixels);return ok;
}
static int key(SDL_Keycode k){
    switch(k){case SDLK_TAB:return PG_KEY_TAB;case SDLK_RETURN:case SDLK_KP_ENTER:return PG_KEY_ENTER;case SDLK_ESCAPE:return PG_KEY_ESCAPE;case SDLK_SPACE:return PG_KEY_SPACE;
        case SDLK_BACKSPACE:return PG_KEY_BACKSPACE;case SDLK_DELETE:return PG_KEY_DELETE;case SDLK_LEFT:return PG_KEY_LEFT;case SDLK_RIGHT:return PG_KEY_RIGHT;
        case SDLK_UP:return PG_KEY_UP_ARROW;case SDLK_DOWN:return PG_KEY_DOWN_ARROW;case SDLK_HOME:return PG_KEY_HOME;case SDLK_END:return PG_KEY_END;default:return k>=0&&k<128?(int)k:0;}
}
static uint32_t mods(SDL_Keymod m){uint32_t result=0;if(m&KMOD_SHIFT)result|=PG_MOD_SHIFT;if(m&KMOD_CTRL)result|=PG_MOD_CONTROL;if(m&KMOD_ALT)result|=PG_MOD_ALT;if(m&KMOD_GUI)result|=PG_MOD_META;return result;}
static int clipboard(app *a,SDL_Keycode k,SDL_Keymod m){
    if(!(m&(KMOD_CTRL|KMOD_GUI)))return 0;pg_content c;if(!pg_control_get(a->scene,pg_scene_focus(a->scene),&c)||c.kind!=PG_FIELD)return 0;
    if(k==SDLK_v){char *text=SDL_GetClipboardText();if(text){pg_control_replace_selection(a->scene,c.id,text);SDL_free(text);}return 1;}
    if((k==SDLK_c||k==SDLK_x)&&!(c.flags&PG_PASSWORD)){
        size_t start=c.anchor<c.caret?c.anchor:c.caret,end=c.anchor>c.caret?c.anchor:c.caret;
        char *text=malloc(end-start+1);if(!text)return 1;memcpy(text,c.text+start,end-start);text[end-start]=0;SDL_SetClipboardText(text);free(text);
        if(k==SDLK_x)pg_control_replace_selection(a->scene,c.id,"");return 1;
    }return 0;
}
static void dispatch(app *a,const SDL_Event *event){
    pg_event e={0};
    switch(event->type){
        case SDL_MOUSEBUTTONDOWN:case SDL_MOUSEBUTTONUP:e.kind=event->type==SDL_MOUSEBUTTONDOWN?PG_POINTER_DOWN:PG_POINTER_UP;e.x=event->button.x;e.y=event->button.y;e.button=event->button.button==SDL_BUTTON_LEFT?1:0;
            pg_scene_event(a->scene,&e);SDL_CaptureMouse(event->type==SDL_MOUSEBUTTONDOWN?SDL_TRUE:SDL_FALSE);break;
        case SDL_MOUSEMOTION:e.kind=PG_POINTER_MOVE;e.x=event->motion.x;e.y=event->motion.y;pg_scene_event(a->scene,&e);break;
        case SDL_KEYDOWN:case SDL_KEYUP:
            if(event->type==SDL_KEYDOWN&&clipboard(a,event->key.keysym.sym,(SDL_Keymod)event->key.keysym.mod))break;
            e.kind=event->type==SDL_KEYDOWN?PG_KEY_DOWN:PG_KEY_UP;e.key=key(event->key.keysym.sym);e.modifiers=mods((SDL_Keymod)event->key.keysym.mod);pg_scene_event(a->scene,&e);break;
        case SDL_TEXTINPUT:e.kind=PG_TEXT_COMMIT;e.text=event->text.text;pg_scene_event(a->scene,&e);break;
        case SDL_WINDOWEVENT:
            if(event->window.event==SDL_WINDOWEVENT_FOCUS_LOST){e.kind=PG_FOCUS_LOST;pg_scene_event(a->scene,&e);SDL_CaptureMouse(SDL_FALSE);}
            if(event->window.event==SDL_WINDOWEVENT_SIZE_CHANGED){pg_scene_resize(a->scene,(float)event->window.data1,(float)event->window.data2);}
            a->repaint=1;break;
        default:break;
    }
}
static void queue_self_test(void){
    for(int i=0;i<20;i++){
        SDL_Event e={0};e.type=SDL_MOUSEBUTTONDOWN;e.button.button=SDL_BUTTON_LEFT;e.button.x=620;e.button.y=216;SDL_PushEvent(&e);
        e.type=SDL_MOUSEBUTTONUP;SDL_PushEvent(&e);
    }
    SDL_Event e={0};e.type=SDL_MOUSEBUTTONDOWN;e.button.button=SDL_BUTTON_LEFT;e.button.x=500;e.button.y=566;SDL_PushEvent(&e);e.type=SDL_MOUSEBUTTONUP;SDL_PushEvent(&e);
}
int main(int argc,char **argv){
    const char *background="examples/assets/garden.bmp",*output=NULL;int frame_limit=0,self_test=0;
    for(int i=1;i<argc;i++){
        if(!strcmp(argv[i],"--background")&&i+1<argc)background=argv[++i];
        else if(!strcmp(argv[i],"--screenshot")&&i+1<argc)output=argv[++i];
        else if(!strcmp(argv[i],"--frames")&&i+1<argc)frame_limit=atoi(argv[++i]);
        else if(!strcmp(argv[i],"--self-test"))self_test=1;
        else {fprintf(stderr,"Usage: %s [--background image.bmp] [--screenshot output.bmp] [--frames N] [--self-test]\n",argv[0]);return 2;}
    }
    if(output&&!frame_limit)frame_limit=8;
    if(SDL_Init(SDL_INIT_VIDEO|SDL_INIT_TIMER)!=0){fprintf(stderr,"SDL: %s\n",SDL_GetError());return 1;}
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION,3);SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION,2);SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK,SDL_GL_CONTEXT_PROFILE_CORE);
    SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER,1);SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE,0);SDL_GL_SetAttribute(SDL_GL_STENCIL_SIZE,0);SDL_GL_SetAttribute(SDL_GL_ALPHA_SIZE,8);
    app a={0};a.repaint=1;snprintf(a.status,sizeof(a.status),"就绪");
    a.window=SDL_CreateWindow("PrismGlass Native · C11",SDL_WINDOWPOS_CENTERED,SDL_WINDOWPOS_CENTERED,1024,720,SDL_WINDOW_OPENGL|SDL_WINDOW_ALLOW_HIGHDPI|SDL_WINDOW_RESIZABLE);
    if(!a.window){fprintf(stderr,"Window: %s\n",SDL_GetError());SDL_Quit();return 1;}SDL_SetWindowMinimumSize(a.window,1024,720);
    SDL_GLContext context=SDL_GL_CreateContext(a.window);if(!context){fprintf(stderr,"OpenGL: %s\n",SDL_GetError());SDL_DestroyWindow(a.window);SDL_Quit();return 1;}SDL_GL_SetSwapInterval(1);
    int result=1;char error[2048];pg_host host={PG_ABI_VERSION,&a,invalidate,action,focus};a.scene=pg_scene_create(&host);a.renderer=pg_gl_create(load_gl,NULL,error,sizeof(error));
    if(!a.scene||!a.renderer){fprintf(stderr,"PrismGlass: %s\n",a.renderer?"allocation failed":error);goto cleanup;}
    a.font=demo_font_create(load_gl,NULL);if(!a.font){fprintf(stderr,"Native demo font initialization failed\n");goto cleanup;}
    if(!demo_build_scene(a.scene,&a.controls)||!load_background(&a,background))goto cleanup;
    if(self_test)queue_self_test();
    Uint64 last=SDL_GetPerformanceCounter();double frequency=(double)SDL_GetPerformanceFrequency();int running=1,frames=0,animate=1,test_text_queued=0;
    while(running){
        SDL_Event e;
        if(!a.repaint&&!animate&&!pg_scene_needs_frame(a.scene)){
            if(SDL_WaitEvent(&e)){if(e.type==SDL_QUIT)running=0;else dispatch(&a,&e);}
        }
        while(SDL_PollEvent(&e)){if(e.type==SDL_QUIT)running=0;else dispatch(&a,&e);}
        if(self_test&&!test_text_queued&&pg_scene_focus(a.scene)==a.controls.field){
            SDL_Event text_event={0};text_event.type=SDL_TEXTINPUT;snprintf(text_event.text.text,sizeof(text_event.text.text),"速限 50");SDL_PushEvent(&text_event);test_text_queued=1;
        }
        if(!running)break;
        if(a.pending_action){pg_content content;if(pg_control_get(a.scene,a.pending_action,&content))snprintf(a.status,sizeof(a.status),"%s · 请求 %d",content.label,a.activated);a.pending_action=0;}
        if(a.quality_changed){pg_content c;if(pg_control_get(a.scene,a.controls.quality,&c))pg_scene_set_appearance(a.scene,1,0,c.value<.5?PG_ECO:c.value<1.5?PG_BALANCED:PG_HIGH);a.quality_changed=0;}
        Uint64 now=SDL_GetPerformanceCounter();animate=pg_scene_update(a.scene,(now-last)/frequency);last=now;
        if(a.repaint||animate||pg_scene_needs_frame(a.scene)||frame_limit){
            int w,h,pw,ph;SDL_GetWindowSize(a.window,&w,&h);SDL_GL_GetDrawableSize(a.window,&pw,&ph);
            if(!pg_gl_render(a.renderer,a.scene,0,pw,ph,0)){fprintf(stderr,"Render: %s\n",pg_gl_error(a.renderer));goto cleanup;}
            demo_font_begin(a.font,(float)w,(float)h,pw,ph);pg_scene_visit_content(a.scene,a.font,demo_font_draw_control);
            demo_font_clip(a.font,(pg_rect){0,0,(float)w,(float)h});
            demo_font_text(a.font,"SG / REVIEW",43,161,1.26f,1);demo_font_text(a.font,"道路检查",44,200,.95f,.85f);
            demo_font_text(a.font,"50",44,250,1.3f,.92f);demo_font_text(a.font,"照片 · 现场证据",44,421,.82f,.86f);
            demo_font_text(a.font,"PrismGlass",44,464,1.0f,.96f);demo_font_text(a.font,"C11 · Native controls",44,496,.68f,.72f);
            demo_font_text(a.font,a.status,43,(float)h-18,.63f,.86f);
            frames++;if(frame_limit&&frames>=frame_limit){if(output&&!screenshot(output,pw,ph)){fprintf(stderr,"Screenshot: %s\n",SDL_GetError());goto cleanup;}running=0;}
            SDL_GL_SwapWindow(a.window);a.repaint=0;
        }
        if(animate)SDL_Delay(1);
    }
    if(self_test){pg_content c={0};if(a.activated!=20||!pg_control_get(a.scene,a.controls.field,&c)||strcmp(c.text,"速限 50")){fprintf(stderr,"Native SDL event test failed: activations=%d, field=%s, focus=%llu\n",a.activated,c.text?c.text:"(invalid)",(unsigned long long)pg_scene_focus(a.scene));goto cleanup;}}
    {pg_gl_stats stats;pg_gl_get_stats(a.renderer,&stats);printf("{\"native_sdl\":true,\"frames\":%llu,\"activation_events\":%d,\"unicode_text_committed\":%s,\"visible\":%u,\"carrier_count\":%u}\n",(unsigned long long)stats.frames,a.activated,self_test?"true":"false",stats.visible_controls,stats.carrier_count);}
    result=0;
cleanup:
    if(a.font)demo_font_destroy(a.font);if(a.renderer)pg_gl_destroy(a.renderer);if(a.scene)pg_scene_destroy(a.scene);
    SDL_GL_DeleteContext(context);SDL_DestroyWindow(a.window);SDL_Quit();return result;
}
