#ifndef PG_GL_API_H
#define PG_GL_API_H
/* Minimal OpenGL 3.2 declarations. No platform GL headers or link-time GL
 * dependency: the embedding renderer supplies its own context's loader. */
#include <stddef.h>
#include <stdint.h>
#if defined(_WIN32)
#define PG_GL_CALL __stdcall
#else
#define PG_GL_CALL
#endif
typedef unsigned int GLenum, GLuint, GLbitfield;
typedef int GLint, GLsizei;
typedef unsigned char GLboolean;
typedef float GLfloat;
typedef char GLchar;
typedef ptrdiff_t GLsizeiptr;
#define GL_FALSE 0
#define GL_TRUE 1
#define GL_VERTEX_SHADER 0x8B31
#define GL_FRAGMENT_SHADER 0x8B30
#define GL_COMPILE_STATUS 0x8B81
#define GL_LINK_STATUS 0x8B82
#define GL_INFO_LOG_LENGTH 0x8B84
#define GL_CURRENT_PROGRAM 0x8B8D
#define GL_VERTEX_ARRAY_BINDING 0x85B5
#define GL_ARRAY_BUFFER 0x8892
#define GL_ARRAY_BUFFER_BINDING 0x8894
#define GL_STATIC_DRAW 0x88E4
#define GL_DYNAMIC_DRAW 0x88E8
#define GL_FLOAT 0x1406
#define GL_TRIANGLES 0x0004
#define GL_TEXTURE_2D 0x0DE1
#define GL_TEXTURE0 0x84C0
#define GL_ACTIVE_TEXTURE 0x84E0
#define GL_TEXTURE_BINDING_2D 0x8069
#define GL_TEXTURE_MIN_FILTER 0x2801
#define GL_TEXTURE_MAG_FILTER 0x2800
#define GL_TEXTURE_WRAP_S 0x2802
#define GL_TEXTURE_WRAP_T 0x2803
#define GL_LINEAR 0x2601
#define GL_CLAMP_TO_EDGE 0x812F
#define GL_RGBA8 0x8058
#define GL_RGBA 0x1908
#define GL_R8 0x8229
#define GL_RED 0x1903
#define GL_UNSIGNED_BYTE 0x1401
#define GL_FRAMEBUFFER 0x8D40
#define GL_READ_FRAMEBUFFER 0x8CA8
#define GL_DRAW_FRAMEBUFFER 0x8CA9
#define GL_READ_FRAMEBUFFER_BINDING 0x8CAA
#define GL_DRAW_FRAMEBUFFER_BINDING 0x8CA6
#define GL_FRAMEBUFFER_COMPLETE 0x8CD5
#define GL_COLOR_ATTACHMENT0 0x8CE0
#define GL_COLOR_BUFFER_BIT 0x4000
#define GL_DEPTH_TEST 0x0B71
#define GL_CULL_FACE 0x0B44
#define GL_SCISSOR_TEST 0x0C11
#define GL_BLEND 0x0BE2
#define GL_FRAMEBUFFER_SRGB 0x8DB9
#define GL_STENCIL_TEST 0x0B90
#define GL_RASTERIZER_DISCARD 0x8C89
#define GL_COLOR_LOGIC_OP 0x0BF2
#define GL_SAMPLE_ALPHA_TO_COVERAGE 0x809E
#define GL_SAMPLE_ALPHA_TO_ONE 0x809F
#define GL_SAMPLE_COVERAGE 0x80A0
#define GL_SAMPLE_MASK 0x8E51
#define GL_POLYGON_MODE 0x0B40
#define GL_FRONT_AND_BACK 0x0408
#define GL_FILL 0x1B02
#define GL_MAX_CLIP_DISTANCES 0x0D32
#define GL_CLIP_DISTANCE0 0x3000
#define GL_ONE 1
#define GL_ZERO 0
#define GL_ONE_MINUS_SRC_ALPHA 0x0303
#define GL_SRC_ALPHA 0x0302
#define GL_BLEND_SRC_RGB 0x80C9
#define GL_BLEND_DST_RGB 0x80C8
#define GL_BLEND_SRC_ALPHA 0x80CB
#define GL_BLEND_DST_ALPHA 0x80CA
#define GL_BLEND_EQUATION_RGB 0x8009
#define GL_BLEND_EQUATION_ALPHA 0x883D
#define GL_FUNC_ADD 0x8006
#define GL_VIEWPORT 0x0BA2
#define GL_SCISSOR_BOX 0x0C10
#define GL_COLOR_WRITEMASK 0x0C23
#define GL_COLOR_CLEAR_VALUE 0x0C22
#define GL_UNPACK_ALIGNMENT 0x0CF5
#define GL_UNPACK_ROW_LENGTH 0x0CF2
#define GL_UNPACK_SKIP_ROWS 0x0CF3
#define GL_UNPACK_SKIP_PIXELS 0x0CF4
#define GL_PIXEL_UNPACK_BUFFER 0x88EC
#define GL_PIXEL_UNPACK_BUFFER_BINDING 0x88EF
#define GL_MAX_TEXTURE_SIZE 0x0D33
#define GL_MAJOR_VERSION 0x821B
#define GL_MINOR_VERSION 0x821C
#define GL_VERSION 0x1F02
#define GL_RENDERER 0x1F01
#define GL_PACK_ALIGNMENT 0x0D05
#define GL_NO_ERROR 0

#define PG_GL_FUNCTIONS(X) \
 X(GLuint,CreateShader,(GLenum)) \
 X(void,ShaderSource,(GLuint,GLsizei,const GLchar *const *,const GLint *)) \
 X(void,CompileShader,(GLuint)) \
 X(void,GetShaderiv,(GLuint,GLenum,GLint *)) \
 X(void,GetShaderInfoLog,(GLuint,GLsizei,GLsizei *,GLchar *)) \
 X(void,DeleteShader,(GLuint)) \
 X(GLuint,CreateProgram,(void)) \
 X(void,AttachShader,(GLuint,GLuint)) \
 X(void,BindAttribLocation,(GLuint,GLuint,const GLchar *)) \
 X(void,LinkProgram,(GLuint)) \
 X(void,GetProgramiv,(GLuint,GLenum,GLint *)) \
 X(void,GetProgramInfoLog,(GLuint,GLsizei,GLsizei *,GLchar *)) \
 X(void,DeleteProgram,(GLuint)) \
 X(void,UseProgram,(GLuint)) \
 X(GLint,GetUniformLocation,(GLuint,const GLchar *)) \
 X(void,Uniform1i,(GLint,GLint)) \
 X(void,Uniform1f,(GLint,GLfloat)) \
 X(void,Uniform2f,(GLint,GLfloat,GLfloat)) \
 X(void,Uniform3f,(GLint,GLfloat,GLfloat,GLfloat)) \
 X(void,Uniform4f,(GLint,GLfloat,GLfloat,GLfloat,GLfloat)) \
 X(void,GenVertexArrays,(GLsizei,GLuint *)) \
 X(void,BindVertexArray,(GLuint)) \
 X(void,DeleteVertexArrays,(GLsizei,const GLuint *)) \
 X(void,GenBuffers,(GLsizei,GLuint *)) \
 X(void,BindBuffer,(GLenum,GLuint)) \
 X(void,BufferData,(GLenum,GLsizeiptr,const void *,GLenum)) \
 X(void,DeleteBuffers,(GLsizei,const GLuint *)) \
 X(void,EnableVertexAttribArray,(GLuint)) \
 X(void,VertexAttribPointer,(GLuint,GLint,GLenum,GLboolean,GLsizei,const void *)) \
 X(void,GenTextures,(GLsizei,GLuint *)) \
 X(void,BindTexture,(GLenum,GLuint)) \
 X(void,TexParameteri,(GLenum,GLenum,GLint)) \
 X(void,TexImage2D,(GLenum,GLint,GLint,GLsizei,GLsizei,GLint,GLenum,GLenum,const void *)) \
 X(void,TexSubImage2D,(GLenum,GLint,GLint,GLint,GLsizei,GLsizei,GLenum,GLenum,const void *)) \
 X(void,CopyTexSubImage2D,(GLenum,GLint,GLint,GLint,GLint,GLint,GLsizei,GLsizei)) \
 X(void,DeleteTextures,(GLsizei,const GLuint *)) \
 X(void,ActiveTexture,(GLenum)) \
 X(void,GenFramebuffers,(GLsizei,GLuint *)) \
 X(void,BindFramebuffer,(GLenum,GLuint)) \
 X(void,FramebufferTexture2D,(GLenum,GLenum,GLenum,GLuint,GLint)) \
 X(GLenum,CheckFramebufferStatus,(GLenum)) \
 X(void,DeleteFramebuffers,(GLsizei,const GLuint *)) \
 X(void,Viewport,(GLint,GLint,GLsizei,GLsizei)) \
 X(void,Scissor,(GLint,GLint,GLsizei,GLsizei)) \
 X(void,Enable,(GLenum)) \
 X(void,Disable,(GLenum)) \
 X(GLboolean,IsEnabled,(GLenum)) \
 X(void,BlendFuncSeparate,(GLenum,GLenum,GLenum,GLenum)) \
 X(void,BlendEquationSeparate,(GLenum,GLenum)) \
 X(void,ColorMask,(GLboolean,GLboolean,GLboolean,GLboolean)) \
 X(void,PolygonMode,(GLenum,GLenum)) \
 X(void,ClearColor,(GLfloat,GLfloat,GLfloat,GLfloat)) \
 X(void,Clear,(GLbitfield)) \
 X(void,DrawArrays,(GLenum,GLint,GLsizei)) \
 X(void,PixelStorei,(GLenum,GLint)) \
 X(void,GetIntegerv,(GLenum,GLint *)) \
 X(void,GetBooleanv,(GLenum,GLboolean *)) \
 X(void,GetFloatv,(GLenum,GLfloat *))

typedef struct {
#define PG_DECLARE_GL(type,name,args) type (PG_GL_CALL *name) args;
    PG_GL_FUNCTIONS(PG_DECLARE_GL)
#undef PG_DECLARE_GL
} pg_gl_api;
#endif
