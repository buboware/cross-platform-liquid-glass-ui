#ifndef PG_INTERNAL_H
#define PG_INTERNAL_H
#include "prismglass.h"
#include <stdint.h>
#define PG_NONE UINT32_MAX
#define PG_MAX_TEXT (1024u * 1024u)
#define PG_MAX_DEPTH 128u

typedef struct {
    uint32_t generation, parent, first, last, next, prev;
    int alive, visible, disabled;
    unsigned depth;
    pg_kind kind;
    pg_rect rect, absolute, clip;
    char *label, *text, *profile;
    uint32_t flags, group;
    float value, minimum, maximum, step, radius, volume;
    pg_material material;
    unsigned segment_count;
    int segment_dragging;
    double segment_preview;
    size_t caret, anchor;
    float press, press_velocity, target, phase, touch_x, touch_y;
    double display, display_velocity, continuous_phase;
    int hovered;
} pg_node;

struct pg_scene {
    pg_host host;
    pg_node *nodes;
    uint32_t count, capacity, first, last, live;
    uint32_t *visible;
    size_t visible_count, visible_capacity;
    float width, height, refraction, dispersion, roughness, depth;
    int dark, paper, reduced_motion, geometry_dirty, in_callback;
    pg_quality quality;
    uint64_t revision, rendered_revision;
    pg_id focus, capture, key_capture;
    int capture_key;
};

pg_node *_pg_node(pg_scene *s, pg_id id);
const pg_node *_pg_cnode(const pg_scene *s, pg_id id);
pg_id _pg_id(const pg_scene *s, uint32_t index);
void _pg_collect(pg_scene *s);
double _pg_visual_target(const pg_node *n);
void _pg_content(const pg_scene *s, uint32_t index, pg_content *out);
int _pg_rect_contains(pg_rect r, float x, float y);
pg_rect _pg_intersect(pg_rect a, pg_rect b);
#endif
