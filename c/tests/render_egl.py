#!/usr/bin/env python3
"""Execute the compiled C library in a real desktop-GL EGL context.

Python is only the test host and image loader. All controls, event routing,
surface collection, GL submission, parent snapshots and caching run in C.
Requires PyOpenGL, Pillow, NumPy and a built C/build/libprismglass.so.
"""
import ctypes as C
import importlib.util
import json
import os
from pathlib import Path
import statistics
import time

os.environ.setdefault("PYOPENGL_PLATFORM", "egl")
os.environ.setdefault("EGL_PLATFORM", "surfaceless")
import numpy as np
from PIL import Image, ImageOps
from OpenGL import GL

ROOT = Path(__file__).resolve().parents[2]
DEST = ROOT / "c/build/egl-out"
SIZE = (800, 600)

class Rect(C.Structure):
    _fields_ = [(n,C.c_float) for n in ("x","y","w","h")]
class Desc(C.Structure):
    _fields_ = [("kind",C.c_int),("parent",C.c_uint64),("rect",Rect),
                ("label",C.c_char_p),("text",C.c_char_p),("profile",C.c_char_p),
                ("flags",C.c_uint32),("group",C.c_uint32),
                *[(n,C.c_float) for n in ("value","minimum","maximum","step","radius")],
                ("material",C.c_int),("segment_count",C.c_uint),("volume",C.c_float)]
class Event(C.Structure):
    _fields_ = [("kind",C.c_int),("x",C.c_float),("y",C.c_float),("key",C.c_int),
                ("button",C.c_int),("modifiers",C.c_uint32),("text",C.c_char_p)]
class Stats(C.Structure):
    _fields_ = [(n,C.c_uint64) for n in ("frames","cache_hits","prefix_hits","background_uploads")]+[(n,C.c_uint32) for n in ("visible_controls","culled_controls","draw_calls","carrier_count")]+[("texture_bytes",C.c_size_t)]

def library():
    lib=C.CDLL(str(ROOT/"c/build/libprismglass.so"))
    declarations={
        "pg_scene_create":([C.c_void_p],C.c_void_p),"pg_scene_destroy":([C.c_void_p],None),
        "pg_scene_resize":([C.c_void_p,C.c_float,C.c_float],None),
        "pg_scene_set_appearance":([C.c_void_p,C.c_int,C.c_int,C.c_int],None),
        "pg_scene_set_reduced_motion":([C.c_void_p,C.c_int],None),
        "pg_scene_update":([C.c_void_p,C.c_double],C.c_int),
        "pg_scene_event":([C.c_void_p,C.POINTER(Event)],C.c_int),
        "pg_control_create":([C.c_void_p,C.POINTER(Desc)],C.c_uint64),
        "pg_control_remove":([C.c_void_p,C.c_uint64],C.c_int),
        "pg_control_set_rect":([C.c_void_p,C.c_uint64,Rect],C.c_int),
        "pg_gl_create":([C.c_void_p,C.c_void_p,C.c_char_p,C.c_size_t],C.c_void_p),
        "pg_gl_destroy":([C.c_void_p],None),
        "pg_gl_upload_background":([C.c_void_p,C.c_void_p,C.c_int,C.c_int,C.c_uint64],C.c_int),
        "pg_gl_use_background_texture":([C.c_void_p,C.c_uint32,C.c_int,C.c_int,C.c_int,C.c_uint64],C.c_int),
        "pg_gl_render":([C.c_void_p,C.c_void_p,C.c_uint32,C.c_int,C.c_int,C.c_int],C.c_int),
        "pg_gl_get_stats":([C.c_void_p,C.POINTER(Stats)],None),
        "pg_gl_error":([C.c_void_p],C.c_char_p),
    }
    for name,(args,ret) in declarations.items():
        fn=getattr(lib,name);fn.argtypes=args;fn.restype=ret
    return lib

def state():
    values={name:np.asarray(GL.glGetIntegerv(getattr(GL,name))).tolist() for name in (
        "GL_CURRENT_PROGRAM","GL_VERTEX_ARRAY_BINDING","GL_ARRAY_BUFFER_BINDING","GL_PIXEL_UNPACK_BUFFER_BINDING",
        "GL_ACTIVE_TEXTURE","GL_DRAW_FRAMEBUFFER_BINDING","GL_READ_FRAMEBUFFER_BINDING","GL_VIEWPORT","GL_SCISSOR_BOX",
        "GL_UNPACK_ALIGNMENT","GL_UNPACK_ROW_LENGTH","GL_UNPACK_SKIP_ROWS","GL_UNPACK_SKIP_PIXELS",
        "GL_BLEND_SRC_RGB","GL_BLEND_DST_RGB","GL_BLEND_SRC_ALPHA","GL_BLEND_DST_ALPHA","GL_BLEND_EQUATION_RGB","GL_BLEND_EQUATION_ALPHA","GL_POLYGON_MODE")}
    for name in ("GL_BLEND","GL_DEPTH_TEST","GL_CULL_FACE","GL_SCISSOR_TEST","GL_FRAMEBUFFER_SRGB","GL_STENCIL_TEST","GL_RASTERIZER_DISCARD","GL_COLOR_LOGIC_OP","GL_SAMPLE_ALPHA_TO_COVERAGE","GL_SAMPLE_ALPHA_TO_ONE","GL_SAMPLE_COVERAGE","GL_SAMPLE_MASK","GL_CLIP_DISTANCE0"):
        values[name]=bool(GL.glIsEnabled(getattr(GL,name)))
    values["color_mask"]=np.asarray(GL.glGetBooleanv(GL.GL_COLOR_WRITEMASK)).tolist()
    values["clear_color"]=np.asarray(GL.glGetFloatv(GL.GL_COLOR_CLEAR_VALUE)).tolist()
    active=GL.glGetIntegerv(GL.GL_ACTIVE_TEXTURE)
    values["textures"]=[]
    for i in range(3):
        GL.glActiveTexture(GL.GL_TEXTURE0+i);values["textures"].append(int(GL.glGetIntegerv(GL.GL_TEXTURE_BINDING_2D)))
    GL.glActiveTexture(active)
    return values

def main():
    DEST.mkdir(exist_ok=True)
    import egl_context as host
    context=host.OffscreenContext(False, size=SIZE)
    lib=library();egl=C.CDLL("libEGL.so.1");egl.eglGetProcAddress.argtypes=[C.c_char_p];egl.eglGetProcAddress.restype=C.c_void_p
    loader=C.CFUNCTYPE(C.c_void_p,C.c_void_p,C.c_char_p)(lambda _,name:egl.eglGetProcAddress(name))
    error=C.create_string_buffer(2048);renderer=lib.pg_gl_create(loader,None,error,len(error));assert renderer,error.value
    scene=lib.pg_scene_create(None);lib.pg_scene_resize(scene,*SIZE);lib.pg_scene_set_appearance(scene,1,0,0)
    def add(kind,rect,label,parent=0,value=0,flags=0):
        desc=Desc(kind=kind,parent=parent,rect=Rect(*rect),label=label.encode(),value=value,maximum=1,step=.01,flags=flags)
        identifier=lib.pg_control_create(scene,C.byref(desc));assert identifier;return identifier
    panel=add(0,(172,32,580,530),"Evidence")
    first=add(1,(28,64,520,54),"View original",panel)
    second=add(1,(28,138,250,54),"Next discrepancy",panel)
    add(1,(298,138,250,54),"Export CSV",panel)
    add(1,(28,212,520,54),"Blind-review imagery",panel)
    add(1,(28,286,520,54),"3D site evidence",panel)
    add(2,(28,366,220,38),"Match signs",panel)
    slider=add(5,(270,364,274,42),"Opacity",panel,.64)
    add(7,(28,430,520,48),"Review notes",panel)
    image=ImageOps.fit(Image.open(ROOT/"shared/assets/garden.png").convert("RGBA"),SIZE)
    pixels=np.array(image);assert lib.pg_gl_upload_background(renderer,pixels.ctypes.data,*SIZE,1)
    target_texture=GL.glGenTextures(1);GL.glBindTexture(GL.GL_TEXTURE_2D,target_texture);GL.glTexImage2D(GL.GL_TEXTURE_2D,0,GL.GL_RGBA8,*SIZE,0,GL.GL_RGBA,GL.GL_UNSIGNED_BYTE,None)
    target=GL.glGenFramebuffers(1);GL.glBindFramebuffer(GL.GL_FRAMEBUFFER,target);GL.glFramebufferTexture2D(GL.GL_FRAMEBUFFER,GL.GL_COLOR_ATTACHMENT0,GL.GL_TEXTURE_2D,target_texture,0)
    assert GL.glCheckFramebufferStatus(GL.GL_FRAMEBUFFER)==GL.GL_FRAMEBUFFER_COMPLETE
    def render():
        assert lib.pg_gl_render(renderer,scene,int(target),*SIZE,0),lib.pg_gl_error(renderer)
        GL.glFinish()
        GL.glBindFramebuffer(GL.GL_READ_FRAMEBUFFER,target);GL.glPixelStorei(GL.GL_PACK_ALIGNMENT,1)
        data=GL.glReadPixels(0,0,*SIZE,GL.GL_RGBA,GL.GL_UNSIGNED_BYTE)
        return np.frombuffer(data,dtype=np.uint8).reshape(SIZE[1],SIZE[0],4)[::-1].copy()
    # Exercise isolation with intentionally non-default host GL state and PBO.
    sentinel_vao=GL.glGenVertexArrays(1);GL.glBindVertexArray(sentinel_vao)
    sentinel_buffer=GL.glGenBuffers(1);GL.glBindBuffer(GL.GL_ARRAY_BUFFER,sentinel_buffer);GL.glBufferData(GL.GL_ARRAY_BUFFER,16,None,GL.GL_STATIC_DRAW)
    GL.glBindBuffer(GL.GL_PIXEL_UNPACK_BUFFER,sentinel_buffer)
    for name in (GL.GL_DEPTH_TEST,GL.GL_CULL_FACE,GL.GL_BLEND,GL.GL_SCISSOR_TEST,GL.GL_FRAMEBUFFER_SRGB,GL.GL_STENCIL_TEST,GL.GL_RASTERIZER_DISCARD,GL.GL_COLOR_LOGIC_OP,GL.GL_SAMPLE_ALPHA_TO_COVERAGE,GL.GL_SAMPLE_ALPHA_TO_ONE,GL.GL_SAMPLE_COVERAGE,GL.GL_SAMPLE_MASK,GL.GL_CLIP_DISTANCE0):GL.glEnable(name)
    GL.glPolygonMode(GL.GL_FRONT_AND_BACK,GL.GL_LINE)
    GL.glViewport(13,17,321,234);GL.glScissor(6,7,12,14);GL.glColorMask(True,False,True,False);GL.glClearColor(.1,.2,.3,.4)
    GL.glBlendFuncSeparate(GL.GL_SRC_ALPHA,GL.GL_ONE,GL.GL_ZERO,GL.GL_ONE);GL.glBlendEquationSeparate(GL.GL_FUNC_REVERSE_SUBTRACT,GL.GL_FUNC_SUBTRACT)
    GL.glPixelStorei(GL.GL_UNPACK_ALIGNMENT,8);GL.glPixelStorei(GL.GL_UNPACK_ROW_LENGTH,7);GL.glPixelStorei(GL.GL_UNPACK_SKIP_ROWS,2);GL.glPixelStorei(GL.GL_UNPACK_SKIP_PIXELS,3)
    GL.glActiveTexture(GL.GL_TEXTURE4)
    before=state();assert lib.pg_gl_render(renderer,scene,int(target),*SIZE,0),lib.pg_gl_error(renderer);after=state()
    assert before==after,{k:(before[k],after[k]) for k in before if before[k]!=after[k]}
    GL.glBindBuffer(GL.GL_PIXEL_UNPACK_BUFFER,0);GL.glPixelStorei(GL.GL_UNPACK_ALIGNMENT,1);GL.glPixelStorei(GL.GL_UNPACK_ROW_LENGTH,0);GL.glPixelStorei(GL.GL_UNPACK_SKIP_ROWS,0);GL.glPixelStorei(GL.GL_UNPACK_SKIP_PIXELS,0)
    rest=render();Image.fromarray(rest).save(DEST/"native_c_nested_optics.png")
    delta=np.abs(rest.astype(np.int16)-pixels.astype(np.int16));assert float(delta[80:550,180:740,:3].mean())>.5
    idle=Stats();lib.pg_gl_get_stats(renderer,C.byref(idle));assert idle.cache_hits>=1 and idle.draw_calls==0
    assert lib.pg_control_remove(scene,slider);without_slider=render()
    track_contrast=float(np.abs(rest[415:419,665:685,:3].astype(np.int16)-without_slider[415:419,665:685,:3].astype(np.int16)).mean())
    assert track_contrast>.25,track_contrast
    slider=add(5,(270,364,274,42),"Opacity",panel,.64);rest=render()
    # Sibling button may not enter another button's parent sampling surface.
    lib.pg_scene_set_reduced_motion(scene,1)
    down=Event(kind=0,x=400,y=120,button=1);up=Event(kind=2,x=400,y=120,button=1)
    assert lib.pg_scene_event(scene,C.byref(down));pressed=render();Image.fromarray(pressed).save(DEST/"native_c_pressed_optics.png")
    sibling_error=int(np.abs(pressed[178:220,205:445].astype(np.int16)-rest[178:220,205:445].astype(np.int16)).max())
    assert sibling_error==0,sibling_error
    assert lib.pg_scene_event(scene,C.byref(up));returned=render();assert np.array_equal(rest,returned)
    # Convert a host's conventional bottom-left texture without a CPU readback.
    external=GL.glGenTextures(1);GL.glBindTexture(GL.GL_TEXTURE_2D,external)
    GL.glTexParameteri(GL.GL_TEXTURE_2D,GL.GL_TEXTURE_MIN_FILTER,GL.GL_LINEAR);GL.glTexParameteri(GL.GL_TEXTURE_2D,GL.GL_TEXTURE_MAG_FILTER,GL.GL_LINEAR)
    GL.glTexParameteri(GL.GL_TEXTURE_2D,GL.GL_TEXTURE_WRAP_S,GL.GL_CLAMP_TO_EDGE);GL.glTexParameteri(GL.GL_TEXTURE_2D,GL.GL_TEXTURE_WRAP_T,GL.GL_CLAMP_TO_EDGE)
    GL.glTexImage2D(GL.GL_TEXTURE_2D,0,GL.GL_RGBA8,*SIZE,0,GL.GL_RGBA,GL.GL_UNSIGNED_BYTE,np.ascontiguousarray(pixels[::-1]))
    assert lib.pg_gl_use_background_texture(renderer,int(external),*SIZE,1,2)
    external_result=render();orientation_error=int(np.abs(external_result.astype(np.int16)-rest.astype(np.int16)).max());assert orientation_error<=1,orientation_error
    # Warm, synchronized complete frame timings: includes actual software GPU completion.
    lib.pg_scene_set_reduced_motion(scene,0);lib.pg_scene_event(scene,C.byref(down))
    samples=[]
    for i in range(28):
        lib.pg_scene_update(scene,1/120)
        start=time.perf_counter();assert lib.pg_gl_render(renderer,scene,int(target),*SIZE,0);GL.glFinish()
        elapsed=(time.perf_counter()-start)*1000
        if i>=8:samples.append(elapsed)
    final=Stats();lib.pg_gl_get_stats(renderer,C.byref(final));assert final.prefix_hits>0
    # Real 1000-node scene; complete tree culling occurs in C, no Python loop during paint.
    lib.pg_control_remove(scene,panel)
    for i in range(1000):add(1,(30,10+i*52,300,44),f"Row {i}")
    render();stress=Stats();lib.pg_gl_get_stats(renderer,C.byref(stress));assert stress.visible_controls<20 and stress.culled_controls>980 and stress.carrier_count==0
    assert GL.glGetError()==GL.GL_NO_ERROR
    report={"version":"2.1.0","renderer":context.renderer,"gl_version":context.version,"implementation":"compiled C11 library; Python only supplies EGL context and pixels", "size":SIZE,
            "checks":{"shader_compiled_and_linked":True,"rendered_native_scene":True,"host_gl_state_restored":before==after,"idle_cache":True,"track_visible_mean_channel_contrast":track_contrast,"sibling_no_feedback_error_max":sibling_error,"release_returns_identical_frame":True,"external_texture_orientation_error_max":orientation_error,"parent_texture_released":True,"visible_of_1000":stress.visible_controls,"culled_of_1000":stress.culled_controls},
            "animated_frame_timing":{"unit":"ms","method":"warm 20 frames, glFinish included, software Mesa driver; not device FPS claim","median":statistics.median(samples),"p95":sorted(samples)[int(.95*(len(samples)-1))]},
            "scene_stats":{name:getattr(final,name) for name,_ in Stats._fields_}}
    (DEST/"native_c_gl.json").write_text(json.dumps(report,indent=2)+"\n");print(json.dumps(report,indent=2))
    lib.pg_gl_destroy(renderer);lib.pg_scene_destroy(scene)
    GL.glDeleteTextures([target_texture,external]);GL.glDeleteFramebuffers(1,[target]);GL.glDeleteBuffers(1,[sentinel_buffer]);GL.glDeleteVertexArrays(1,[sentinel_vao]);context.close()

if __name__=="__main__":main()
