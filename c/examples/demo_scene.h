#ifndef PG_DEMO_SCENE_H
#define PG_DEMO_SCENE_H
#include "prismglass.h"
typedef struct {pg_id panel,view,next,export_csv,review,evidence,toggle,slider,field,spinner,progress,quality;} demo_controls;
int demo_build_scene(pg_scene *scene,demo_controls *controls);
#endif
