#ifndef SG_GLASS_HOST_ADAPTER_H
#define SG_GLASS_HOST_ADAPTER_H
#include "prismglass.h"

/* Concrete integration boundary for an existing C browser shell. These names
 * are this package's adapter API, not claims about unseen SGEngine symbols. */
typedef struct sg_glass_layer sg_glass_layer;
typedef struct {
    void *user;
    pg_gl_loader get_gl_proc;
    void (*schedule_redraw)(void *user);
    /* Glass rendering restores the previous FBO/viewport. Before drawing text,
     * bind your target FBO/viewport here, or bind the same target before present.
     * Follow content.clip and use native shaping/selection/accessibility. */
    void (*draw_native_content)(void *user,const pg_content *content);
    void (*control_action)(void *user,pg_id id,pg_action action);
    void (*text_input_focus)(void *user,pg_id id,pg_rect rect,int editable);
} sg_glass_services;

/* Every host callback is read-only with respect to this layer. Enqueue control
 * mutations, layer resize/backdrop/present, and destroy until callback return.
 * Reentrant mutations/destroy are rejected while a layer callback is active. */

sg_glass_layer *sg_glass_create(const sg_glass_services *services,char *error,size_t capacity);
void sg_glass_destroy(sg_glass_layer *layer);
pg_scene *sg_glass_controls(sg_glass_layer *layer);
void sg_glass_resize(sg_glass_layer *layer,float logical_width,float logical_height);
/* Supply the tone-mapped scene texture, before UI labels. Revision changes
 * exactly when pixels change. External texture ownership remains with SG. */
int sg_glass_set_backdrop(sg_glass_layer *layer,uint32_t texture,int pixel_width,
                           int pixel_height,int bottom_left,uint64_t revision);
/* Return 1 when native shell controls consumed the event. Otherwise the host
 * continues routing through its existing DOM/page input path. */
int sg_glass_dispatch(sg_glass_layer *layer,const pg_event *event);
/* Run after host page/scene tone mapping; target is a single color UI pass.
 * Request the next native window frame only when returns animate=1 or when the
 * host scene changes. Native label callbacks run after glass optics. */
int sg_glass_present(sg_glass_layer *layer,double elapsed,uint32_t target_fbo,
                      int pixel_width,int pixel_height,int *animate);
void sg_glass_stats(sg_glass_layer *layer,pg_gl_stats *stats);
#endif
