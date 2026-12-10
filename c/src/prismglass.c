#include "pg_internal.h"
#include "pg_dynamics.h"
#include "prism_material_defaults.h"
#include <math.h>
#include <float.h>
#include <stdlib.h>
#include <string.h>

static float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }
static int valid_rect(pg_rect r) {
    return isfinite(r.x) && isfinite(r.y) && isfinite(r.w) && isfinite(r.h) && r.w >= 0 && r.h >= 0;
}
int _pg_rect_contains(pg_rect r, float x, float y) {
    return x >= r.x && y >= r.y && x < r.x + r.w && y < r.y + r.h;
}
pg_rect _pg_intersect(pg_rect a, pg_rect b) {
    float x = fmaxf(a.x, b.x), y = fmaxf(a.y, b.y);
    pg_rect r = {x, y, fmaxf(0, fminf(a.x+a.w, b.x+b.w)-x), fmaxf(0, fminf(a.y+a.h, b.y+b.h)-y)};
    return r;
}
static int utf8_valid(const char *s) {
    const unsigned char *p = (const unsigned char *)(s ? s : "");
    size_t n = 0;
    while (*p) {
        uint32_t code; unsigned more;
        if (*p < 0x80) { p++; if (++n > PG_MAX_TEXT) return 0; continue; }
        if (*p >= 0xC2 && *p <= 0xDF) { code = *p & 31; more = 1; }
        else if (*p >= 0xE0 && *p <= 0xEF) { code = *p & 15; more = 2; }
        else if (*p >= 0xF0 && *p <= 0xF4) { code = *p & 7; more = 3; }
        else return 0;
        unsigned length = more + 1; p++;
        while (more--) { if ((*p & 0xC0) != 0x80) return 0; code = (code << 6) | (*p++ & 63); }
        if ((length == 2 && code < 0x80) || (length == 3 && code < 0x800) ||
            (length == 4 && code < 0x10000) || (code >= 0xD800 && code <= 0xDFFF) || code > 0x10FFFF) return 0;
        n += length; if (n > PG_MAX_TEXT) return 0;
    }
    return 1;
}
static char *copy_text(const char *s) {
    if (!s) s = "";
    if (!utf8_valid(s)) return NULL;
    size_t n = strlen(s) + 1; char *v = (char *)malloc(n);
    if (v) memcpy(v, s, n); return v;
}
static size_t boundary(const char *s, size_t at) {
    size_t length = strlen(s); if (at > length) at = length;
    while (at && (((unsigned char)s[at] & 0xC0) == 0x80)) at--;
    return at;
}
static size_t previous(const char *s, size_t at) { return at ? boundary(s, at-1) : 0; }
static size_t following(const char *s, size_t at) {
    if (!s[at]) return at;
    at++; while (((unsigned char)s[at] & 0xC0) == 0x80) at++; return at;
}

pg_id _pg_id(const pg_scene *s, uint32_t i) { return ((uint64_t)s->nodes[i].generation << 32) | ((uint64_t)i + 1); }
pg_node *_pg_node(pg_scene *s, pg_id id) {
    uint32_t i = (uint32_t)id - 1;
    if (!s || !id || i >= s->count) return NULL;
    pg_node *n = &s->nodes[i];
    return n->alive && n->generation == (uint32_t)(id >> 32) ? n : NULL;
}
const pg_node *_pg_cnode(const pg_scene *s, pg_id id) { return _pg_node((pg_scene *)s, id); }
static void dirty(pg_scene *s, int geometry) {
    s->revision++; if (geometry) s->geometry_dirty = 1;
    if (s->host.invalidate && !s->in_callback) {
        s->in_callback++; s->host.invalidate(s->host.user, (pg_rect){0,0,s->width,s->height}); s->in_callback--;
    }
}
static void action(pg_scene *s, pg_id id, pg_action event) {
    if (s->host.action) { s->in_callback++; s->host.action(s->host.user, id, event); s->in_callback--; }
}
double _pg_visual_target(const pg_node *n) {
    if(n->kind==PG_SEGMENTED)return n->segment_dragging?n->segment_preview:n->value;
    double span=(double)n->maximum-(double)n->minimum;
    return span>0?pg_clamp(((double)n->value-n->minimum)/span,0,1):0;
}
static int animated_value(const pg_node *n) {
    return n->kind==PG_TOGGLE||n->kind==PG_CHECKBOX||n->kind==PG_RADIO||n->kind==PG_SEGMENTED||n->kind==PG_PROGRESS;
}
static void sync_value(pg_scene *s,pg_node *n) {
    if(s->reduced_motion||!n->visible||!animated_value(n)){n->display=_pg_visual_target(n);n->display_velocity=0;}
}
static int radio_exclusive(pg_scene *s,pg_node *selected) {
    int changed=0;
    if(selected->kind!=PG_RADIO || !(selected->flags&PG_CHECKED))return 0;
    for(uint32_t i=0;i<s->count;i++){
        pg_node *other=&s->nodes[i];
        if(other!=selected && other->alive && other->kind==PG_RADIO && other->parent==selected->parent && other->group==selected->group && (other->flags&PG_CHECKED)){
            other->value=0;other->flags&=~PG_CHECKED;sync_value(s,other);changed=1;action(s,_pg_id(s,i),PG_CHANGED);
        }
    }
    return changed;
}
static int focusable(const pg_node *n) { return n->kind != PG_PANEL && n->kind != PG_PROGRESS && n->kind != PG_SPINNER; }
static int alive_visible(const pg_node *n) { return n && n->visible && !n->disabled && focusable(n); }
static int cancel_press(pg_node *n) {
    if(!n)return 0;int changed=n->target!=0||n->press!=0||n->press_velocity!=0;
    if(n->segment_dragging){
        n->segment_dragging=0;n->display=n->value;n->display_velocity=0;changed=1;
    }
    n->target=n->press=n->press_velocity=0;n->phase=0;return changed;
}
/* Reconcile only when there is an active input owner. Bulk layout with no
   active owner retains lazy geometry collection. Never call host from getters. */
static void reconcile_geometry(pg_scene *s) {
    if(!s->focus&&!s->capture&&!s->key_capture)return;
    _pg_collect(s);
    if(s->focus&&!alive_visible(_pg_node(s,s->focus)))pg_scene_set_focus(s,0);
}
static void cancel_captures(pg_scene *s) {
    int changed=cancel_press(_pg_node(s,s->capture));
    changed|=cancel_press(_pg_node(s,s->key_capture));
    s->capture=s->key_capture=0;s->capture_key=0;
    if(changed)dirty(s,0);
}

pg_scene *pg_scene_create(const pg_host *host) {
    if (host && host->abi_version != PG_ABI_VERSION) return NULL;
    pg_scene *s = (pg_scene *)calloc(1, sizeof(*s)); if (!s) return NULL;
    if (host) s->host = *host;
    s->first=s->last=PG_NONE; s->width=900; s->height=720;
    s->refraction=PG_DEFAULT_REFRACTION; s->dispersion=PG_DEFAULT_DISPERSION;
    s->roughness=PG_DEFAULT_ROUGHNESS; s->depth=PG_DEFAULT_DEPTH;
    s->quality=PG_BALANCED; s->geometry_dirty=1; s->revision=1;
    return s;
}
void pg_scene_destroy(pg_scene *s) {
    if (!s || s->in_callback) return;
    for (uint32_t i=0; i<s->count; i++) { free(s->nodes[i].label); free(s->nodes[i].text); free(s->nodes[i].profile); }
    free(s->nodes); free(s->visible); free(s);
}
void pg_scene_resize(pg_scene *s, float w, float h) {
    if (!s || s->in_callback || !isfinite(w) || !isfinite(h) || w <= 0 || h <= 0) return;
    if (s->width != w || s->height != h) { s->width=w; s->height=h; dirty(s,1); reconcile_geometry(s); }
}
void pg_scene_set_appearance(pg_scene *s, int dark, int paper, pg_quality quality) {
    if (!s || s->in_callback || quality < PG_BALANCED || quality > PG_ECO) return;
    dark=!!dark; paper=!!paper;
    if (s->dark!=dark || s->paper!=paper || s->quality!=quality) { s->dark=dark; s->paper=paper; s->quality=quality; dirty(s,0); }
}
void pg_scene_set_material(pg_scene *s, float r, float d, float rough, float depth) {
    if (!s || s->in_callback || !isfinite(r) || !isfinite(d) || !isfinite(rough) || !isfinite(depth)) return;
    s->refraction=clampf(r,1.001f,2.5f); s->dispersion=clampf(d,0,2); s->roughness=clampf(rough,0,1); s->depth=clampf(depth,.05f,3); dirty(s,0);
}
void pg_scene_set_reduced_motion(pg_scene *s, int enabled) {
    if (!s || s->in_callback || s->reduced_motion==!!enabled) return; s->reduced_motion=!!enabled;
    if (enabled) for (uint32_t i=0; i<s->count; i++) { s->nodes[i].press=s->nodes[i].target; s->nodes[i].press_velocity=0; s->nodes[i].display=_pg_visual_target(&s->nodes[i]);s->nodes[i].display_velocity=0; }
    dirty(s,0);
}

pg_id pg_control_create(pg_scene *s, const pg_control_desc *d) {
    if (!s || !d || s->in_callback || d->kind < PG_PANEL || d->kind > PG_SPINNER || !valid_rect(d->rect)) return 0;
    if (!isfinite(d->value) || !isfinite(d->minimum) || !isfinite(d->maximum) || !isfinite(d->step) || !isfinite(d->radius) || !isfinite(d->volume)) return 0;
    if (d->volume != 0 && (d->volume < .5f || d->volume > 1.5f)) return 0;
    pg_node *parent = _pg_node(s,d->parent);
    if (d->parent && !parent) return 0;
    unsigned depth=parent ? parent->depth+1 : 0; if (depth >= PG_MAX_DEPTH) return 0;
    char *label=copy_text(d->label), *text=copy_text(d->text), *profile=d->profile ? copy_text(d->profile) : NULL;
    if (!label || !text || (d->profile && !profile)) { free(label); free(text); free(profile); return 0; }
    uint32_t i=0; while (i<s->count && s->nodes[i].alive) i++;
    if (i == s->count) {
        if (s->count == s->capacity) {
            uint32_t capacity=s->capacity ? s->capacity*2 : 32;
            pg_node *nodes=(pg_node *)realloc(s->nodes,(size_t)capacity*sizeof(*nodes));
            if (!nodes) { free(label); free(text); free(profile); return 0; }
            memset(nodes+s->capacity,0,(capacity-s->capacity)*sizeof(*nodes)); s->nodes=nodes; s->capacity=capacity;
        }
        s->count++;
    }
    uint32_t generation=s->nodes[i].generation; if (!generation) generation=1;
    pg_node *n=&s->nodes[i]; memset(n,0,sizeof(*n)); n->generation=generation; n->alive=1; n->depth=depth;
    n->parent=d->parent ? (uint32_t)d->parent-1 : PG_NONE; n->first=n->last=n->next=n->prev=PG_NONE;
    n->kind=d->kind; n->rect=d->rect; n->label=label; n->text=text; n->profile=profile; n->flags=d->flags;
    n->group=d->group; n->minimum=d->minimum; n->maximum=d->maximum>d->minimum ? d->maximum : d->minimum+1;
    if(n->maximum<=n->minimum){
        if(n->minimum<FLT_MAX)n->maximum=nextafterf(n->minimum,INFINITY);
        else n->minimum=nextafterf(n->maximum,-INFINITY);
    }
    n->step=d->step>0 ? d->step : (float)(((double)n->maximum-n->minimum)/100.);
    n->value=clampf(d->value,n->minimum,n->maximum); n->material=d->material; n->radius=d->radius;
    n->volume=d->volume==0 ? 1 : d->volume;
    n->caret=n->anchor=strlen(text); n->touch_x=n->touch_y=.5f;
    n->segment_count=d->segment_count;
    if (!n->segment_count) { n->segment_count=1; for (const char *p=label; *p; p++) if (*p=='|') n->segment_count++; }
    if (n->kind==PG_SEGMENTED) { n->minimum=0; n->maximum=(float)(n->segment_count-1); n->step=1; n->value=clampf(roundf(d->value),0,n->maximum); }
    if (n->kind==PG_TOGGLE || n->kind==PG_CHECKBOX || n->kind==PG_RADIO) { n->minimum=0;n->maximum=1;n->step=1;n->value=(d->flags & PG_CHECKED) ? 1 : 0; }
    n->display=_pg_visual_target(n);
    parent=n->parent!=PG_NONE ? &s->nodes[n->parent] : NULL;
    uint32_t *first=parent ? &parent->first : &s->first, *last=parent ? &parent->last : &s->last;
    if (*last!=PG_NONE) { n->prev=*last; s->nodes[*last].next=i; } else *first=i;
    *last=i; s->live++; radio_exclusive(s,n);dirty(s,1); return _pg_id(s,i);
}
static void remove_branch(pg_scene *s, uint32_t i) {
    pg_node *n=&s->nodes[i];
    uint32_t child=n->first;
    while (child!=PG_NONE) { uint32_t next=s->nodes[child].next; remove_branch(s,child); child=next; }
    pg_id id=_pg_id(s,i);
    if (s->focus==id) s->focus=0;
    if (s->capture==id) s->capture=0;
    if (s->key_capture==id) {s->key_capture=0;s->capture_key=0;}
    free(n->label); free(n->text); free(n->profile); n->label=n->text=n->profile=NULL;
    n->alive=0; n->generation++; if (!n->generation) n->generation=1; s->live--;
}
int pg_control_remove(pg_scene *s, pg_id id) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback) return 0;
    uint32_t i=(uint32_t)id-1, parent=n->parent;
    uint32_t *first=parent!=PG_NONE ? &s->nodes[parent].first : &s->first;
    uint32_t *last=parent!=PG_NONE ? &s->nodes[parent].last : &s->last;
    if (n->prev!=PG_NONE) s->nodes[n->prev].next=n->next; else *first=n->next;
    if (n->next!=PG_NONE) s->nodes[n->next].prev=n->prev; else *last=n->prev;
    pg_id focused=s->focus; remove_branch(s,i);
    if (focused && !s->focus && s->host.focus) { s->in_callback++; s->host.focus(s->host.user,0,(pg_rect){0},0); s->in_callback--; }
    dirty(s,1); return 1;
}
static int append_visible(pg_scene *s, uint32_t i) {
    if (s->visible_count == s->visible_capacity) {
        size_t cap=s->visible_capacity ? s->visible_capacity*2 : 32;
        uint32_t *p=(uint32_t *)realloc(s->visible,cap*sizeof(*p)); if (!p) return 0;
        s->visible=p; s->visible_capacity=cap;
    }
    s->visible[s->visible_count++]=i; return 1;
}
static void collect_branch(pg_scene *s, uint32_t i, float x, float y, pg_rect clip, int hidden, int disabled) {
    pg_node *n=&s->nodes[i]; n->absolute=(pg_rect){x+n->rect.x,y+n->rect.y,n->rect.w,n->rect.h};
    n->clip=_pg_intersect(clip,n->absolute); hidden=hidden || !!(n->flags&PG_HIDDEN);
    n->disabled=disabled || !!(n->flags&PG_DISABLED);
    n->visible=!hidden && n->clip.w>0 && n->clip.h>0;
    if (n->visible) append_visible(s,i);
    else {cancel_press(n);n->hovered=0;n->display=_pg_visual_target(n);n->display_velocity=0;}
    if(n->disabled){cancel_press(n);n->hovered=0;}
    for (uint32_t c=n->first; c!=PG_NONE; c=s->nodes[c].next)
        collect_branch(s,c,n->absolute.x,n->absolute.y,n->clip,hidden,n->disabled);
}
void _pg_collect(pg_scene *s) {
    if (!s->geometry_dirty) return;
    s->visible_count=0;
    for (uint32_t i=s->first; i!=PG_NONE; i=s->nodes[i].next) collect_branch(s,i,0,0,(pg_rect){0,0,s->width,s->height},0,0);
    s->geometry_dirty=0;
    pg_node *captured=_pg_node(s,s->capture),*keyed=_pg_node(s,s->key_capture);
    if(captured&&!alive_visible(captured))s->capture=0;
    if(keyed&&!alive_visible(keyed)){s->key_capture=0;s->capture_key=0;}
}
void _pg_content(const pg_scene *s, uint32_t i, pg_content *out) {
    const pg_node *n=&s->nodes[i]; memset(out,0,sizeof(*out));
    out->id=_pg_id(s,i); out->kind=n->kind; out->rect=n->absolute; out->clip=n->clip;
    out->label=n->label; out->text=n->text; out->flags=n->flags | (n->disabled ? PG_DISABLED : 0);
    out->value=n->value; out->minimum=n->minimum; out->maximum=n->maximum;
    out->caret=n->caret; out->anchor=n->anchor; out->segment_count=n->segment_count;
    out->focused=s->focus==out->id; out->hovered=n->hovered; out->pressed=n->target>0; out->dark=s->dark;
}
int pg_control_get(const pg_scene *s, pg_id id, pg_content *out) {
    if (!_pg_cnode(s,id) || !out) return 0;
    _pg_collect((pg_scene *)s); _pg_content(s,(uint32_t)id-1,out); return 1;
}
int pg_control_get_motion(const pg_scene *s,pg_id id,double *display,double *press,double *phase){
    const pg_node *n=_pg_cnode(s,id);if(!n)return 0;
    if(display)*display=n->display;if(press)*press=n->press;if(phase)*phase=n->continuous_phase;return 1;
}
void pg_scene_visit_content(pg_scene *s, void *user, void (*draw)(void *,const pg_content *)) {
    if (!s || !draw) return; _pg_collect(s); s->in_callback++;
    for (size_t i=0; i<s->visible_count; i++) { pg_content content; _pg_content(s,s->visible[i],&content); draw(user,&content); }
    s->in_callback--;
}
int pg_control_set_rect(pg_scene *s, pg_id id, pg_rect rect) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback || !valid_rect(rect)) return 0;
    if (memcmp(&n->rect,&rect,sizeof(rect))) { n->rect=rect; dirty(s,1); reconcile_geometry(s); } return 1;
}
int pg_control_set_value(pg_scene *s, pg_id id, float value) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback || !isfinite(value)) return 0;
    value=clampf(value,n->minimum,n->maximum);
    if (n->kind==PG_TOGGLE || n->kind==PG_CHECKBOX || n->kind==PG_RADIO) value=value>=.5f ? 1 : 0;
    if (n->kind==PG_SEGMENTED) value=roundf(value);
    if (n->value==value) {if(radio_exclusive(s,n))dirty(s,0);return 1;} _pg_collect(s);n->value=value;sync_value(s,n);
    if (n->kind==PG_TOGGLE || n->kind==PG_CHECKBOX || n->kind==PG_RADIO) {
        if (value) n->flags|=PG_CHECKED; else n->flags&=~PG_CHECKED;
        radio_exclusive(s,n);
    }
    dirty(s,0); action(s,id,PG_CHANGED); return 1;
}
int pg_control_set_volume(pg_scene *s, pg_id id, float volume) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback || !isfinite(volume) || volume < .5f || volume > 1.5f) return 0;
    if (n->volume != volume) { n->volume=volume; dirty(s,0); } return 1;
}
int pg_control_set_flags(pg_scene *s, pg_id id, uint32_t flags) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback) return 0;
    if(n->flags==flags)return 1;
    _pg_collect(s);uint32_t old_flags=n->flags;
    n->flags=flags;
    if(n->kind==PG_PROGRESS&&((old_flags^flags)&PG_INDETERMINATE))n->continuous_phase=0;
    if (n->kind==PG_TOGGLE || n->kind==PG_CHECKBOX || n->kind==PG_RADIO) {n->value=!!(flags&PG_CHECKED);sync_value(s,n);}
    radio_exclusive(s,n);
    dirty(s,1); _pg_collect(s);
    pg_node *focused=_pg_node(s,s->focus); if (focused && !alive_visible(focused)) pg_scene_set_focus(s,0);
    if(s->focus==id && n->kind==PG_FIELD && ((old_flags^flags)&PG_READ_ONLY) && s->host.focus){
        s->in_callback++;s->host.focus(s->host.user,id,n->absolute,!(flags&PG_READ_ONLY));s->in_callback--;
    }
    return 1;
}
static int set_string(pg_scene *s, pg_id id, const char *value, int text) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback) return 0;
    char *copy=copy_text(value); if (!copy) return 0;
    char **slot=text ? &n->text : &n->label;
    if (!strcmp(*slot,copy)) { free(copy); return 1; }
    free(*slot); *slot=copy;
    if (text) n->caret=n->anchor=strlen(copy);
    dirty(s,0); if (text) action(s,id,PG_CHANGED); return 1;
}
int pg_control_set_label(pg_scene *s, pg_id id, const char *v) { return set_string(s,id,v,0); }
int pg_control_set_text(pg_scene *s, pg_id id, const char *v) { return set_string(s,id,v,1); }
int pg_control_select(pg_scene *s, pg_id id, size_t anchor, size_t caret) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback || n->kind!=PG_FIELD) return 0;
    n->anchor=boundary(n->text,anchor); n->caret=boundary(n->text,caret); dirty(s,0); return 1;
}
int pg_control_replace_selection(pg_scene *s, pg_id id, const char *text) {
    pg_node *n=_pg_node(s,id); if (!n || s->in_callback || n->kind!=PG_FIELD || (n->flags&PG_READ_ONLY) || !utf8_valid(text)) return 0;
    if (!text) text="";
    size_t a=n->anchor<n->caret ? n->anchor : n->caret, b=n->anchor>n->caret ? n->anchor : n->caret;
    size_t add=strlen(text), old=strlen(n->text), length=old-(b-a)+add;
    if (length>PG_MAX_TEXT) return 0;
    char *v=(char *)malloc(length+1); if (!v) return 0;
    memcpy(v,n->text,a); memcpy(v+a,text,add); memcpy(v+a+add,n->text+b,old-b+1);
    free(n->text); n->text=v; n->anchor=n->caret=a+add; dirty(s,0); action(s,id,PG_CHANGED); return 1;
}

pg_id pg_scene_focus(const pg_scene *s) { return s ? s->focus : 0; }
int pg_scene_set_focus(pg_scene *s, pg_id id) {
    if (!s || s->in_callback) return 0; _pg_collect(s);
    pg_node *n=_pg_node(s,id); if (id && !alive_visible(n)) return 0;
    if (s->focus==id) return 1;
    /* A keyboard press belongs to the focused control that began it. Tab,
       disable and hide must cancel it instead of leaving an orphan capture. */
    pg_node *key_pressed=_pg_node(s,s->key_capture);
    cancel_press(key_pressed);
    s->key_capture=0;s->capture_key=0;
    if(s->capture && s->capture!=id){cancel_press(_pg_node(s,s->capture));s->capture=0;}
    pg_id old=s->focus; s->focus=id;
    if (old) action(s,old,PG_BLURRED);
    if (id) action(s,id,PG_FOCUSED);
    if (s->host.focus) { s->in_callback++; s->host.focus(s->host.user,id,n ? n->absolute : (pg_rect){0},n && n->kind==PG_FIELD && !(n->flags&PG_READ_ONLY)); s->in_callback--; }
    dirty(s,0); return 1;
}
static pg_id hit_test(pg_scene *s, float x, float y) {
    for (size_t j=s->visible_count; j>0; j--) {
        uint32_t i=s->visible[j-1]; pg_node *n=&s->nodes[i];
        if (alive_visible(n) && _pg_rect_contains(n->clip,x,y)) return _pg_id(s,i);
    }
    return 0;
}
static void set_press(pg_scene *s, pg_node *n, float target) {
    if (!n || n->target==target) return;
    if(target==0 && n->target>0 && !s->reduced_motion && n->press<PG_TAP_FLOOR){n->press=PG_TAP_FLOOR;n->press_velocity=0;}
    n->phase=0;n->target=target;
    if (s->reduced_motion) { n->press=target; n->press_velocity=0; } dirty(s,0);
}
static void slide_pointer(pg_scene *s, pg_id id, float x) {
    pg_node *n=_pg_node(s,id); if (!n) return;
    float t=clampf((x-n->absolute.x-13)/fmaxf(1,n->absolute.w-26),0,1);
    double span=(double)n->maximum-n->minimum;
    double value=n->minimum+(double)t*span;
    if(t<=0)value=n->minimum;else if(t>=1)value=n->maximum;
    else if(n->step>0)value=n->minimum+round((value-n->minimum)/n->step)*n->step;
    pg_control_set_value(s,id,(float)pg_clamp(value,n->minimum,n->maximum));
}
static void move_segment(pg_scene *s, pg_node *n, float x, float y, int over_control) {
    double relative=(double)x-n->absolute.x;
    double width=n->absolute.w;
    double dx=fabs(relative-n->touch_x*width);
    double dy=fabs((double)y-n->absolute.y-n->touch_y*n->absolute.h);
    if(!n->segment_dragging && dy>fmax(8,dx)){
        cancel_captures(s);
        return;
    }
    if(width<=0 || (!n->segment_dragging && dx<=6)){
        set_press(s,n,over_control ? 1 : 0);
        return;
    }
    double preview=pg_clamp(relative/width*n->segment_count-.5,0,n->maximum);
    if(!n->segment_dragging || n->segment_preview!=preview){
        n->segment_dragging=1;n->segment_preview=preview;
        sync_value(s,n);dirty(s,0);
    }
    set_press(s,n,1);
}
static void activate(pg_scene *s, pg_id id, float x) {
    pg_node *n=_pg_node(s,id); if (!alive_visible(n)) return;
    if (n->kind==PG_TOGGLE || n->kind==PG_CHECKBOX) pg_control_set_value(s,id,1-n->value);
    else if (n->kind==PG_RADIO) pg_control_set_value(s,id,1);
    else if (n->kind==PG_SEGMENTED) {
        double at=pg_clamp(((double)x-n->absolute.x)/fmaxf(n->absolute.w,1),0,1);
        pg_control_set_value(s,id,(float)floor(at*n->segment_count));
    }
    if (n->kind!=PG_SLIDER && n->kind!=PG_FIELD) action(s,id,PG_ACTIVATED);
}
static int tab_focus(pg_scene *s, int backwards) {
    size_t count=s->visible_count; if (!count) return 0;
    size_t start=backwards ? 0 : count-1;
    for (size_t i=0; i<count; i++) if (_pg_id(s,s->visible[i])==s->focus) { start=i; break; }
    for (size_t step=1; step<=count; step++) {
        size_t j=backwards ? (start+count-(step%count))%count : (start+step)%count;
        uint32_t i=s->visible[j]; if (alive_visible(&s->nodes[i])) return pg_scene_set_focus(s,_pg_id(s,i));
    }
    return 0;
}
int pg_scene_event(pg_scene *s, const pg_event *e) {
    if (!s || !e || s->in_callback || e->kind<PG_POINTER_DOWN || e->kind>PG_FOCUS_LOST) return 0; _pg_collect(s);
    if (e->kind==PG_POINTER_CANCEL || e->kind==PG_FOCUS_LOST) {
        cancel_captures(s);if(e->kind==PG_FOCUS_LOST)pg_scene_set_focus(s,0);return 1;
    }
    if (e->kind<=PG_POINTER_UP) {
        if (!isfinite(e->x) || !isfinite(e->y)) return 0;
        pg_id hit=hit_test(s,e->x,e->y);
        if (e->kind==PG_POINTER_MOVE) {
            int changed=0;
            for (size_t j=0; j<s->visible_count; j++) { uint32_t i=s->visible[j]; pg_node *n=&s->nodes[i]; int h=_pg_id(s,i)==hit; if (n->hovered!=h) { n->hovered=h; changed=1; } }
            pg_node *n=_pg_node(s,s->capture);
            if (n && n->kind==PG_SLIDER) slide_pointer(s,s->capture,e->x);
            else if (alive_visible(n) && n->kind==PG_SEGMENTED) move_segment(s,n,e->x,e->y,hit==s->capture);
            else if (n) set_press(s,n,hit==s->capture ? 1 : 0);
            if (changed) dirty(s,0); return hit || s->capture;
        }
        if (e->button!=1) return 0;
        if (e->kind==PG_POINTER_DOWN) {
            if (!hit) { cancel_captures(s);pg_scene_set_focus(s,0);return 0; }
            if(s->capture==hit)return 1;
            cancel_captures(s);
            pg_scene_set_focus(s,hit);s->capture=hit; pg_node *n=_pg_node(s,hit);
            n->touch_x=clampf((e->x-n->absolute.x)/fmaxf(1,n->absolute.w),0,1); n->touch_y=clampf((e->y-n->absolute.y)/fmaxf(1,n->absolute.h),0,1);
            set_press(s,n,1); if (n->kind==PG_SLIDER) slide_pointer(s,hit,e->x); return 1;
        }
        pg_id captured=s->capture; pg_node *n=_pg_node(s,captured);
        if(alive_visible(n)&&n->kind==PG_SLIDER)slide_pointer(s,captured,e->x);
        int dragged=alive_visible(n)&&n->segment_dragging;
        if(n)n->segment_dragging=0;
        s->capture=0; set_press(s,n,0);
        if(captured&&(captured==hit||dragged))activate(s,captured,e->x);
        if(dragged)sync_value(s,n);
        return captured!=0;
    }
    if (e->kind==PG_KEY_DOWN && e->key==PG_KEY_TAB) return tab_focus(s,!!(e->modifiers&PG_MOD_SHIFT));
    pg_node *n=_pg_node(s,s->focus); if (!alive_visible(n)) return 0;
    pg_id id=s->focus;
    if (e->kind==PG_TEXT_COMMIT) return n->kind==PG_FIELD ? pg_control_replace_selection(s,id,e->text) : 0;
    if (e->kind==PG_KEY_UP) {
        if (s->key_capture==id && e->key==s->capture_key) {
            s->key_capture=0;s->capture_key=0; set_press(s,n,0); activate(s,id,n->absolute.x+(n->value+.5f)*n->absolute.w/fmaxf(1,n->segment_count)); return 1;
        }
        return 0;
    }
    if (e->kind!=PG_KEY_DOWN) return 0;
    if (e->key==PG_KEY_ESCAPE) {cancel_captures(s);return 1;}
    if (n->kind==PG_FIELD) {
        if (e->key==PG_KEY_ENTER) { action(s,id,PG_SUBMITTED); return 1; }
        if ((e->modifiers&(PG_MOD_CONTROL|PG_MOD_META)) && (e->key=='a' || e->key=='A')) return pg_control_select(s,id,0,strlen(n->text));
        if (e->modifiers&(PG_MOD_CONTROL|PG_MOD_META|PG_MOD_ALT)) return 0;
        size_t at=n->caret;
        if (e->key==PG_KEY_LEFT) at=previous(n->text,at);
        else if (e->key==PG_KEY_RIGHT) at=following(n->text,at);
        else if (e->key==PG_KEY_HOME) at=0;
        else if (e->key==PG_KEY_END) at=strlen(n->text);
        else if (e->key==PG_KEY_BACKSPACE || e->key==PG_KEY_DELETE) {
            if (n->flags&PG_READ_ONLY) return 1;
            if (n->anchor==n->caret) n->anchor=e->key==PG_KEY_BACKSPACE ? previous(n->text,at) : following(n->text,at);
            return pg_control_replace_selection(s,id,"");
        } else return 0;
        return pg_control_select(s,id,(e->modifiers&PG_MOD_SHIFT) ? n->anchor : at,at);
    }
    if (n->kind==PG_SLIDER || n->kind==PG_SEGMENTED) {
        double value=n->value;
        if (e->key==PG_KEY_LEFT || e->key==PG_KEY_DOWN_ARROW) value-=n->step;
        else if (e->key==PG_KEY_RIGHT || e->key==PG_KEY_UP_ARROW) value+=n->step;
        else if (e->key==PG_KEY_HOME) value=n->minimum;
        else if (e->key==PG_KEY_END) value=n->maximum;
        else return 0;
        return pg_control_set_value(s,id,(float)pg_clamp(value,n->minimum,n->maximum));
    }
    if (e->key==PG_KEY_SPACE || e->key==PG_KEY_ENTER) {
        if (!s->key_capture&&!s->capture) { s->key_capture=id;s->capture_key=e->key;set_press(s,n,1); } return 1;
    }
    return 0;
}
int pg_scene_update(pg_scene *s, double elapsed) {
    if (!s || s->in_callback || !isfinite(elapsed) || elapsed<0) return 0;
    _pg_collect(s); double dt=fmin(elapsed,.06); int active=0,changed=0;
    for (size_t j=0; j<s->visible_count; j++) {
        pg_node *n=&s->nodes[s->visible[j]];
        if (fabsf(n->press-n->target)>=PG_POSITION_EPS || fabsf(n->press_velocity)>=PG_VELOCITY_EPS) {
            if (s->reduced_motion) { n->press=n->target; n->press_velocity=0; }
            else {
                double p=n->press,v=n->press_velocity;
                active |= pg_spring_step(&p,&v,n->target,dt,PG_SPRING_STIFFNESS,PG_SPRING_DAMPING);
                n->press=(float)p;n->press_velocity=(float)v;n->phase=(float)pg_wrap(n->phase+dt,PG_PI/3);
            }
            changed=1;
        } else if (n->press!=n->target||n->press_velocity!=0) { n->press=n->target; n->press_velocity=0; changed=1; }
        double target=_pg_visual_target(n);
        if(animated_value(n) && (fabs(n->display-target)>=PG_POSITION_EPS||fabs(n->display_velocity)>=PG_VELOCITY_EPS)) {
            if(s->reduced_motion){n->display=target;n->display_velocity=0;}
            else if(n->kind==PG_PROGRESS)active|=pg_progress_step(&n->display,&n->display_velocity,target,dt);
            else if(n->kind==PG_SEGMENTED)active|=pg_spring_step(&n->display,&n->display_velocity,target,dt,
                                                               n->segment_dragging?460:315,n->segment_dragging?26:18);
            else active|=pg_spring_step(&n->display,&n->display_velocity,target,dt,PG_SPRING_STIFFNESS,PG_SPRING_DAMPING);
            if(n->kind==PG_PROGRESS&&!(n->flags&PG_INDETERMINATE))n->continuous_phase=pg_wrap(n->continuous_phase+dt,1.1);
            changed=1;
        } else if(n->display!=target||n->display_velocity!=0){n->display=target;n->display_velocity=0;changed=1;}
        if (!s->reduced_motion && !(n->flags&PG_PAUSED) && (n->kind==PG_SPINNER || (n->kind==PG_PROGRESS && (n->flags&PG_INDETERMINATE)))) {
            n->continuous_phase=pg_wrap(n->continuous_phase+dt,PG_CYCLE);active=1;changed|=dt>0;
        }
    }
    if (changed) dirty(s,0); return active;
}
int pg_scene_needs_frame(const pg_scene *s) { return s && s->revision!=s->rendered_revision; }
