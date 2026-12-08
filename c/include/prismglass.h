#ifndef PRISMGLASS_H
#define PRISMGLASS_H

/* PrismGlass Native 2.4 — C11, retained controls and a shared GL compositor.
 * No platform window is created here. All calls belong to the host UI thread.
 */
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

#define PG_VERSION "2.4.0"
#define PG_ABI_VERSION 1u
typedef uint64_t pg_id;
typedef struct pg_scene pg_scene;
typedef struct pg_gl pg_gl;
typedef struct { float x, y, w, h; } pg_rect;
typedef enum {
    PG_PANEL, PG_BUTTON, PG_TOGGLE, PG_CHECKBOX, PG_RADIO,
    PG_SLIDER, PG_SEGMENTED, PG_FIELD, PG_PROGRESS, PG_SPINNER
} pg_kind;
typedef enum { PG_CLEAR, PG_SOFT, PG_TINTED } pg_material;
typedef enum { PG_BALANCED, PG_HIGH, PG_ECO } pg_quality;
typedef enum { PG_CHANGED, PG_ACTIVATED, PG_FOCUSED, PG_BLURRED, PG_SUBMITTED } pg_action;
enum { PG_HIDDEN = 1u, PG_DISABLED = 2u, PG_CHECKED = 4u, PG_READ_ONLY = 8u,
       PG_VEIL = 16u, PG_INDETERMINATE = 32u, PG_PASSWORD = 64u, PG_PAUSED = 128u };

typedef struct {
    pg_kind kind;
    pg_id parent;                 /* 0 means scene root; owns descendant lifetime. */
    pg_rect rect;                 /* Logical pixels, relative to parent's origin. */
    const char *label;            /* UTF-8; copied. Segmented: labels separated by '|'. */
    const char *text;             /* FIELD's UTF-8 text, copied; may be NULL. */
    const char *profile;          /* NULL selects shared semantic profile. */
    uint32_t flags, group;
    float value, minimum, maximum, step;
    float radius;                /* <= 0 selects role-specific radius. */
    pg_material material;
    unsigned segment_count;      /* 0 derives count from label. */
    float volume;                /* 0 = default 1; otherwise 0.5–1.5. */
} pg_control_desc;

typedef struct {
    pg_id id;
    pg_kind kind;
    pg_rect rect, clip;           /* Scene coordinates, top-left origin. */
    const char *label, *text;     /* Valid until the next mutation. */
    uint32_t flags;
    float value, minimum, maximum;
    size_t caret, anchor;         /* UTF-8 byte boundaries, never interior bytes. */
    unsigned segment_count;
    int focused, hovered, pressed, dark;
} pg_content;

typedef struct {
    uint32_t abi_version;
    void *user;
    /* Schedule a native host repaint; coalesce these notifications. */
    void (*invalidate)(void *user, pg_rect damage);
    /* Called synchronously. Read state here. Defer ALL mutations and destroy
     * until callback return (enqueue host commands); setters reject reentry. */
    void (*action)(void *user, pg_id id, pg_action action);
    /* Focus/IME, clipboard and accessibility live in the existing host toolkit. */
    void (*focus)(void *user, pg_id id, pg_rect caret_rect, int editable);
} pg_host;

typedef enum {
    PG_POINTER_DOWN, PG_POINTER_MOVE, PG_POINTER_UP, PG_POINTER_CANCEL,
    PG_KEY_DOWN, PG_KEY_UP, PG_TEXT_COMMIT, PG_FOCUS_LOST
} pg_event_kind;
enum { PG_MOD_SHIFT = 1u, PG_MOD_CONTROL = 2u, PG_MOD_ALT = 4u, PG_MOD_META = 8u };
enum {
    PG_KEY_TAB = 9, PG_KEY_ENTER = 13, PG_KEY_ESCAPE = 27, PG_KEY_SPACE = 32,
    PG_KEY_BACKSPACE = 8, PG_KEY_DELETE = 127,
    PG_KEY_LEFT = 256, PG_KEY_RIGHT, PG_KEY_UP_ARROW, PG_KEY_DOWN_ARROW,
    PG_KEY_HOME, PG_KEY_END
};
typedef struct {
    pg_event_kind kind;
    float x, y;                  /* Logical scene coordinates. */
    int key, button;             /* Pointer: 1 primary; key: PG_KEY_* or ASCII. */
    uint32_t modifiers;
    const char *text;            /* Committed UTF-8 for PG_TEXT_COMMIT. */
} pg_event;

pg_scene *pg_scene_create(const pg_host *host);
void pg_scene_destroy(pg_scene *scene);
void pg_scene_resize(pg_scene *scene, float width, float height);
void pg_scene_set_appearance(pg_scene *scene, int dark, int paper, pg_quality quality);
void pg_scene_set_material(pg_scene *scene, float refraction, float dispersion,
                           float roughness, float depth);
void pg_scene_set_reduced_motion(pg_scene *scene, int enabled);
/* Return 1 only while a visible control needs another animation tick. */
int pg_scene_update(pg_scene *scene, double elapsed_seconds);
int pg_scene_needs_frame(const pg_scene *scene);
int pg_scene_event(pg_scene *scene, const pg_event *event);
pg_id pg_scene_focus(const pg_scene *scene);
int pg_scene_set_focus(pg_scene *scene, pg_id id);

pg_id pg_control_create(pg_scene *scene, const pg_control_desc *description);
int pg_control_remove(pg_scene *scene, pg_id id);
int pg_control_get(const pg_scene *scene, pg_id id, pg_content *out);
/* Visual state only, separate from the immediately committed control value.
 * Display is normalized [0,1] except for segmented selection (index units).
 * No ABI changes to existing descriptors or content structs. */
int pg_control_get_motion(const pg_scene *scene, pg_id id, double *display, double *press, double *phase);
int pg_control_set_rect(pg_scene *scene, pg_id id, pg_rect rect);
int pg_control_set_value(pg_scene *scene, pg_id id, float value);
int pg_control_set_volume(pg_scene *scene, pg_id id, float volume);
int pg_control_set_flags(pg_scene *scene, pg_id id, uint32_t flags);
int pg_control_set_label(pg_scene *scene, pg_id id, const char *utf8);
int pg_control_set_text(pg_scene *scene, pg_id id, const char *utf8);
int pg_control_select(pg_scene *scene, pg_id id, size_t anchor, size_t caret);
int pg_control_replace_selection(pg_scene *scene, pg_id id, const char *utf8);
void pg_scene_visit_content(pg_scene *scene, void *user,
                            void (*draw)(void *user, const pg_content *content));
/* Draw callback executes after optical rendering and must use clip. Native text,
 * selection/caret, check marks and focus rings remain crisp and unrefracted. */

/* The host supplies functions from its CURRENT OpenGL >= 3.2 core context.
 * Returned addresses are context-specific; recreate pg_gl after context loss. */
typedef void (*pg_gl_function)(void);
typedef pg_gl_function (*pg_gl_loader)(void *user, const char *name);
pg_gl *pg_gl_create(pg_gl_loader loader, void *user, char *error, size_t capacity);
void pg_gl_destroy(pg_gl *renderer);
/* RGBA8, straight alpha, contiguous rows from TOP to BOTTOM. Use opaque pixels
 * for a complete photographic backdrop; a full background copy preserves alpha.
 * A new revision uploads once and GPU-prefilters once, then reuses textures. */
int pg_gl_upload_background(pg_gl *renderer, const void *rgba, int width, int height,
                             uint64_t revision);
/* Zero-copy host input (copied/normalized on revision change). No ownership
 * transfer. bottom_left = 1 for a conventional GL framebuffer texture.
 * The host must keep the texture valid until the next background API call. */
int pg_gl_use_background_texture(pg_gl *renderer, uint32_t texture, int width,
                                 int height, int bottom_left, uint64_t revision);
/* Render to caller-owned FBO. framebuffer_width/height are physical pixels;
 * scene dimensions are logical pixels. overlay_only=1 retains host color.
 * Transparent optical result is PREMULTIPLIED; run after HDR tone mapping.
 * Restores the GL state it changes, including FBOs, textures, program/VAO,
 * blend/scissor/depth/cull/stencil/sRGB, rasterizer discard, polygon mode,
 * clip distances, logic op, sample coverage/mask, unpack and clear state.
 * Target FBO must have a single active color draw buffer. This is a GL 3.2
 * UI pass; configure HDR/MRT and indexed blend state in the host's own pass.
 * Sampler objects for texture units 0–2 must be unbound on entry (GL 3.2).
 */
int pg_gl_render(pg_gl *renderer, pg_scene *scene, uint32_t target_fbo,
                 int framebuffer_width, int framebuffer_height, int overlay_only);
const char *pg_gl_error(const pg_gl *renderer);
typedef struct {
    uint64_t frames, cache_hits, prefix_hits, background_uploads;
    uint32_t visible_controls, culled_controls, draw_calls, carrier_count;
    size_t texture_bytes;
} pg_gl_stats;
void pg_gl_get_stats(const pg_gl *renderer, pg_gl_stats *out);

#ifdef __cplusplus
}
#endif
#endif
