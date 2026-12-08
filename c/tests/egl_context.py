"""Minimal offscreen EGL context helper for headless Linux GL tests."""
import ctypes
import os

os.environ.setdefault("PYOPENGL_PLATFORM", "egl")
os.environ.setdefault("EGL_PLATFORM", "surfaceless")

from OpenGL import GL
from OpenGL.EGL import (
    EGLConfig, EGL_ALPHA_SIZE, EGL_BLUE_SIZE, EGL_CONTEXT_CLIENT_VERSION,
    EGL_DEFAULT_DISPLAY, EGL_GREEN_SIZE, EGL_HEIGHT, EGL_NONE, EGL_NO_CONTEXT,
    EGL_NO_SURFACE, EGL_OPENGL_API, EGL_OPENGL_BIT, EGL_OPENGL_ES2_BIT,
    EGL_OPENGL_ES_API, EGL_PBUFFER_BIT, EGL_RED_SIZE, EGL_RENDERABLE_TYPE,
    EGL_SURFACE_TYPE, EGL_WIDTH, EGLint, eglBindAPI, eglChooseConfig,
    eglCreateContext, eglCreatePbufferSurface, eglDestroyContext,
    eglDestroySurface, eglGetDisplay, eglInitialize, eglMakeCurrent, eglTerminate,
)

SIZE = (800, 600)


class OffscreenContext:
    def __init__(self, es: bool = False, size=None):
        w, h = size if size is not None else SIZE
        self.display = eglGetDisplay(EGL_DEFAULT_DISPLAY)
        major, minor = EGLint(), EGLint()
        if not eglInitialize(self.display, major, minor):
            raise RuntimeError("EGL initialization failed")
        eglBindAPI(EGL_OPENGL_ES_API if es else EGL_OPENGL_API)
        attrs = (EGLint * 13)(
            EGL_SURFACE_TYPE, EGL_PBUFFER_BIT,
            EGL_RENDERABLE_TYPE, EGL_OPENGL_ES2_BIT if es else EGL_OPENGL_BIT,
            EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8,
            EGL_NONE,
        )
        config, count = EGLConfig(), EGLint()
        eglChooseConfig(self.display, attrs, ctypes.byref(config), 1, count)
        if not count.value:
            raise RuntimeError("No matching EGL configuration")
        self.surface = eglCreatePbufferSurface(
            self.display, config,
            (EGLint * 5)(EGL_WIDTH, w, EGL_HEIGHT, h, EGL_NONE),
        )
        context_attrs = (
            (EGLint * 3)(EGL_CONTEXT_CLIENT_VERSION, 2, EGL_NONE) if es
            else (EGLint * 7)(0x3098, 3, 0x30FB, 2, 0x30FD, 1, EGL_NONE)
        )
        self.context = eglCreateContext(self.display, config, EGL_NO_CONTEXT, context_attrs)
        eglMakeCurrent(self.display, self.surface, self.surface, self.context)
        self.renderer = GL.glGetString(GL.GL_RENDERER).decode()
        self.version = GL.glGetString(GL.GL_VERSION).decode()

    def close(self):
        eglMakeCurrent(self.display, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT)
        eglDestroyContext(self.display, self.context)
        eglDestroySurface(self.display, self.surface)
        eglTerminate(self.display)
