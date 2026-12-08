#!/usr/bin/env python3
"""Real GL wrapper lifetime regression: host callbacks may request closing.

They must defer it. A reentrant destroy is rejected while a callback is active;
subsequent callbacks and rendering must still work, then normal destroy frees
both the C scene and GL resources outside the callback.
"""
import ctypes as C
import importlib.util
import json
from pathlib import Path
import render_egl as test
from OpenGL import GL

def main():
    root=test.ROOT
    import egl_context as host
    context=host.OffscreenContext(False, size=(128, 96))
    lib=C.CDLL(str(root/"c/build/libsg_glass_adapter.so"))
    Loader=C.CFUNCTYPE(C.c_void_p,C.c_void_p,C.c_char_p)
    Redraw=C.CFUNCTYPE(None,C.c_void_p)
    Content=C.CFUNCTYPE(None,C.c_void_p,C.c_void_p)
    Action=C.CFUNCTYPE(None,C.c_void_p,C.c_uint64,C.c_int)
    Focus=C.CFUNCTYPE(None,C.c_void_p,C.c_uint64,test.Rect,C.c_int)
    class Services(C.Structure):
        _fields_=[("user",C.c_void_p),("get_gl_proc",Loader),("schedule_redraw",Redraw),
                  ("draw_native_content",Content),("control_action",Action),("text_input_focus",Focus)]
    egl=C.CDLL("libEGL.so.1");egl.eglGetProcAddress.argtypes=[C.c_char_p];egl.eglGetProcAddress.restype=C.c_void_p
    declarations={
        "sg_glass_create":([C.POINTER(Services),C.c_char_p,C.c_size_t],C.c_void_p),
        "sg_glass_destroy":([C.c_void_p],None),"sg_glass_controls":([C.c_void_p],C.c_void_p),
        "sg_glass_dispatch":([C.c_void_p,C.POINTER(test.Event)],C.c_int),
        "sg_glass_resize":([C.c_void_p,C.c_float,C.c_float],None),
        "sg_glass_present":([C.c_void_p,C.c_double,C.c_uint32,C.c_int,C.c_int,C.POINTER(C.c_int)],C.c_int),
        "pg_control_create":([C.c_void_p,C.POINTER(test.Desc)],C.c_uint64),
        "pg_control_set_value":([C.c_void_p,C.c_uint64,C.c_float],C.c_int),
    }
    for name,(args,ret) in declarations.items():fn=getattr(lib,name);fn.argtypes=args;fn.restype=ret
    layer=0;scene=0;events=[];content_calls=0;rejected_mutations=[];attempts=0
    @Action
    def callback(_,identifier,what):
        nonlocal attempts
        if what in (0,1):
            events.append(what);attempts+=1
            lib.sg_glass_destroy(layer)
            rejected_mutations.append(lib.pg_control_set_value(scene,identifier,.5))
    @Content
    def content(_,item):
        nonlocal content_calls,attempts
        content_calls+=1;attempts+=1;lib.sg_glass_destroy(layer)
    services=Services(None,Loader(lambda _,name:egl.eglGetProcAddress(name)),Redraw(lambda _:None),content,callback,Focus(lambda *args:None))
    error=C.create_string_buffer(2048);layer=lib.sg_glass_create(C.byref(services),error,len(error));assert layer,error.value
    scene=lib.sg_glass_controls(layer);lib.sg_glass_resize(layer,128,96)
    d=test.Desc(kind=2,rect=test.Rect(12,20,100,40),label=b"Toggle",maximum=1)
    identifier=lib.pg_control_create(scene,C.byref(d));assert identifier
    for repeat in range(2):
        for kind in (0,2):
            e=test.Event(kind=kind,x=40,y=40,button=1);assert lib.sg_glass_dispatch(layer,C.byref(e))
        animate=C.c_int();assert lib.sg_glass_present(layer,1/60,0,128,96,C.byref(animate))
    assert events==[0,1,0,1],events
    assert all(result==0 for result in rejected_mutations),rejected_mutations
    assert content_calls==2
    assert GL.glGetError()==GL.GL_NO_ERROR
    lib.sg_glass_destroy(layer);context.close()
    report={"version":"2.1.0","status":"passed","backend":"real OpenGL EGL; no mock renderer","destroy_attempts_during_callback":attempts,"continuing_action_callbacks":events,"content_callbacks":content_calls,"reentrant_mutations_rejected":True,"normal_destroy_after_callbacks":True}
    out_dir = root / "c/build"
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "native_c_adapter.json").write_text(json.dumps(report,indent=2)+"\n");print(json.dumps(report,indent=2))

if __name__=="__main__":main()
