#include "pg_internal.h"
#include "pg_dynamics.h"
#include "pg_gl_api.h"
#include "prism_resources.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    GLint program, vao, array, unpack_buffer, active_texture, textures[3];
    GLint draw_fbo, read_fbo, viewport[4], scissor[4], unpack[4];
    GLint src_rgb, dst_rgb, src_alpha, dst_alpha, equation_rgb, equation_alpha;
    GLboolean enabled[12], color_mask[4], clip_distances[32];
    GLint polygon_mode[2], clip_count;
    GLfloat clear_color[4];
} pg_gl_state;
static const GLenum state_enables[12]={GL_BLEND,GL_DEPTH_TEST,GL_CULL_FACE,GL_SCISSOR_TEST,GL_FRAMEBUFFER_SRGB,
    GL_STENCIL_TEST,GL_RASTERIZER_DISCARD,GL_COLOR_LOGIC_OP,GL_SAMPLE_ALPHA_TO_COVERAGE,GL_SAMPLE_COVERAGE,GL_SAMPLE_MASK,GL_SAMPLE_ALPHA_TO_ONE};

typedef struct {
    GLuint texture;
    uint32_t generation;
    int used_w, used_h, capacity_w, capacity_h, live;
    pg_rect rect;
} pg_carrier;
typedef struct {
    uint32_t node, parent, generation;
    int track, spinner, progress, veil, nested;
    const pg_profile *profile;
    pg_rect rect, clip, substrate;
    float radius, fill, active, opacity, press, velocity, phase, touch_x, touch_y, volume;
    float substrate_radius, substrate_fill;
    double continuous_phase, display_velocity;
    pg_material material;
} pg_draw;

struct pg_gl {
    pg_gl_api api;
    GLuint program, copy_program, vao, vbo, fbo, backdrop, soft, optics, prefix, empty;
    GLint uniform_locations[PG_U_COUNT], copy_flip, copy_texel;
    float values[PG_U_COUNT][4]; unsigned char values_valid[PG_U_COUNT];
    int width,height,bg_width,bg_height,soft_width,soft_height,max_texture;
    GLuint external_texture; int external_width,external_height,external_bottom_left;
    uint64_t external_revision,background_revision; int background_set,background_dirty,external;
    uint64_t frame_hash,prefix_hash; int frame_valid,prefix_valid;
    pg_carrier *carriers; size_t carrier_capacity;
    pg_draw *commands; size_t count,capacity;
    pg_gl_stats stats;
    char error[2048];
};

static void save_state(pg_gl *r,pg_gl_state *s) {
    pg_gl_api *g=&r->api;
    g->GetIntegerv(GL_CURRENT_PROGRAM,&s->program); g->GetIntegerv(GL_VERTEX_ARRAY_BINDING,&s->vao);
    g->GetIntegerv(GL_ARRAY_BUFFER_BINDING,&s->array); g->GetIntegerv(GL_PIXEL_UNPACK_BUFFER_BINDING,&s->unpack_buffer);
    g->GetIntegerv(GL_ACTIVE_TEXTURE,&s->active_texture);
    for(int i=0;i<3;i++){g->ActiveTexture(GL_TEXTURE0+i);g->GetIntegerv(GL_TEXTURE_BINDING_2D,&s->textures[i]);}
    g->GetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING,&s->draw_fbo);g->GetIntegerv(GL_READ_FRAMEBUFFER_BINDING,&s->read_fbo);
    g->GetIntegerv(GL_VIEWPORT,s->viewport);g->GetIntegerv(GL_SCISSOR_BOX,s->scissor);
    g->GetIntegerv(GL_UNPACK_ALIGNMENT,&s->unpack[0]);g->GetIntegerv(GL_UNPACK_ROW_LENGTH,&s->unpack[1]);
    g->GetIntegerv(GL_UNPACK_SKIP_ROWS,&s->unpack[2]);g->GetIntegerv(GL_UNPACK_SKIP_PIXELS,&s->unpack[3]);
    g->GetIntegerv(GL_BLEND_SRC_RGB,&s->src_rgb);g->GetIntegerv(GL_BLEND_DST_RGB,&s->dst_rgb);
    g->GetIntegerv(GL_BLEND_SRC_ALPHA,&s->src_alpha);g->GetIntegerv(GL_BLEND_DST_ALPHA,&s->dst_alpha);
    g->GetIntegerv(GL_BLEND_EQUATION_RGB,&s->equation_rgb);g->GetIntegerv(GL_BLEND_EQUATION_ALPHA,&s->equation_alpha);
    for(int i=0;i<12;i++)s->enabled[i]=g->IsEnabled(state_enables[i]);
    g->GetIntegerv(GL_POLYGON_MODE,s->polygon_mode);g->GetIntegerv(GL_MAX_CLIP_DISTANCES,&s->clip_count);if(s->clip_count>32)s->clip_count=32;
    for(int i=0;i<s->clip_count;i++)s->clip_distances[i]=g->IsEnabled(GL_CLIP_DISTANCE0+i);
    g->GetBooleanv(GL_COLOR_WRITEMASK,s->color_mask);g->GetFloatv(GL_COLOR_CLEAR_VALUE,s->clear_color);
}
static void restore_state(pg_gl *r,const pg_gl_state *s) {
    pg_gl_api *g=&r->api;
    g->UseProgram(s->program);g->BindVertexArray(s->vao);g->BindBuffer(GL_ARRAY_BUFFER,s->array);
    g->BindBuffer(GL_PIXEL_UNPACK_BUFFER,s->unpack_buffer);
    for(int i=0;i<3;i++){g->ActiveTexture(GL_TEXTURE0+i);g->BindTexture(GL_TEXTURE_2D,s->textures[i]);}
    g->ActiveTexture(s->active_texture);g->BindFramebuffer(GL_DRAW_FRAMEBUFFER,s->draw_fbo);g->BindFramebuffer(GL_READ_FRAMEBUFFER,s->read_fbo);
    g->Viewport(s->viewport[0],s->viewport[1],s->viewport[2],s->viewport[3]);g->Scissor(s->scissor[0],s->scissor[1],s->scissor[2],s->scissor[3]);
    g->PixelStorei(GL_UNPACK_ALIGNMENT,s->unpack[0]);g->PixelStorei(GL_UNPACK_ROW_LENGTH,s->unpack[1]);
    g->PixelStorei(GL_UNPACK_SKIP_ROWS,s->unpack[2]);g->PixelStorei(GL_UNPACK_SKIP_PIXELS,s->unpack[3]);
    g->BlendFuncSeparate(s->src_rgb,s->dst_rgb,s->src_alpha,s->dst_alpha);g->BlendEquationSeparate(s->equation_rgb,s->equation_alpha);
    for(int i=0;i<12;i++){if(s->enabled[i])g->Enable(state_enables[i]);else g->Disable(state_enables[i]);}
    g->PolygonMode(GL_FRONT_AND_BACK,s->polygon_mode[0]);
    for(int i=0;i<s->clip_count;i++){if(s->clip_distances[i])g->Enable(GL_CLIP_DISTANCE0+i);else g->Disable(GL_CLIP_DISTANCE0+i);}
    g->ColorMask(s->color_mask[0],s->color_mask[1],s->color_mask[2],s->color_mask[3]);g->ClearColor(s->clear_color[0],s->clear_color[1],s->clear_color[2],s->clear_color[3]);
}
static void unpack_normal(pg_gl *r) {
    pg_gl_api *g=&r->api;g->BindBuffer(GL_PIXEL_UNPACK_BUFFER,0);
    g->PixelStorei(GL_UNPACK_ALIGNMENT,1);g->PixelStorei(GL_UNPACK_ROW_LENGTH,0);g->PixelStorei(GL_UNPACK_SKIP_ROWS,0);g->PixelStorei(GL_UNPACK_SKIP_PIXELS,0);
}
static GLuint compile_program(pg_gl *r,const char *vertex,const char *fragment) {
    pg_gl_api *g=&r->api;GLuint shaders[2]={0,0},program=0;GLint ok=0;
    const char *sources[2]={vertex,fragment};
    for(int i=0;i<2;i++){
        shaders[i]=g->CreateShader(i?GL_FRAGMENT_SHADER:GL_VERTEX_SHADER);g->ShaderSource(shaders[i],1,&sources[i],NULL);g->CompileShader(shaders[i]);
        g->GetShaderiv(shaders[i],GL_COMPILE_STATUS,&ok);
        if(!ok){g->GetShaderInfoLog(shaders[i],sizeof(r->error),NULL,r->error);goto end;}
    }
    program=g->CreateProgram();g->AttachShader(program,shaders[0]);g->AttachShader(program,shaders[1]);g->BindAttribLocation(program,0,"aPosition");g->LinkProgram(program);
    g->GetProgramiv(program,GL_LINK_STATUS,&ok);
    if(!ok){g->GetProgramInfoLog(program,sizeof(r->error),NULL,r->error);g->DeleteProgram(program);program=0;}
end:
    for(int i=0;i<2;i++)if(shaders[i])g->DeleteShader(shaders[i]);return program;
}
static GLuint texture(pg_gl *r) {
    pg_gl_api *g=&r->api;GLuint t=0;g->GenTextures(1,&t);g->BindTexture(GL_TEXTURE_2D,t);
    g->TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);g->TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    g->TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);g->TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);return t;
}
static void allocate_texture(pg_gl *r,GLuint t,int w,int h,const void *data) {
    r->api.BindTexture(GL_TEXTURE_2D,t);r->api.TexImage2D(GL_TEXTURE_2D,0,GL_RGBA8,w,h,0,GL_RGBA,GL_UNSIGNED_BYTE,data);
}
static int attach(pg_gl *r,GLuint t,int w,int h) {
    pg_gl_api *g=&r->api;g->BindFramebuffer(GL_FRAMEBUFFER,r->fbo);g->FramebufferTexture2D(GL_FRAMEBUFFER,GL_COLOR_ATTACHMENT0,GL_TEXTURE_2D,t,0);g->Viewport(0,0,w,h);
    if(g->CheckFramebufferStatus(GL_FRAMEBUFFER)!=GL_FRAMEBUFFER_COMPLETE){snprintf(r->error,sizeof(r->error),"Incomplete native optical framebuffer");return 0;}return 1;
}
static void uniform4(pg_gl *r,int u,float x,float y,float z,float w) {
    float v[4]={x,y,z,w};GLint loc=r->uniform_locations[u];if(loc<0)return;
    if(r->values_valid[u]&&!memcmp(r->values[u],v,sizeof(v)))return;
    memcpy(r->values[u],v,sizeof(v));r->values_valid[u]=1;
    switch(pg_uniform_sizes[u]){
        case 1:r->api.Uniform1f(loc,x);break;case 2:r->api.Uniform2f(loc,x,y);break;
        case 3:r->api.Uniform3f(loc,x,y,z);break;default:r->api.Uniform4f(loc,x,y,z,w);break;
    }
}
#define U1(name,x) uniform4(r,PG_U_##name,(x),0,0,0)
#define U2(name,x,y) uniform4(r,PG_U_##name,(x),(y),0,0)
#define U3(name,x,y,z) uniform4(r,PG_U_##name,(x),(y),(z),0)
#define U4(name,x,y,z,w) uniform4(r,PG_U_##name,(x),(y),(z),(w))
static void image(pg_gl *r,GLuint t,int flip,float dx,float dy) {
    pg_gl_api *g=&r->api;g->UseProgram(r->copy_program);g->ActiveTexture(GL_TEXTURE0);g->BindTexture(GL_TEXTURE_2D,t);
    g->Uniform1f(r->copy_flip,(float)flip);g->Uniform2f(r->copy_texel,dx,dy);g->DrawArrays(GL_TRIANGLES,0,6);
}
static void blend(pg_gl *r) {
    r->api.Enable(GL_BLEND);r->api.BlendEquationSeparate(GL_FUNC_ADD,GL_FUNC_ADD);
    r->api.BlendFuncSeparate(GL_ONE,GL_ONE_MINUS_SRC_ALPHA,GL_ONE,GL_ONE_MINUS_SRC_ALPHA);
}
static const pg_profile *profile(const char *name) {
    for(size_t i=0;i<PG_PROFILE_COUNT;i++)if(!strcmp(name,pg_profiles[i].name))return &pg_profiles[i];return &pg_profiles[0];
}

pg_gl *pg_gl_create(pg_gl_loader loader,void *user,char *error,size_t cap) {
    if(!loader){if(error&&cap)snprintf(error,cap,"Missing host GL loader");return NULL;}
    pg_gl *r=(pg_gl *)calloc(1,sizeof(*r));if(!r)return NULL;
#define PG_LOAD_GL(type,name,args) do{pg_gl_function fn=loader(user,"gl" #name);if(!fn){snprintf(r->error,sizeof(r->error),"Missing gl" #name);goto load_failed;}memcpy(&r->api.name,&fn,sizeof(r->api.name));}while(0);
    PG_GL_FUNCTIONS(PG_LOAD_GL)
#undef PG_LOAD_GL
    GLint major=0,minor=0;r->api.GetIntegerv(GL_MAJOR_VERSION,&major);r->api.GetIntegerv(GL_MINOR_VERSION,&minor);
    if(major<3||(major==3&&minor<2)){snprintf(r->error,sizeof(r->error),"OpenGL 3.2 core or newer is required; got %d.%d",major,minor);goto load_failed;}
    r->api.GetIntegerv(GL_MAX_TEXTURE_SIZE,&r->max_texture);
    pg_gl_state saved;save_state(r,&saved);unpack_normal(r);r->api.ActiveTexture(GL_TEXTURE0);
    r->program=compile_program(r,pg_vertex_source,pg_fragment_source);
    if(r->program)r->copy_program=compile_program(r,pg_copy_vertex,pg_copy_fragment);
    if(!r->program||!r->copy_program){restore_state(r,&saved);goto create_failed;}
    pg_gl_api *g=&r->api;g->GenVertexArrays(1,&r->vao);g->BindVertexArray(r->vao);g->GenBuffers(1,&r->vbo);g->BindBuffer(GL_ARRAY_BUFFER,r->vbo);
    const float vertices[12]={0,0,1,0,0,1,0,1,1,0,1,1};g->BufferData(GL_ARRAY_BUFFER,sizeof(vertices),vertices,GL_STATIC_DRAW);
    g->EnableVertexAttribArray(0);g->VertexAttribPointer(0,2,GL_FLOAT,GL_FALSE,0,NULL);
    r->backdrop=texture(r);r->soft=texture(r);r->optics=texture(r);r->prefix=texture(r);r->empty=texture(r);
    const unsigned char blank[4]={0,0,0,0};allocate_texture(r,r->empty,1,1,blank);const unsigned char white[4]={255,255,255,255};
    allocate_texture(r,r->backdrop,1,1,white);allocate_texture(r,r->soft,1,1,white);r->bg_width=r->bg_height=r->soft_width=r->soft_height=1;
    g->GenFramebuffers(1,&r->fbo);g->UseProgram(r->program);
    for(int i=0;i<PG_U_COUNT;i++){r->uniform_locations[i]=g->GetUniformLocation(r->program,pg_uniform_names[i]);const float *d=pg_uniform_defaults[i];uniform4(r,i,d[0],d[1],d[2],d[3]);}
    const char *samplers[3]={"uBackdrop","uSoft","uCarrier"};for(int i=0;i<3;i++)g->Uniform1i(g->GetUniformLocation(r->program,samplers[i]),i);
    g->UseProgram(r->copy_program);g->Uniform1i(g->GetUniformLocation(r->copy_program,"image"),0);
    r->copy_flip=g->GetUniformLocation(r->copy_program,"flipY");r->copy_texel=g->GetUniformLocation(r->copy_program,"texel");
    restore_state(r,&saved);if(error&&cap)*error=0;return r;
create_failed:
    if(error&&cap)snprintf(error,cap,"%s",r->error);pg_gl_destroy(r);return NULL;
load_failed:
    if(error&&cap)snprintf(error,cap,"%s",r->error);free(r);return NULL;
}
void pg_gl_destroy(pg_gl *r) {
    if(!r)return;pg_gl_api *g=&r->api;
    GLuint textures[5]={r->backdrop,r->soft,r->optics,r->prefix,r->empty};g->DeleteTextures(5,textures);
    for(size_t i=0;i<r->carrier_capacity;i++)if(r->carriers[i].texture)g->DeleteTextures(1,&r->carriers[i].texture);
    if(r->program)g->DeleteProgram(r->program);if(r->copy_program)g->DeleteProgram(r->copy_program);
    if(r->fbo)g->DeleteFramebuffers(1,&r->fbo);if(r->vbo)g->DeleteBuffers(1,&r->vbo);if(r->vao)g->DeleteVertexArrays(1,&r->vao);
    free(r->carriers);free(r->commands);free(r);
}
int pg_gl_upload_background(pg_gl *r,const void *rgba,int w,int h,uint64_t revision) {
    if(!r||!rgba||w<=0||h<=0||w>r->max_texture||h>r->max_texture)return 0;
    if(r->background_set&&!r->external&&r->background_revision==revision&&r->bg_width==w&&r->bg_height==h)return 1;
    pg_gl_state state;save_state(r,&state);unpack_normal(r);r->api.ActiveTexture(GL_TEXTURE0);r->api.BindTexture(GL_TEXTURE_2D,r->backdrop);
    if(r->bg_width!=w||r->bg_height!=h)allocate_texture(r,r->backdrop,w,h,rgba);
    else r->api.TexSubImage2D(GL_TEXTURE_2D,0,0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,rgba);
    r->bg_width=w;r->bg_height=h;r->background_revision=revision;r->background_set=1;r->background_dirty=1;r->external=0;
    r->frame_valid=r->prefix_valid=0;r->stats.background_uploads++;restore_state(r,&state);return 1;
}
int pg_gl_use_background_texture(pg_gl *r,uint32_t t,int w,int h,int bottom_left,uint64_t revision) {
    if(!r||!t||w<=0||h<=0||w>r->max_texture||h>r->max_texture||t==r->backdrop||t==r->soft||t==r->optics||t==r->prefix)return 0;
    if(!r->external||r->external_texture!=t||r->external_width!=w||r->external_height!=h||r->external_bottom_left!=!!bottom_left||r->external_revision!=revision){
        r->external=1;r->external_texture=t;r->external_width=w;r->external_height=h;r->external_bottom_left=!!bottom_left;r->external_revision=revision;
        r->background_dirty=1;r->frame_valid=r->prefix_valid=0;
    }
    return 1;
}
static int prepare_background(pg_gl *r) {
    if(!r->background_dirty)return 1;
    pg_gl_api *g=&r->api;g->Disable(GL_BLEND);g->Disable(GL_SCISSOR_TEST);g->ActiveTexture(GL_TEXTURE0);
    if(r->external){
        int w=r->external_width,h=r->external_height;
        if(w!=r->bg_width||h!=r->bg_height){allocate_texture(r,r->backdrop,w,h,NULL);r->bg_width=w;r->bg_height=h;}
        if(!attach(r,r->backdrop,w,h))return 0;
        image(r,r->external_texture,!r->external_bottom_left,0,0);r->background_revision=r->external_revision;r->background_set=1;r->stats.background_uploads++;
    }
    int sw=(r->bg_width+3)/4,sh=(r->bg_height+3)/4;
    if(sw!=r->soft_width||sh!=r->soft_height){allocate_texture(r,r->soft,sw,sh,NULL);r->soft_width=sw;r->soft_height=sh;}
    if(!attach(r,r->soft,sw,sh))return 0;
    image(r,r->backdrop,1,4.0f/fmaxf(1,r->bg_width),4.0f/fmaxf(1,r->bg_height));
    r->background_dirty=0;return 1;
}

static int reserve_commands(pg_gl *r,size_t count) {
    if(count<=r->capacity)return 1;
    size_t capacity=(count+31)/32*32;pg_draw *v=(pg_draw *)realloc(r->commands,capacity*sizeof(*v));if(!v)return 0;r->commands=v;r->capacity=capacity;return 1;
}
static pg_rect inset(pg_rect r,float d){r.x+=d;r.y+=d;r.w=fmaxf(0,r.w-2*d);r.h=fmaxf(0,r.h-2*d);return r;}
/* A clipped child can remain visible after a parent collapses below the
   3px optical inset. Such a panel has no draw command and must not be used as
   a carrier; otherwise a retained texture from its old size leaks into it. */
static uint32_t optical_parent(const pg_scene *s,const pg_node *n){
    for(uint32_t i=n->parent;i!=PG_NONE;i=s->nodes[i].parent){
        const pg_node *parent=&s->nodes[i];
        if(parent->kind==PG_PANEL && parent->visible && parent->absolute.w>6 && parent->absolute.h>6)return i;
    }
    return PG_NONE;
}
static void command(pg_gl *r,pg_scene *s,uint32_t index,pg_rect rect,const char *name,float radius,int track) {
    pg_node *n=&s->nodes[index];pg_draw *c=&r->commands[r->count++];memset(c,0,sizeof(*c));
    c->node=index;c->generation=n->generation;c->parent=optical_parent(s,n);
    c->rect=rect;c->clip=n->clip;c->radius=radius;c->profile=profile(n->profile?n->profile:name);
    c->track=track;c->spinner=n->kind==PG_SPINNER;c->progress=n->kind==PG_PROGRESS;c->veil=!!(n->flags&PG_VEIL);c->nested=c->parent!=PG_NONE;
    c->material=n->material;c->opacity=n->disabled?.46f:1;c->press=track?0:n->press;c->velocity=track?0:n->press_velocity;c->volume=n->volume;
    c->phase=track?0:n->phase;c->touch_x=n->touch_x;c->touch_y=n->touch_y;
    c->fill=(float)pg_clamp(n->display,0,1);c->continuous_phase=n->continuous_phase;c->display_velocity=n->display_velocity;
    if(track){c->substrate=rect;c->substrate_radius=radius;c->substrate_fill=n->kind==PG_SEGMENTED?0:rect.w*c->fill;}
    if(n->kind==PG_PROGRESS&&(n->flags&PG_INDETERMINATE))c->fill=-1;
    c->active=(n->kind==PG_TOGGLE||n->kind==PG_CHECKBOX||n->kind==PG_RADIO)?(float)pg_clamp(n->display,0,1):0;
}
static int build_commands(pg_gl *r,pg_scene *s) {
    _pg_collect(s);if(!reserve_commands(r,s->visible_count*2+1))return 0;r->count=0;
    if(s->count>r->carrier_capacity){size_t cap=(s->count+31)/32*32;pg_carrier *v=(pg_carrier *)realloc(r->carriers,cap*sizeof(*v));if(!v)return 0;memset(v+r->carrier_capacity,0,(cap-r->carrier_capacity)*sizeof(*v));r->carriers=v;r->carrier_capacity=cap;}
    for(size_t i=0;i<r->carrier_capacity;i++)r->carriers[i].live=0;
    for(size_t j=0;j<s->visible_count;j++){
        uint32_t i=s->visible[j];pg_node *n=&s->nodes[i];pg_rect b=inset(n->absolute,3);float mid=n->absolute.y+n->absolute.h*.5f;
        if(b.w<=0||b.h<=0)continue;
        int nested=optical_parent(s,n)!=PG_NONE;
        float radius=n->radius>0?n->radius:(n->kind==PG_PANEL?26:n->kind==PG_FIELD?12:14);
        switch(n->kind){
            case PG_TOGGLE:{
                pg_rect track={n->absolute.x+4,mid-14.5f,fminf(fmaxf(0,n->absolute.w-8),49),29};command(r,s,i,track,"control",14.5f,1);
                pg_rect knob={track.x+3+fmaxf(0,track.w-29)*(float)pg_clamp(n->display,-.05,1.05),mid-11.5f,23,23};command(r,s,i,knob,"control",11.5f,0);
                pg_draw *c=&r->commands[r->count-1];c->substrate=track;c->substrate_radius=14.5f;c->substrate_fill=track.w*(float)pg_clamp(n->display,0,1);break;
            }
            case PG_SLIDER:{
                pg_rect track={b.x+10,mid-3,fmaxf(1,b.w-20),6};command(r,s,i,track,"control",3,1);
                float t=(float)_pg_visual_target(n);pg_rect knob={track.x+track.w*t-12,mid-12,24,24};
                command(r,s,i,knob,"control",12,0);pg_draw *c=&r->commands[r->count-1];c->substrate=track;c->substrate_radius=3;c->substrate_fill=track.w*t;break;
            }
            case PG_CHECKBOX:case PG_RADIO:{pg_rect box={n->absolute.x+4,mid-10.5f,21,21};command(r,s,i,box,"interior-choice",n->kind==PG_RADIO?10.5f:6,0);break;}
            case PG_SEGMENTED:{
                command(r,s,i,b,"selector",radius,1);
                float slot=b.w/fmaxf(1,n->segment_count);
                float stretch=s->reduced_motion?0:(float)pg_clamp(fabs(n->display_velocity)*slot*.00048,0,.22);
                float w=fminf(b.w,fmaxf(1,slot-4)*(1+stretch));
                float h=fmaxf(1,b.h-4)/sqrtf(1+stretch);
                float center=b.x+slot*((float)pg_clamp(n->display,0,n->maximum)+.5f);
                pg_rect selected={(float)pg_clamp(center-w/2,b.x,b.x+b.w-w),mid-h/2,w,h};
                command(r,s,i,selected,nested?"button-text-light":"button-text",fmaxf(2,radius-2),0);break;
            }
            case PG_PANEL:command(r,s,i,b,"panel",radius,0);break;
            case PG_FIELD:command(r,s,i,b,"field",radius,0);break;
            case PG_PROGRESS:command(r,s,i,b,"progress",fminf(b.h/2,radius),0);break;
            case PG_SPINNER:{float size=fminf(b.w,b.h);pg_rect circle={b.x+(b.w-size)/2,b.y+(b.h-size)/2,size,size};command(r,s,i,circle,"control",size/2,0);break;}
            default:command(r,s,i,b,nested?"button-text-light":"button-text",radius,0);break;
        }
    }
    for(size_t i=0;i<r->count;i++)if(r->commands[i].parent!=PG_NONE)r->carriers[r->commands[i].parent].live=1;
    for(size_t i=0;i<r->carrier_capacity;i++)if(r->carriers[i].texture&&(!r->carriers[i].live||i>=s->count||r->carriers[i].generation!=s->nodes[i].generation)){
        r->api.DeleteTextures(1,&r->carriers[i].texture);memset(&r->carriers[i],0,sizeof(r->carriers[i]));
    }
    /* Re-mark: a recycled node may have been reset in the release pass. */
    for(size_t i=0;i<r->count;i++)if(r->commands[i].parent!=PG_NONE)r->carriers[r->commands[i].parent].live=1;
    r->stats.visible_controls=(uint32_t)s->visible_count;r->stats.culled_controls=s->live-(uint32_t)s->visible_count;return 1;
}
static uint64_t hash_bytes(uint64_t h,const void *data,size_t bytes){const unsigned char *p=(const unsigned char *)data;while(bytes--){h^=*p++;h*=UINT64_C(1099511628211);}return h;}
static uint64_t common_hash(pg_gl *r,pg_scene *s){
    uint64_t h=UINT64_C(1469598103934665603);h=hash_bytes(h,&r->background_revision,sizeof(r->background_revision));
    h=hash_bytes(h,&r->width,sizeof(r->width));h=hash_bytes(h,&r->height,sizeof(r->height));
    float v[]={s->width,s->height,s->refraction,s->dispersion,s->roughness,s->depth,(float)s->quality,(float)s->dark,(float)s->paper,(float)s->reduced_motion};
    h=hash_bytes(h,v,sizeof(v));
    /* Captures newly requested by a child must not reuse a prefix without them. */
    for(size_t i=0;i<r->carrier_capacity;i++)if(r->carriers[i].live)h=hash_bytes(h,&i,sizeof(i));return h;
}
static void optical_uniforms(pg_gl *r,pg_scene *s){
    r->api.UseProgram(r->program);U2(uViewport,s->width,s->height);U1(uPatchPass,0);U1(uPadding,12);
    U1(uRefraction,s->refraction);U1(uDispersion,s->dispersion);U1(uRoughness,s->roughness);U1(uDark,s->dark);U1(uPaper,s->paper);
    U1(uRenderQuality,s->quality==PG_HIGH?1:s->quality==PG_ECO?-1:0);
    r->api.ActiveTexture(GL_TEXTURE0);r->api.BindTexture(GL_TEXTURE_2D,r->backdrop);r->api.ActiveTexture(GL_TEXTURE0+1);r->api.BindTexture(GL_TEXTURE_2D,r->soft);
}
static void draw_uniforms(pg_gl *r,pg_scene *s,const pg_draw *c){
    const pg_profile *p=c->profile;pg_rect b=c->rect;float radius=fminf(c->radius,fminf(b.w,b.h)*.5f);
    U4(uRect,b.x,b.y,b.w,b.h);U1(uRadius,radius);U1(uDepth,s->depth*p->depth*c->volume);U1(uRearRatio,p->rear);
    U4(uOpticalShape,p->heightRatio,p->shoulderRatio,p->crownStrength,p->rearRatio);
    U1(uMaterial,c->material);U3(uTint,.82f,.84f,.87f);U3(uSurfaceFinish,p->reflection,p->scattering,radius<8?1:0);
    U3(uIdentityFinish,p->identity,p->tint,p->crown);U1(uThinSurface,p->thin);U1(uEdgeSoftness,p->edge);U1(uOpacity,c->opacity*p->opacity);
    int raised=s->nodes[c->node].kind==PG_BUTTON;U2(uShapePower,raised?2.1f:2,raised?2.1f:2);U1(uCornerIntegration,raised?.36f:.28f);float press=fmaxf(0,fminf(1,c->press));
    U4(uFluid,press*p->motion,fmaxf(-.35f,fminf(.35f,c->velocity/45))*p->motion,c->phase,0);U2(uTouch,c->touch_x,c->touch_y);U2(uVelocity,0,0);U2(uTilt,0,0);U1(uActive,c->active);
    pg_carrier *parent=c->parent!=PG_NONE?&r->carriers[c->parent]:NULL;int nested=parent&&parent->texture;
    r->api.ActiveTexture(GL_TEXTURE0+2);r->api.BindTexture(GL_TEXTURE_2D,nested?parent->texture:r->empty);
    if(nested){U4(uCarrierRect,parent->rect.x,parent->rect.y,parent->rect.w,parent->rect.h);U4(uCarrierScale,(float)parent->used_w/parent->capacity_w,(float)parent->used_h/parent->capacity_h,1.0f/parent->capacity_w,1.0f/parent->capacity_h);}
    else{U4(uCarrierRect,0,0,0,0);U4(uCarrierScale,1,1,1,1);}
    U1(uNestedSurface,nested);U1(uInteriorSurface,p->thin>0||p->interior>0||c->spinner||c->progress);U1(uVeilPass,c->veil);U1(uVeilStrength,1.3f);U1(uTrackPass,c->track);
    U4(uSubstrateRect,c->substrate.x,c->substrate.y,c->substrate.w,c->substrate.h);U2(uSubstrateShape,c->substrate_radius,c->substrate_fill);
    if(s->dark){U4(uSubstrateTrack,.86f,.89f,.92f,.14f);U4(uSubstrateFill,.83f,.88f,.92f,.43f);}else{U4(uSubstrateTrack,.3f,.36f,.42f,.12f);U4(uSubstrateFill,.39f,.47f,.55f,.42f);}
    double tail,sweep,thickness,flow,begin,end,speed,position;
    pg_spinner_state(c->continuous_phase,s->reduced_motion,&tail,&sweep,&thickness,&flow);
    U3(uSpinner,c->spinner,tail,nested);U3(uSpinnerMorph,sweep,thickness,flow);
    pg_progress_state(c->fill,c->continuous_phase,c->display_velocity,s->reduced_motion,&begin,&end,&speed,&position);
    U4(uProgress,c->progress,begin,end,nested);U2(uProgressMotion,speed,position);
}
static int capture(pg_gl *r,pg_scene *s,const pg_draw *c,float sx,float sy){
    pg_carrier *out=&r->carriers[c->node];if(!out->live)return 1;
    int x=(int)fmaxf(0,fmaxf(floorf((c->rect.x-12)*sx),ceilf(c->clip.x*sx))),y=(int)fmaxf(0,fmaxf(floorf((c->rect.y-12)*sy),ceilf(c->clip.y*sy)));
    int right=(int)fminf(r->width,fminf(ceilf((c->rect.x+c->rect.w+12)*sx),floorf((c->clip.x+c->clip.w)*sx))),bottom=(int)fminf(r->height,fminf(ceilf((c->rect.y+c->rect.h+12)*sy),floorf((c->clip.y+c->clip.h)*sy)));
    int w=right-x,h=bottom-y;if(w<=0||h<=0)return 1;
    pg_gl_api *g=&r->api;g->ActiveTexture(GL_TEXTURE0+2);if(!out->texture)out->texture=texture(r);g->BindTexture(GL_TEXTURE_2D,out->texture);
    int cw=(w+63)/64*64,ch=(h+63)/64*64;if(cw>r->max_texture)cw=r->max_texture;if(ch>r->max_texture)ch=r->max_texture;
    if(cw>out->capacity_w||ch>out->capacity_h){if(cw<out->capacity_w)cw=out->capacity_w;if(ch<out->capacity_h)ch=out->capacity_h;allocate_texture(r,out->texture,cw,ch,NULL);out->capacity_w=cw;out->capacity_h=ch;}
    g->CopyTexSubImage2D(GL_TEXTURE_2D,0,0,0,x,r->height-bottom,w,h);out->used_w=w;out->used_h=h;out->rect=(pg_rect){x/sx,y/sy,w/sx,h/sy};out->generation=s->nodes[c->node].generation;return 1;
}
int pg_gl_render(pg_gl *r,pg_scene *s,uint32_t target,int target_w,int target_h,int overlay){
    if(!r||!s||target_w<=0||target_h<=0||target_w>r->max_texture||target_h>r->max_texture)return 0;
    if(!build_commands(r,s)){snprintf(r->error,sizeof(r->error),"Out of memory building native draw commands");return 0;}
    pg_gl_state saved;save_state(r,&saved);pg_gl_api *g=&r->api;unpack_normal(r);g->BindVertexArray(r->vao);
    g->Disable(GL_DEPTH_TEST);g->Disable(GL_CULL_FACE);g->Disable(GL_SCISSOR_TEST);g->Disable(GL_FRAMEBUFFER_SRGB);g->ColorMask(1,1,1,1);
    for(int i=5;i<12;i++)g->Disable(state_enables[i]);g->PolygonMode(GL_FRONT_AND_BACK,GL_FILL);
    for(int i=0;i<saved.clip_count;i++)g->Disable(GL_CLIP_DISTANCE0+i);
    int ok=0;float cap=s->quality==PG_HIGH?2:s->quality==PG_ECO?1:1.7f;
    float ratio=fminf(cap,fminf(target_w/s->width,target_h/s->height));int w=(int)lroundf(s->width*ratio),h=(int)lroundf(s->height*ratio);if(w<1)w=1;if(h<1)h=1;float sx=w/s->width,sy=h/s->height;
    if(w!=r->width||h!=r->height){g->ActiveTexture(GL_TEXTURE0);allocate_texture(r,r->optics,w,h,NULL);allocate_texture(r,r->prefix,w,h,NULL);r->width=w;r->height=h;r->frame_valid=r->prefix_valid=0;}
    if(!prepare_background(r))goto end;
    uint64_t common=common_hash(r,s),frame=common,prefix=common;size_t prefix_count=r->count;
    for(size_t i=0;i<r->count;i++){
        const pg_draw *c=&r->commands[i];const pg_node *n=&s->nodes[c->node];
        int anim=!s->reduced_motion&&(fabsf(n->press-n->target)>=PG_POSITION_EPS||fabsf(n->press_velocity)>=PG_VELOCITY_EPS||fabs(n->display_velocity)>=PG_VELOCITY_EPS||fabs(n->display-_pg_visual_target(n))>=PG_POSITION_EPS||(!(n->flags&PG_PAUSED)&&(n->kind==PG_SPINNER||(n->kind==PG_PROGRESS&&(n->flags&PG_INDETERMINATE)))));
        if(anim&&prefix_count==r->count)prefix_count=i;
        frame=hash_bytes(frame,c,sizeof(*c));if(i<prefix_count)prefix=hash_bytes(prefix,c,sizeof(*c));
    }
    r->stats.draw_calls=0;
    if(!r->frame_valid||r->frame_hash!=frame){
        if(!attach(r,r->optics,w,h))goto end;g->Disable(GL_SCISSOR_TEST);g->ClearColor(0,0,0,0);g->Clear(GL_COLOR_BUFFER_BIT);blend(r);
        int prefix_hit=prefix_count>0&&r->prefix_valid&&r->prefix_hash==prefix;
        size_t begin=0;if(prefix_hit){image(r,r->prefix,1,0,0);r->stats.prefix_hits++;begin=prefix_count;}
        optical_uniforms(r,s);g->Enable(GL_SCISSOR_TEST);
        for(size_t i=begin;i<r->count;i++){
            if(i==prefix_count&&!prefix_hit){g->ActiveTexture(GL_TEXTURE0+2);g->BindTexture(GL_TEXTURE_2D,r->prefix);g->CopyTexSubImage2D(GL_TEXTURE_2D,0,0,0,0,0,w,h);r->prefix_hash=prefix;r->prefix_valid=1;}
            const pg_draw *c=&r->commands[i];
            int left=(int)fmaxf(0,fmaxf(floorf((c->rect.x-12)*sx),ceilf(c->clip.x*sx))),top=(int)fmaxf(0,fmaxf(floorf((c->rect.y-12)*sy),ceilf(c->clip.y*sy)));
            int right=(int)fminf(w,fminf(ceilf((c->rect.x+c->rect.w+12)*sx),floorf((c->clip.x+c->clip.w)*sx))),bottom=(int)fminf(h,fminf(ceilf((c->rect.y+c->rect.h+12)*sy),floorf((c->clip.y+c->clip.h)*sy)));
            if(right<=left||bottom<=top)continue;
            g->Scissor(left,h-bottom,right-left,bottom-top);draw_uniforms(r,s,c);g->DrawArrays(GL_TRIANGLES,0,6);r->stats.draw_calls++;
            if(s->nodes[c->node].kind==PG_PANEL)capture(r,s,c,sx,sy);
        }
        if(prefix_count==r->count&&!prefix_hit){g->ActiveTexture(GL_TEXTURE0+2);g->BindTexture(GL_TEXTURE_2D,r->prefix);g->CopyTexSubImage2D(GL_TEXTURE_2D,0,0,0,0,0,w,h);r->prefix_hash=prefix;r->prefix_valid=1;}
        r->frame_hash=frame;r->frame_valid=1;
    }else r->stats.cache_hits++;
    g->BindFramebuffer(GL_FRAMEBUFFER,target);g->Viewport(0,0,target_w,target_h);g->Disable(GL_SCISSOR_TEST);
    if(!overlay){g->Disable(GL_BLEND);image(r,r->backdrop,0,0,0);}
    blend(r);image(r,r->optics,1,0,0);s->rendered_revision=s->revision;r->stats.frames++;
    r->stats.texture_bytes=((size_t)r->bg_width*r->bg_height+(size_t)r->soft_width*r->soft_height+(size_t)w*h*2+1)*4;r->stats.carrier_count=0;
    for(size_t i=0;i<r->carrier_capacity;i++)if(r->carriers[i].texture){r->stats.carrier_count++;r->stats.texture_bytes+=(size_t)r->carriers[i].capacity_w*r->carriers[i].capacity_h*4;}
    r->error[0]=0;ok=1;
end:restore_state(r,&saved);return ok;
}
const char *pg_gl_error(const pg_gl *r){return r?r->error:"No native renderer";}
void pg_gl_get_stats(const pg_gl *r,pg_gl_stats *out){if(r&&out)*out=r->stats;}
