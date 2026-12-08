#include "demo_font.h"
#include "pg_gl_api.h"
#include "assets/font_data.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

/* This small atlas is confined to the standalone sample. The library delegates
 * real text shaping/IME/accessibility to SG Browser's native text subsystem. */
struct demo_font {pg_gl_api g;GLuint program,texture,vao,vbo;GLint viewport,color;float width,height;int physical_w,physical_h;};
static const demo_glyph *glyph(unsigned cp){
    for(size_t i=0;i<sizeof(demo_glyphs)/sizeof(demo_glyphs[0]);i++)if(demo_glyphs[i].codepoint==cp)return &demo_glyphs[i];
    return &demo_glyphs['?'-32];
}
static unsigned codepoint(const char **cursor){
    const unsigned char *p=(const unsigned char *)*cursor;unsigned cp=*p++,more=0;
    if(cp>=0xF0){cp&=7;more=3;}else if(cp>=0xE0){cp&=15;more=2;}else if(cp>=0xC0){cp&=31;more=1;}
    while(more--&&(*p&0xC0)==0x80)cp=(cp<<6)|(*p++&63);*cursor=(const char *)p;return cp;
}
static GLuint compile(demo_font *f,const char *vs,const char *fs){
    GLuint shaders[2]={0,0},program=0;const char *sources[]={vs,fs};GLint ok;
    for(int i=0;i<2;i++){shaders[i]=f->g.CreateShader(i?GL_FRAGMENT_SHADER:GL_VERTEX_SHADER);f->g.ShaderSource(shaders[i],1,&sources[i],NULL);f->g.CompileShader(shaders[i]);f->g.GetShaderiv(shaders[i],GL_COMPILE_STATUS,&ok);if(!ok)goto end;}
    program=f->g.CreateProgram();for(int i=0;i<2;i++)f->g.AttachShader(program,shaders[i]);f->g.BindAttribLocation(program,0,"aPosition");f->g.BindAttribLocation(program,1,"aUV");f->g.LinkProgram(program);f->g.GetProgramiv(program,GL_LINK_STATUS,&ok);if(!ok){f->g.DeleteProgram(program);program=0;}
end:for(int i=0;i<2;i++)if(shaders[i])f->g.DeleteShader(shaders[i]);return program;
}
demo_font *demo_font_create(pg_gl_loader loader,void *user){
    demo_font *f=calloc(1,sizeof(*f));if(!f)return NULL;
#define LOAD(type,name,args) do{pg_gl_function fn=loader(user,"gl" #name);if(!fn){free(f);return NULL;}memcpy(&f->g.name,&fn,sizeof(f->g.name));}while(0);
    PG_GL_FUNCTIONS(LOAD)
#undef LOAD
    f->program=compile(f,"#version 150\nin vec2 aPosition;in vec2 aUV;uniform vec2 viewport;out vec2 uv;void main(){uv=aUV;gl_Position=vec4(aPosition.x/viewport.x*2.-1.,1.-aPosition.y/viewport.y*2.,0.,1.);}","#version 150\nuniform sampler2D atlas;uniform vec4 color;in vec2 uv;out vec4 outColor;void main(){float a=texture(atlas,uv).r*color.a;outColor=vec4(color.rgb*a,a);}");
    if(!f->program){free(f);return NULL;}f->g.UseProgram(f->program);f->viewport=f->g.GetUniformLocation(f->program,"viewport");f->color=f->g.GetUniformLocation(f->program,"color");f->g.Uniform1i(f->g.GetUniformLocation(f->program,"atlas"),0);
    f->g.GenVertexArrays(1,&f->vao);f->g.BindVertexArray(f->vao);f->g.GenBuffers(1,&f->vbo);f->g.BindBuffer(GL_ARRAY_BUFFER,f->vbo);
    f->g.EnableVertexAttribArray(0);f->g.VertexAttribPointer(0,2,GL_FLOAT,0,4*sizeof(float),NULL);
    f->g.EnableVertexAttribArray(1);f->g.VertexAttribPointer(1,2,GL_FLOAT,0,4*sizeof(float),(void *)(2*sizeof(float)));
    f->g.ActiveTexture(GL_TEXTURE0);f->g.GenTextures(1,&f->texture);f->g.BindTexture(GL_TEXTURE_2D,f->texture);f->g.PixelStorei(GL_UNPACK_ALIGNMENT,1);
    f->g.TexImage2D(GL_TEXTURE_2D,0,GL_R8,DEMO_ATLAS_WIDTH,DEMO_ATLAS_HEIGHT,0,GL_RED,GL_UNSIGNED_BYTE,demo_atlas_pixels);
    f->g.TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MIN_FILTER,GL_LINEAR);f->g.TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_MAG_FILTER,GL_LINEAR);
    f->g.TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_S,GL_CLAMP_TO_EDGE);f->g.TexParameteri(GL_TEXTURE_2D,GL_TEXTURE_WRAP_T,GL_CLAMP_TO_EDGE);return f;
}
void demo_font_destroy(demo_font *f){if(!f)return;f->g.DeleteProgram(f->program);f->g.DeleteTextures(1,&f->texture);f->g.DeleteBuffers(1,&f->vbo);f->g.DeleteVertexArrays(1,&f->vao);free(f);}
void demo_font_begin(demo_font *f,float w,float h,int pw,int ph){
    f->width=w;f->height=h;f->physical_w=pw;f->physical_h=ph;f->g.Viewport(0,0,pw,ph);f->g.Disable(GL_DEPTH_TEST);f->g.Disable(GL_CULL_FACE);f->g.Enable(GL_BLEND);f->g.Enable(GL_SCISSOR_TEST);
    f->g.BlendEquationSeparate(GL_FUNC_ADD,GL_FUNC_ADD);f->g.BlendFuncSeparate(GL_ONE,GL_ONE_MINUS_SRC_ALPHA,GL_ONE,GL_ONE_MINUS_SRC_ALPHA);f->g.UseProgram(f->program);f->g.Uniform2f(f->viewport,w,h);
    f->g.BindVertexArray(f->vao);f->g.BindBuffer(GL_ARRAY_BUFFER,f->vbo);f->g.ActiveTexture(GL_TEXTURE0);f->g.BindTexture(GL_TEXTURE_2D,f->texture);demo_font_clip(f,(pg_rect){0,0,w,h});
}
void demo_font_clip(demo_font *f,pg_rect r){float sx=f->physical_w/f->width,sy=f->physical_h/f->height;int l=(int)ceilf(r.x*sx),t=(int)ceilf(r.y*sy),right=(int)floorf((r.x+r.w)*sx),bottom=(int)floorf((r.y+r.h)*sy);f->g.Scissor(l,f->physical_h-bottom,right>l?right-l:0,bottom>t?bottom-t:0);}
static void quad(demo_font *f,float x,float y,float w,float h,float u0,float v0,float u1,float v1){
    float vertices[]={x,y,u0,v0,x+w,y,u1,v0,x,y+h,u0,v1,x,y+h,u0,v1,x+w,y,u1,v0,x+w,y+h,u1,v1};
    f->g.BufferData(GL_ARRAY_BUFFER,sizeof(vertices),vertices,GL_DYNAMIC_DRAW);f->g.DrawArrays(GL_TRIANGLES,0,6);
}
float demo_font_width(const char *text,float scale){float width=0;const char *p=text?text:"";while(*p)width+=glyph(codepoint(&p))->advance*scale;return width;}
void demo_font_text(demo_font *f,const char *text,float x,float baseline,float scale,float alpha){
    f->g.Uniform4f(f->color,.97f,.98f,1,alpha);const char *p=text?text:"";
    while(*p){const demo_glyph *g=glyph(codepoint(&p));quad(f,x-2*scale,baseline-29*scale,32*scale,40*scale,(float)g->x/DEMO_ATLAS_WIDTH,(float)g->y/DEMO_ATLAS_HEIGHT,(float)(g->x+32)/DEMO_ATLAS_WIDTH,(float)(g->y+40)/DEMO_ATLAS_HEIGHT);x+=g->advance*scale;}
}
void demo_font_rect(demo_font *f,pg_rect rect,float red,float green,float blue,float alpha){f->g.Uniform4f(f->color,red,green,blue,alpha);float u=(DEMO_ATLAS_WIDTH-.5f)/DEMO_ATLAS_WIDTH,v=(DEMO_ATLAS_HEIGHT-.5f)/DEMO_ATLAS_HEIGHT;quad(f,rect.x,rect.y,rect.w,rect.h,u,v,u,v);}
static void line(demo_font *f,float x1,float y1,float x2,float y2,float width,float alpha){
    float dx=x2-x1,dy=y2-y1,length=sqrtf(dx*dx+dy*dy);if(length<.1f)return;float nx=-dy/length*width*.5f,ny=dx/length*width*.5f;
    float u=(DEMO_ATLAS_WIDTH-.5f)/DEMO_ATLAS_WIDTH,v=(DEMO_ATLAS_HEIGHT-.5f)/DEMO_ATLAS_HEIGHT;
    float vertices[]={x1+nx,y1+ny,u,v,x2+nx,y2+ny,u,v,x1-nx,y1-ny,u,v,x1-nx,y1-ny,u,v,x2+nx,y2+ny,u,v,x2-nx,y2-ny,u,v};
    f->g.Uniform4f(f->color,.97f,.98f,1,alpha);f->g.BufferData(GL_ARRAY_BUFFER,sizeof(vertices),vertices,GL_DYNAMIC_DRAW);f->g.DrawArrays(GL_TRIANGLES,0,6);
}
static void focus_ring(demo_font *f,pg_rect b,float a){
    demo_font_rect(f,(pg_rect){b.x+12,b.y+2,b.w-24,1},.8f,.9f,1,a);demo_font_rect(f,(pg_rect){b.x+12,b.y+b.h-3,b.w-24,1},.8f,.9f,1,a);
}
void demo_font_draw_control(void *user,const pg_content *c){
    demo_font *f=user;pg_rect b=c->rect;demo_font_clip(f,c->clip);float a=(c->flags&PG_DISABLED)?.45f:1;
    float baseline=b.y+b.h*.5f+8,scale=.86f;
    if(c->kind==PG_PANEL){demo_font_text(f,c->label,b.x+28,b.y+39,1.05f,a);return;}
    if(c->focused&&c->kind!=PG_PANEL)focus_ring(f,b,.72f*a);
    if(c->kind==PG_BUTTON){float width=demo_font_width(c->label,scale);demo_font_text(f,c->label,b.x+(b.w-width)*.5f,baseline,scale,a);}
    else if(c->kind==PG_CHECKBOX||c->kind==PG_RADIO){
        demo_font_text(f,c->label,b.x+39,baseline,.80f,a);
        if(c->flags&PG_CHECKED){if(c->kind==PG_CHECKBOX){line(f,b.x+9,b.y+b.h*.5f,b.x+14,b.y+b.h*.5f+5,2,a);line(f,b.x+14,b.y+b.h*.5f+5,b.x+23,b.y+b.h*.5f-6,2,a);}else demo_font_text(f,"•",b.x+10,baseline,.8f,a);}
    }else if(c->kind==PG_TOGGLE){demo_font_text(f,c->label,b.x+73,baseline,.8f,a);}
    else if(c->kind==PG_SEGMENTED){
        const char *p=c->label;float w=b.w/fmaxf(1,c->segment_count);unsigned i=0;
        while(*p&&i<c->segment_count){const char *end=strchr(p,'|');size_t len=end?(size_t)(end-p):strlen(p);char text[160];if(len>=sizeof(text))len=sizeof(text)-1;memcpy(text,p,len);text[len]=0;float width=demo_font_width(text,.76f);demo_font_text(f,text,b.x+i*w+(w-width)*.5f,baseline,.76f,a*(c->value==i?1:.7f));i++;if(!end)break;p=end+1;}
    }else if(c->kind==PG_FIELD){
        const char *text=*c->text?c->text:c->label;char masked[1024];
        if((c->flags&PG_PASSWORD)&&*c->text){const char *p=c->text;size_t n=0;while(*p&&n<sizeof(masked)-1){codepoint(&p);masked[n++]='*';}masked[n]=0;text=masked;}
        float x=b.x+16;pg_rect field_clip={fmaxf(c->clip.x,b.x+12),c->clip.y,fminf(c->clip.w,b.w-24),c->clip.h};demo_font_clip(f,field_clip);
        if(c->focused&&*c->text){
            size_t before=c->caret,anchor=c->anchor;char prefix[2048];if(before>=sizeof(prefix))before=sizeof(prefix)-1;memcpy(prefix,c->text,before);prefix[before]=0;float caret=demo_font_width(prefix,.78f);
            if(anchor>=sizeof(prefix))anchor=sizeof(prefix)-1;memcpy(prefix,c->text,anchor);prefix[anchor]=0;float start=demo_font_width(prefix,.78f);
            if(caret>b.w-42)x-=caret-(b.w-42);
            if(c->caret!=c->anchor)demo_font_rect(f,(pg_rect){x+fminf(start,caret),b.y+11,fabsf(caret-start),b.h-22},.46f,.72f,.9f,.35f);
            demo_font_rect(f,(pg_rect){x+caret,b.y+12,1,b.h-24},.95f,.98f,1,a);
        }else if(c->focused)demo_font_rect(f,(pg_rect){x,b.y+12,1,b.h-24},.95f,.98f,1,a);
        demo_font_text(f,text,x,baseline,.78f,*c->text?a:a*.6f);
    }
}
