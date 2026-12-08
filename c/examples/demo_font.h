#ifndef PG_DEMO_FONT_H
#define PG_DEMO_FONT_H
#include "prismglass.h"
typedef struct demo_font demo_font;
demo_font *demo_font_create(pg_gl_loader loader,void *user);
void demo_font_destroy(demo_font *font);
void demo_font_begin(demo_font *font,float logical_width,float logical_height,int physical_width,int physical_height);
void demo_font_clip(demo_font *font,pg_rect rect);
void demo_font_text(demo_font *font,const char *utf8,float x,float baseline,float scale,float alpha);
float demo_font_width(const char *utf8,float scale);
void demo_font_rect(demo_font *font,pg_rect rect,float red,float green,float blue,float alpha);
void demo_font_draw_control(void *font,const pg_content *content);
#endif
