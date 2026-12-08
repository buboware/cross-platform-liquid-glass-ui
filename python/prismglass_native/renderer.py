"""One native Qt/OpenGL compositor per scene; child widgets own input and text.

The native optical program shares its material model with the C/OpenGL and
Swift/Metal backends. No browser, JavaScript runtime, DOM capture, QWebEngine
or per-control GPU context is used.
"""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import ctypes
import json
import math
import time
import weakref

from PyQt6 import sip
from PyQt6.QtCore import Qt, QEvent, QPoint, QRectF, QTimer, pyqtSignal
from PyQt6.QtGui import (QColor, QFont, QImage, QLinearGradient, QPainter,
                         QPainterPath, QPalette, QPen, QRadialGradient, QSurfaceFormat)
from PyQt6.QtOpenGLWidgets import QOpenGLWidget
from PyQt6.QtWidgets import QApplication, QWidget, QLabel
from .model import Surface, DrawSurface, MATERIAL_DEFAULTS
from .dynamics import spinner_state, progress_state


def ensure_surface_format():
    """Call before QApplication; macOS requires a shared core-profile format."""
    if QApplication.instance() is not None:
        return
    fmt = QSurfaceFormat()
    fmt.setRenderableType(QSurfaceFormat.RenderableType.OpenGL)
    fmt.setVersion(3, 2)
    fmt.setProfile(QSurfaceFormat.OpenGLContextProfile.CoreProfile)
    fmt.setDepthBufferSize(0)
    fmt.setStencilBufferSize(0)
    fmt.setAlphaBufferSize(8)
    fmt.setSamples(0)
    fmt.setSwapInterval(1)
    QSurfaceFormat.setDefaultFormat(fmt)
    QApplication.setAttribute(Qt.ApplicationAttribute.AA_ShareOpenGLContexts)


def find_scene(widget):
    current = widget
    while current is not None:
        if isinstance(current, GlassScene):
            return current
        current = current.parentWidget()
    return None


def _resources():
    packaged = Path(__file__).parent / "resources"
    if packaged.is_dir():
        return packaged
    # Source checkout: release packaging copies Shared into package resources.
    shared = Path(__file__).resolve().parents[2] / "shared"
    if shared.is_dir():
        return shared
    raise FileNotFoundError("Prism native shader resources are missing; reinstall prismglass-native.")


def _rgba(image):
    image = image.convertToFormat(QImage.Format.Format_RGBA8888)
    ptr = image.constBits()
    ptr.setsize(image.sizeInBytes())
    return image, bytes(ptr)


def make_background(name, width, height, ratio=1., source=None):
    """Paint the original scene with QPainter, only when its inputs change."""
    pw, ph = max(1, round(width * ratio)), max(1, round(height * ratio))
    image = QImage(pw, ph, QImage.Format.Format_RGBA8888)
    image.fill(QColor("white"))
    p = QPainter(image)
    p.setRenderHint(QPainter.RenderHint.Antialiasing)
    p.setRenderHint(QPainter.RenderHint.SmoothPixmapTransform)
    p.scale(ratio, ratio)
    bounds = QRectF(0, 0, width, height)
    def radial(x, y, radius, color):
        g = QRadialGradient(x, y, radius)
        c = QColor(*color)
        g.setColorAt(0, c)
        c.setAlpha(0)
        g.setColorAt(1, c)
        p.fillRect(bounds, g)
    if name in ("garden", "custom") and source is not None and not source.isNull():
        scale = max(width / source.width(), height / source.height())
        w, h = source.width() * scale, source.height() * scale
        p.drawImage(QRectF((width - w)/2, (height - h)/2, w, h), source)
        p.fillRect(bounds, QColor(11, 31, 31, 64) if name == "garden" else QColor(255, 255, 255, 25))
    elif name == "grid":
        p.fillRect(bounds, QColor("#e8edef"))
        radial(width*.8, height*.2, width*.7, (175, 212, 238, 179))
        for step, color, line_width in [(32, QColor(57, 90, 112, 56), .65), (128, QColor(25, 59, 82, 92), 1.2)]:
            p.setPen(QPen(color, line_width))
            for x in range(0, width, step): p.drawLine(x, 0, x, height)
            for y in range(0, height, step): p.drawLine(0, y, width, y)
        font = QFont(); font.setPixelSize(int(min(width*.22, 240))); font.setWeight(QFont.Weight.DemiBold)
        p.setFont(font); p.setPen(QColor(27, 61, 80, 33))
        p.drawText(QPoint(int(width*.61), int(height*.74)), "Aa")
        for i, color in enumerate(("#213c56", "#5c96c9", "#a0c2c7", "#e7ab7a", "#f7e8bd")):
            p.fillRect(QRectF(width*.08+i*14, height*.59, 7, min(160, height*.23)), QColor(color))
    elif name != "paper":
        dark = name == "dusk"
        if dark:
            p.fillRect(bounds, QColor("#15172f"))
            for v in [(.78,.20,.62,(109,81,170,207)),(.19,.84,.67,(30,110,146,168)),(.96,.95,.5,(152,67,101,99))]:
                radial(width*v[0],height*v[1],width*v[2],v[3])
        else:
            g = QLinearGradient(0,0,width,height)
            for at, color in [(0,"#eaf3f5"),(.52,"#e2edf0"),(1,"#dce7ee")]:g.setColorAt(at,QColor(color))
            p.fillRect(bounds,g)
            for v in [(.17,.34,.67,(148,219,211,148)),(.84,.23,.56,(192,183,232,143)),(.79,.91,.42,(245,215,168,122)),(.51,.6,.39,(255,255,255,179))]:
                radial(width*v[0],height*v[1],width*v[2],v[3])
        for i, values in enumerate([(-.15,.86,.25,1.12,.37,-.17,1.18,.38,.13),(-.13,.10,.29,-.25,.55,1.14,1.19,.60,.095)]):
            a,b,c,d,e,f,g,h,j = values
            path=QPainterPath();path.moveTo(a*width,b*height);path.cubicTo(c*width,d*height,e*width,f*height,g*width,h*height)
            grad=QLinearGradient(0,height,width,0)
            stops = [(0,(154,100,155,31) if i else (100,208,222,41)),(.48,(180,198,239,43)),(1,(190,153,240,20))] if dark else [(0,(194,218,237,71) if i else (135,197,214,66)),(.52,(255,255,255,173)),(1,(212,205,241,82) if i else (183,211,229,64))]
            for at,color in stops:grad.setColorAt(at,QColor(*color))
            pen=QPen(grad,max(40,height*j));pen.setCapStyle(Qt.PenCapStyle.RoundCap);p.setPen(pen);p.drawPath(path)
        for i in range(6):
            offset=i*8
            path=QPainterPath();path.moveTo(-width*.12,height*.82+offset);path.cubicTo(width*.25,height*1.11+offset,width*.36,-height*.15+offset,width*1.17,height*.36+offset)
            color=QColor(185,207,239,round(255*(.15-i*.016))) if dark else QColor(64,117,143,round(255*(.13-i*.014)))
            p.setPen(QPen(color,1.3 if i==0 else .65));p.drawPath(path)
    p.end()
    if name == "paper":
        small=QImage(1,1,QImage.Format.Format_RGBA8888);small.fill(QColor("white"))
        return image, small
    # The shared GPU prefilter is generated once per backdrop revision.
    return image, None


class GLRenderer:
    """OpenGL backend, also usable in an offscreen context by validation tools."""
    def __init__(self):
        from OpenGL import GL
        self.gl = GL
        self.root = _resources()
        self.profiles = json.loads((self.root / "profiles.json").read_text())
        self.layout = json.loads((self.root / "uniform_layout.json").read_text())["uniforms"]
        self.program = self._program((self.root/"shaders/prism.vert").read_text(), (self.root/"shaders/prism.frag").read_text())
        self.blit = self._program((self.root/"shaders/copy.vert").read_text(), (self.root/"shaders/copy.frag").read_text())
        self.locations={u["name"]:GL.glGetUniformLocation(self.program,u["name"]) for u in self.layout}
        self.values={}
        self.vao=GL.glGenVertexArrays(1);GL.glBindVertexArray(self.vao)
        self.vbo=GL.glGenBuffers(1);GL.glBindBuffer(GL.GL_ARRAY_BUFFER,self.vbo)
        vertices=(ctypes.c_float*12)(0,0,1,0,0,1,0,1,1,0,1,1)
        GL.glBufferData(GL.GL_ARRAY_BUFFER,ctypes.sizeof(vertices),vertices,GL.GL_STATIC_DRAW)
        for program in (self.program,self.blit):
            loc=GL.glGetAttribLocation(program,"aPosition")
            GL.glEnableVertexAttribArray(loc);GL.glVertexAttribPointer(loc,2,GL.GL_FLOAT,False,0,ctypes.c_void_p(0))
        self.backdrop=self._texture();self.soft=self._texture();self.optics=self._texture();self.prefix=self._texture();self.empty=self._texture()
        GL.glBindTexture(GL.GL_TEXTURE_2D,self.empty);GL.glTexImage2D(GL.GL_TEXTURE_2D,0,GL.GL_RGBA8,1,1,0,GL.GL_RGBA,GL.GL_UNSIGNED_BYTE,bytes(4))
        self.fbo=GL.glGenFramebuffers(1)
        self.carriers={};self.size=(0,0);self.frame_signature=None;self.prefix_signature=None;self.scene_signature=None
        self.frames=0;self.draw_calls=0;self.cache_hits=0;self.prefix_hits=0;self.cpu_ms=0.;self.background_bytes=0
        self.damage_hits=0;self.last_damage_fraction=1.;self._texture_sizes={}
        self.driver=GL.glGetString(GL.GL_RENDERER).decode(errors="replace")
        self.version=GL.glGetString(GL.GL_VERSION).decode(errors="replace")
        GL.glUseProgram(self.program)
        for unit,name in enumerate(("uBackdrop","uSoft","uCarrier")):
            GL.glUniform1i(GL.glGetUniformLocation(self.program,name),unit)
        for u in self.layout:
            n={"float":1,"vec2":2,"vec3":3,"vec4":4}[u["type"]]
            self.uniform(u["name"],*u["default"][:n])
        GL.glUseProgram(self.blit);GL.glUniform1i(GL.glGetUniformLocation(self.blit,"image"),0)
        self._flip_location=GL.glGetUniformLocation(self.blit,"flipY")
        self._texel_location=GL.glGetUniformLocation(self.blit,"texel")

    def _program(self,vertex,fragment):
        gl=self.gl; shaders=[];program=None
        try:
            for kind,source in [(gl.GL_VERTEX_SHADER,vertex),(gl.GL_FRAGMENT_SHADER,fragment)]:
                shader=gl.glCreateShader(kind);shaders.append(shader);gl.glShaderSource(shader,source);gl.glCompileShader(shader)
                if not gl.glGetShaderiv(shader,gl.GL_COMPILE_STATUS):raise RuntimeError(gl.glGetShaderInfoLog(shader).decode(errors="replace"))
            program=gl.glCreateProgram()
            for shader in shaders:gl.glAttachShader(program,shader)
            gl.glBindAttribLocation(program,0,"aPosition");gl.glLinkProgram(program)
            if not gl.glGetProgramiv(program,gl.GL_LINK_STATUS):raise RuntimeError(gl.glGetProgramInfoLog(program).decode(errors="replace"))
            return program
        except Exception:
            if program:gl.glDeleteProgram(program)
            raise
        finally:
            for shader in shaders:gl.glDeleteShader(shader)

    def _texture(self):
        gl=self.gl;texture=gl.glGenTextures(1);gl.glBindTexture(gl.GL_TEXTURE_2D,texture)
        for flag,value in [(gl.GL_TEXTURE_MIN_FILTER,gl.GL_LINEAR),(gl.GL_TEXTURE_MAG_FILTER,gl.GL_LINEAR),(gl.GL_TEXTURE_WRAP_S,gl.GL_CLAMP_TO_EDGE),(gl.GL_TEXTURE_WRAP_T,gl.GL_CLAMP_TO_EDGE)]:gl.glTexParameteri(gl.GL_TEXTURE_2D,flag,value)
        return texture

    def uniform(self,name,*values):
        loc=self.locations.get(name,-1)
        if loc < 0:return
        values=tuple(float(v) for v in values)
        if self.values.get(name)==values:return
        self.values[name]=values
        getattr(self.gl,f"glUniform{len(values)}f")(loc,*values)

    def _upload(self,texture,image):
        gl=self.gl;image=image.convertToFormat(QImage.Format.Format_RGBA8888)
        gl.glBindTexture(gl.GL_TEXTURE_2D,texture)
        gl.glBindBuffer(gl.GL_PIXEL_UNPACK_BUFFER,0)
        gl.glPixelStorei(gl.GL_UNPACK_ALIGNMENT,1)
        gl.glPixelStorei(gl.GL_UNPACK_ROW_LENGTH,image.bytesPerLine()//4)
        gl.glPixelStorei(gl.GL_UNPACK_SKIP_ROWS,0);gl.glPixelStorei(gl.GL_UNPACK_SKIP_PIXELS,0)
        size=(image.width(),image.height())
        if self._texture_sizes.get(texture)!=size:
            gl.glTexImage2D(gl.GL_TEXTURE_2D,0,gl.GL_RGBA8,*size,0,gl.GL_RGBA,gl.GL_UNSIGNED_BYTE,None)
            self._texture_sizes[texture]=size
        # Client memory is consumed before this call returns (no pixel-unpack
        # buffer is bound). Keep QImage alive and avoid a second bytes copy.
        gl.glTexSubImage2D(gl.GL_TEXTURE_2D,0,0,0,*size,gl.GL_RGBA,gl.GL_UNSIGNED_BYTE,ctypes.c_void_p(int(image.constBits())))
        gl.glPixelStorei(gl.GL_UNPACK_ROW_LENGTH,0)

    def _image(self,texture,flip,dx=0.,dy=0.):
        gl=self.gl;gl.glUseProgram(self.blit);gl.glActiveTexture(gl.GL_TEXTURE0);gl.glBindTexture(gl.GL_TEXTURE_2D,texture)
        gl.glUniform1f(self._flip_location,float(flip));gl.glUniform2f(self._texel_location,dx,dy);gl.glDrawArrays(gl.GL_TRIANGLES,0,6)

    def _capture(self,texture,w,h):
        gl=self.gl;gl.glActiveTexture(gl.GL_TEXTURE2);gl.glBindTexture(gl.GL_TEXTURE_2D,texture)
        gl.glCopyTexSubImage2D(gl.GL_TEXTURE_2D,0,0,0,0,0,w,h)

    @staticmethod
    def _signature(item):
        s=item.surface
        # Native scalar equality avoids formatting a large dataclass string for
        # every visible control on every animation frame. Local rect is already
        # represented by the mapped scene rect below.
        return (item.key,item.parent_key,(item.rect.x(),item.rect.y(),item.rect.width(),item.rect.height()),(item.clip.x(),item.clip.y(),item.clip.width(),item.clip.height()),tuple(value for name,value in vars(s).items() if name!="rect"))

    @staticmethod
    def _bounds(signature,ratio,w,h):
        x,y,rw,rh=signature[2];cx,cy,cw,ch=signature[3]
        sx,sy=ratio if isinstance(ratio,tuple) else (ratio,ratio)
        return (max(0,math.floor((x-12)*sx),math.ceil(cx*sx)),
                max(0,math.floor((y-12)*sy),math.ceil(cy*sy)),
                min(w,math.ceil((x+rw+12)*sx),math.floor((cx+cw)*sx)),
                min(h,math.ceil((y+rh+12)*sy),math.floor((cy+ch)*sy)))

    def _damage(self,common,signatures,ratio,w,h,live_parents):
        """Return a safe dirty rectangle, or None when a full redraw is needed.

        A carrier samples all earlier optical surfaces. Changes below a later
        carrier therefore invalidate its descendants too, even when they lie
        outside the directly changed control. Retained carrier textures are
        patched only inside this rectangle, never copied with old child pixels.
        """
        previous=self.frame_signature
        if previous is None or previous[0]!=common:return None
        old=previous[1]
        if tuple(s[0] for s in old)!=tuple(s[0] for s in signatures):return None
        changed={i for i,(a,b) in enumerate(zip(old,signatures)) if a!=b}
        if not changed:return None
        # Slider/switch knobs sample the same owner's analytic track uniforms.
        owners={signatures[i][0][0] for i in changed}
        changed.update(i for i,s in enumerate(signatures) if s[0][0] in owners)
        # A resized/reparented carrier needs a coherent new snapshot allocation.
        if any(signatures[i][0] in live_parents and old[i][1:4]!=signatures[i][1:4] for i in changed):return None
        bounds=[self._bounds(s,ratio,w,h) for s in signatures]
        damage=[w,h,0,0]
        def include(rect):
            if rect[2]>rect[0] and rect[3]>rect[1]:
                damage[0]=min(damage[0],rect[0]);damage[1]=min(damage[1],rect[1])
                damage[2]=max(damage[2],rect[2]);damage[3]=max(damage[3],rect[3])
        for index in changed:include(bounds[index]);include(self._bounds(old[index],ratio,w,h))
        # Monotonic expansion, bounded by the number of visible surfaces.
        while True:
            before=len(changed)
            first=min(changed)
            affected_parents=set()
            for index,signature in enumerate(signatures):
                b=bounds[index]
                if signature[0] in live_parents and index>=first and b[0]<damage[2] and b[2]>damage[0] and b[1]<damage[3] and b[3]>damage[1]:
                    affected_parents.add(signature[0])
            for index,signature in enumerate(signatures):
                if signature[1] in affected_parents and index not in changed:
                    changed.add(index);include(bounds[index])
            if len(changed)==before:break
        area=max(0,damage[2]-damage[0])*max(0,damage[3]-damage[1])
        if not area or area>=w*h*.82:return None
        return tuple(damage)

    def render(self,items,width,height,ratio,target,target_size,background,soft,revision,scene,options,animated,dark=False):
        gl=self.gl;started=time.perf_counter();w,h=max(1,round(width*ratio)),max(1,round(height*ratio))
        sx,sy=w/max(1,width),h/max(1,height);pixel_ratio=(sx,sy)
        gl.glBindVertexArray(self.vao);gl.glDisable(gl.GL_DEPTH_TEST);gl.glDisable(gl.GL_CULL_FACE)
        gl.glDisable(gl.GL_FRAMEBUFFER_SRGB)
        changed_size=self.size!=(w,h)
        if changed_size:
            for texture in (self.optics,self.prefix):
                gl.glBindTexture(gl.GL_TEXTURE_2D,texture);gl.glTexImage2D(gl.GL_TEXTURE_2D,0,gl.GL_RGBA8,w,h,0,gl.GL_RGBA,gl.GL_UNSIGNED_BYTE,None)
            self.size=(w,h);self.frame_signature=self.prefix_signature=None
        scene_sig=(revision,w,h,width,height,background.width(),background.height())
        if self.scene_signature!=scene_sig:
            gl.glActiveTexture(gl.GL_TEXTURE0);self._upload(self.backdrop,background)
            bw,bh=background.width(),background.height()
            sw,sh=max(1,(bw+3)//4),max(1,(bh+3)//4)
            gl.glActiveTexture(gl.GL_TEXTURE1)
            if soft is not None: # optional explicit prefiltered input (compatibility)
                self._upload(self.soft,soft);sw,sh=soft.width(),soft.height()
            else:
                gl.glBindTexture(gl.GL_TEXTURE_2D,self.soft)
                if self._texture_sizes.get(self.soft)!=(sw,sh):
                    gl.glTexImage2D(gl.GL_TEXTURE_2D,0,gl.GL_RGBA8,sw,sh,0,gl.GL_RGBA,gl.GL_UNSIGNED_BYTE,None)
                    self._texture_sizes[self.soft]=(sw,sh)
                gl.glBindFramebuffer(gl.GL_FRAMEBUFFER,self.fbo)
                gl.glFramebufferTexture2D(gl.GL_FRAMEBUFFER,gl.GL_COLOR_ATTACHMENT0,gl.GL_TEXTURE_2D,self.soft,0)
                if gl.glCheckFramebufferStatus(gl.GL_FRAMEBUFFER)!=gl.GL_FRAMEBUFFER_COMPLETE:raise RuntimeError("Native soft framebuffer is incomplete")
                gl.glViewport(0,0,sw,sh);gl.glDisable(gl.GL_BLEND);gl.glDisable(gl.GL_SCISSOR_TEST)
                self._image(self.backdrop,True,4./bw,4./bh)
            self.background_bytes=(bw*bh+sw*sh)*4
            self.scene_signature=scene_sig;self.frame_signature=self.prefix_signature=None
        live_parents={i.parent_key for i in items if i.parent_key is not None}
        common=(scene_sig,tuple(sorted(options.items())),tuple(sorted(live_parents)),bool(dark),scene)
        signatures=tuple(self._signature(i) for i in items)
        tracks={i.key[0]:i for i in items if i.surface.shape=="track"}
        frame_sig=(common,signatures)
        self.draw_calls=0;self.last_damage_fraction=0.
        for key in list(self.carriers):
            if key not in live_parents:
                gl.glDeleteTextures([self.carriers.pop(key)[0]])
        if frame_sig != self.frame_signature:
            damage=self._damage(common,signatures,pixel_ratio,w,h,live_parents)
            if damage is not None:
                self.damage_hits+=1;self.prefix_signature=None
                self.last_damage_fraction=(damage[2]-damage[0])*(damage[3]-damage[1])/(w*h)
            else:self.last_damage_fraction=1.
            gl.glBindFramebuffer(gl.GL_FRAMEBUFFER,self.fbo)
            gl.glFramebufferTexture2D(gl.GL_FRAMEBUFFER,gl.GL_COLOR_ATTACHMENT0,gl.GL_TEXTURE_2D,self.optics,0)
            if gl.glCheckFramebufferStatus(gl.GL_FRAMEBUFFER)!=gl.GL_FRAMEBUFFER_COMPLETE:raise RuntimeError("Native optical framebuffer is incomplete")
            gl.glViewport(0,0,w,h)
            if damage is None:gl.glDisable(gl.GL_SCISSOR_TEST)
            else:
                gl.glEnable(gl.GL_SCISSOR_TEST)
                gl.glScissor(damage[0],h-damage[3],damage[2]-damage[0],damage[3]-damage[1])
            gl.glClearColor(0,0,0,0);gl.glClear(gl.GL_COLOR_BUFFER_BIT)
            prefix_count=next((n for n,item in enumerate(items) if item.key[0] in animated),len(items))
            prefix_sig=(common,signatures[:prefix_count])
            prefix_hit=damage is None and prefix_count>0 and self.prefix_signature==prefix_sig
            gl.glEnable(gl.GL_BLEND);gl.glBlendFunc(gl.GL_ONE,gl.GL_ONE_MINUS_SRC_ALPHA)
            if prefix_hit:
                self._image(self.prefix,True);self.prefix_hits+=1
            start=prefix_count if prefix_hit else 0
            gl.glUseProgram(self.program)
            self.uniform("uViewport",width,height);self.uniform("uPatchPass",0);self.uniform("uPadding",12)
            self.uniform("uRefraction",options["refraction"]);self.uniform("uRoughness",options["roughness"]);self.uniform("uDispersion",options["dispersion"])
            self.uniform("uRenderQuality",{"eco":-1,"auto":0,"high":1}.get(options.get("quality"),0))
            dark=dark or scene in ("garden","dusk")
            self.uniform("uDark",int(dark));self.uniform("uPaper",int(scene=="paper"))
            for unit,texture in [(0,self.backdrop),(1,self.soft)]:gl.glActiveTexture(gl.GL_TEXTURE0+unit);gl.glBindTexture(gl.GL_TEXTURE_2D,texture)
            gl.glEnable(gl.GL_SCISSOR_TEST)
            for index in range(start,len(items)):
                if damage is None and index==prefix_count and not prefix_hit:
                    self._capture(self.prefix,w,h);self.prefix_signature=prefix_sig
                item=items[index];s=item.surface;r=item.rect;c=item.clip
                left,top,right,bottom=self._bounds(signatures[index],pixel_ratio,w,h)
                if damage is not None:
                    left=max(left,damage[0]);top=max(top,damage[1]);right=min(right,damage[2]);bottom=min(bottom,damage[3])
                if right<=left or bottom<=top:continue
                gl.glScissor(left,h-bottom,right-left,bottom-top)
                carrier=self.carriers.get(item.parent_key)
                # Base button styles adapt to their actual optical parent;
                # explicitly chosen profiles remain under caller control.
                profile_name=s.profile
                if carrier and profile_name in ("button-text","button-icon"):
                    profile_name+="-light"
                profile=self.profiles.get(profile_name,self.profiles["control"])
                self.uniform("uRect",r.x(),r.y(),r.width(),r.height());self.uniform("uRadius",min(s.radius,min(r.width(),r.height())/2))
                self.uniform("uDepth",options["depth"]*profile["depth"]*s.depth_scale);self.uniform("uRearRatio",profile.get("rear",0))
                self.uniform("uOpticalShape",profile.get("heightRatio",.23),profile.get("shoulderRatio",.48),profile.get("crownStrength",.26),profile.get("rearRatio",.12))
                self.uniform("uMaterial",{"clear":0,"soft":1,"tinted":2}.get(s.material,0));self.uniform("uTint",*s.tint)
                self.uniform("uSurfaceFinish",profile["reflection"],profile["scattering"],1 if s.radius<8 else 0)
                self.uniform("uIdentityFinish",profile.get("identity",0),profile.get("tint",0),profile.get("crown",0))
                self.uniform("uThinSurface",profile.get("thin",0));self.uniform("uEdgeSoftness",profile.get("edge",.24))
                self.uniform("uOpacity",s.opacity*profile.get("opacity",1));self.uniform("uShapePower",*s.shape_power);self.uniform("uCornerIntegration",s.corner_integration)
                response=profile.get("motion",1)
                self.uniform("uFluid",min(1,max(0,s.press))*response,s.impulse*response,s.phase,0)
                self.uniform("uTouch",*s.touch);self.uniform("uVelocity",*(v*response for v in s.velocity));self.uniform("uTilt",*(v*response for v in s.tilt));self.uniform("uActive",s.active)
                gl.glActiveTexture(gl.GL_TEXTURE2);gl.glBindTexture(gl.GL_TEXTURE_2D,carrier[0] if carrier else self.empty)
                self.uniform("uCarrierRect",*(carrier[1] if carrier else (0,0,0,0)))
                self.uniform("uCarrierScale",*(
                    (carrier[2]/carrier[4],carrier[3]/carrier[5],1/carrier[4],1/carrier[5])
                    if carrier else (1,1,1,1)))
                interior=bool(profile.get("thin") or profile.get("interior")) or s.shape in ("spinner","progress")
                nested=bool(carrier)
                self.uniform("uNestedSurface",int(nested));self.uniform("uInteriorSurface",int(interior))
                self.uniform("uVeilPass",int(s.veil));self.uniform("uVeilStrength",s.veil_strength)
                self.uniform("uTrackPass",int(s.shape=="track"))
                track=tracks.get(item.key[0])
                if track:
                    tr=track.rect;ts=track.surface
                    self.uniform("uSubstrateRect",tr.x(),tr.y(),tr.width(),tr.height());self.uniform("uSubstrateShape",ts.radius,tr.width()*ts.fill)
                    self.uniform("uSubstrateTrack",*((.86,.89,.92,.14) if dark else (.3,.36,.42,.12)))
                    self.uniform("uSubstrateFill",*((.83,.88,.92,.43) if dark else (.39,.47,.55,.42)))
                else:self.uniform("uSubstrateRect",0,0,0,0)
                spinner=s.shape=="spinner";tail,sweep,thickness,flow=spinner_state(s.phase,s.reduced_motion) if spinner else (0,3.8,1,0)
                self.uniform("uSpinner",int(spinner),tail,int(nested))
                self.uniform("uSpinnerMorph",sweep,thickness,flow)
                progress=s.shape=="progress"
                begin,end,speed,pos=progress_state(s.progress,s.phase,s.velocity[0],s.reduced_motion) if progress else (0,0,0,0)
                self.uniform("uProgress",int(progress),begin,end,int(nested));self.uniform("uProgressMotion",speed,pos)
                gl.glDrawArrays(gl.GL_TRIANGLES,0,6);self.draw_calls+=1
                if item.key in live_parents:
                    # Capture only each visible carrier's rectangle, before its children.
                    cl,ct,cr,cb=self._bounds(signatures[index],pixel_ratio,w,h);cw,ch=cr-cl,cb-ct
                    if cw>0 and ch>0:
                        old=self.carriers.get(item.key);texture=old[0] if old else self._texture()
                        gl.glActiveTexture(gl.GL_TEXTURE2);gl.glBindTexture(gl.GL_TEXTURE_2D,texture)
                        # Grow in blocks; scrolling an edge by one pixel must not
                        # repeatedly allocate a new GPU texture.
                        capw=max(old[4] if old else 0,math.ceil(cw/64)*64)
                        caph=max(old[5] if old else 0,math.ceil(ch/64)*64)
                        if not old or (old[4],old[5])!=(capw,caph):gl.glTexImage2D(gl.GL_TEXTURE_2D,0,gl.GL_RGBA8,capw,caph,0,gl.GL_RGBA,gl.GL_UNSIGNED_BYTE,None)
                        # Outside the dirty rectangle optics still includes the
                        # old children. Copying that whole image into a carrier
                        # would feed a button back into its own transmission.
                        pl,pt,pr,pb=cl,ct,cr,cb
                        if damage is not None:
                            pl=max(pl,damage[0]);pt=max(pt,damage[1]);pr=min(pr,damage[2]);pb=min(pb,damage[3])
                        if pr>pl and pb>pt:
                            gl.glCopyTexSubImage2D(gl.GL_TEXTURE_2D,0,pl-cl,cb-pb,pl,h-pb,pr-pl,pb-pt)
                        self.carriers[item.key]=(texture,(cl/sx,ct/sy,cw/sx,ch/sy),cw,ch,capw,caph)
            if damage is None and prefix_count==len(items) and not prefix_hit:
                self._capture(self.prefix,w,h);self.prefix_signature=prefix_sig
            self.frame_signature=frame_sig
        else:self.cache_hits+=1
        gl.glBindFramebuffer(gl.GL_FRAMEBUFFER,target);gl.glViewport(0,0,*target_size);gl.glDisable(gl.GL_SCISSOR_TEST)
        gl.glDisable(gl.GL_BLEND);self._image(self.backdrop,False)
        gl.glEnable(gl.GL_BLEND);gl.glBlendFunc(gl.GL_ONE,gl.GL_ONE_MINUS_SRC_ALPHA);self._image(self.optics,True)
        gl.glBindVertexArray(0);gl.glUseProgram(0);gl.glActiveTexture(gl.GL_TEXTURE0)
        self.frames+=1;self.cpu_ms=(time.perf_counter()-started)*1000

    @property
    def texture_bytes(self):
        return self.background_bytes+self.size[0]*self.size[1]*8+sum(v[4]*v[5]*4 for v in self.carriers.values())+4

    def destroy(self):
        gl=self.gl
        gl.glDeleteTextures([self.backdrop,self.soft,self.optics,self.prefix,self.empty]+[v[0] for v in self.carriers.values()]);self.carriers.clear()
        gl.glDeleteFramebuffers(1,[self.fbo]);gl.glDeleteBuffers(1,[self.vbo]);gl.glDeleteVertexArrays(1,[self.vao])
        gl.glDeleteProgram(self.program);gl.glDeleteProgram(self.blit)


@dataclass
class _Registration:
    widget: object
    provider: object
    weak_provider: bool
    def surfaces(self):
        call=self.provider() if self.weak_provider else self.provider
        return call() if call else []


class _OpticalCanvas(QOpenGLWidget):
    def __init__(self,scene):
        super().__init__(scene);self.scene=weakref.ref(scene);self.backend=None
        self.setAttribute(Qt.WidgetAttribute.WA_TransparentForMouseEvents)
        self.setFocusPolicy(Qt.FocusPolicy.NoFocus)
        self.setUpdateBehavior(QOpenGLWidget.UpdateBehavior.NoPartialUpdate)

    def initializeGL(self):
        scene=self.scene()
        try:
            self.backend=GLRenderer();self.context().aboutToBeDestroyed.connect(self.cleanup)
            if scene:scene._error=None;scene.ready.emit()
        except Exception as error:
            if scene:scene._fail(str(error))

    def paintGL(self):
        scene=self.scene()
        if not scene or not self.backend:return
        try:
            ratio=min(self.devicePixelRatioF(),{"eco":1.,"auto":1.7,"high":2.}.get(scene.options["quality"],1.7))
            scene._prepare_background(ratio)
            items=scene._collect()
            self.backend.render(items,self.width(),self.height(),ratio,self.defaultFramebufferObject(),(round(self.width()*self.devicePixelRatioF()),round(self.height()*self.devicePixelRatioF())),scene._background_image,scene._soft,scene._revision,scene.scene_name,scene.options,set(scene._animations),scene.custom_dark if scene.scene_name=="custom" else False)
        except Exception as error:scene._fail(str(error))

    def cleanup(self):
        if self.backend:
            self.makeCurrent()
            try:self.backend.destroy()
            finally:self.backend=None;self.doneCurrent()


class GlassScene(QWidget):
    """A normal QWidget parent for native controls and one optical canvas.

    Use Qt layouts directly on this widget. Set a QImage background to refract
    your map/image content; this does not capture arbitrary sibling windows.
    """
    ready=pyqtSignal()
    errorOccurred=pyqtSignal(str)
    reducedMotionChanged=pyqtSignal(bool)
    sceneChanged=pyqtSignal(str)

    def __init__(self,parent=None,scene="paper"):
        super().__init__(parent)
        self.scene_name=scene;self.options=dict(MATERIAL_DEFAULTS);self.reduced_motion=False;self.custom_dark=False
        self._registry={};self._animations={};self._watched=weakref.WeakSet();self._geometry_dirty=True;self._visible=[]
        self._revision=0;self._bg_key=None;self._background_image=None;self._soft=None;self._source=None;self._garden=None;self._error=None
        self._timer=QTimer(self);self._timer.setTimerType(Qt.TimerType.PreciseTimer);self._timer.setInterval(16);self._timer.timeout.connect(self._tick);self._last_tick=time.perf_counter()
        self._canvas=_OpticalCanvas(self);self._canvas.setGeometry(self.rect());self._canvas.lower()
        self._error_label=QLabel(self);self._error_label.setWordWrap(True);self._error_label.setStyleSheet("color:#9b3948;background:#fff1f1;padding:16px;border-radius:12px;");self._error_label.hide()
        self.setAutoFillBackground(False);self.set_scene(scene)

    def register(self,widget,provider):
        key=id(widget)
        bound=getattr(provider,"__self__",None) is not None
        self._registry[key]=_Registration(weakref.ref(widget),weakref.WeakMethod(provider) if bound else provider,bound)
        scene_ref=weakref.ref(self)
        def removed(_=None,k=key):
            scene=scene_ref()
            if scene is not None and not sip.isdeleted(scene):scene.unregister(k)
        widget.destroyed.connect(removed)
        ancestor=widget
        while ancestor is not None and ancestor is not self:
            if ancestor not in self._watched:ancestor.installEventFilter(self);self._watched.add(ancestor)
            ancestor=ancestor.parentWidget()
        self.invalidate_geometry()

    def unregister(self,widget):
        key=widget if isinstance(widget,int) else id(widget)
        self._registry.pop(key,None);self._animations.pop(key,None);self.invalidate_geometry()

    def invalidate(self):
        if not sip.isdeleted(self._canvas):self._canvas.update()

    def invalidate_geometry(self):
        self._geometry_dirty=True;self.invalidate()

    def animate(self,owner,callback):
        if self._error:return
        bound=getattr(callback,"__self__",None) is not None
        key=id(owner)
        self._animations[key]=(weakref.ref(owner),weakref.WeakMethod(callback) if bound else callback,bound)
        # Surface collection also calls animate() for visible indicators. A
        # synchronous invalidate here self-schedules paint at GPU speed.
        # The shared timer alone schedules subsequent animation frames.
        if not self._timer.isActive() and self.isVisible():self._last_tick=time.perf_counter();self._timer.start()

    def stop_animation(self,owner):
        self._animations.pop(id(owner),None)
        if not self._animations:self._timer.stop()

    def _tick(self):
        now=time.perf_counter();dt=min(.1,max(.001,now-self._last_tick));self._last_tick=now;active=False
        for key,(owner_ref,callback_ref,bound) in list(self._animations.items()):
            owner=owner_ref();callback=callback_ref() if bound else callback_ref
            if owner is None or sip.isdeleted(owner) or callback is None:self._animations.pop(key,None);continue
            if not owner.isVisible() or owner.visibleRegion().isEmpty():
                # Snap finite motion while clipped; retain continuous clock registration for resume.
                if hasattr(owner,"_glass_targets"):
                    owner._glass_targets["press"]=0.;owner._glass_values.update(owner._glass_targets)
                    owner._glass_velocities=dict.fromkeys(owner._glass_targets,0.)
                if hasattr(owner,"_glass_has_continuous") and not owner._glass_has_continuous():
                    self._animations.pop(key,None)
                continue
            active=True
            try:keep=callback(dt)
            except Exception as error:self._animations.pop(key,None);self._fail(f"Animation callback: {error}");continue
            if not keep:self._animations.pop(key,None)
        if not self._animations or not active:self._timer.stop()
        if active:self.invalidate()

    def eventFilter(self,obj,event):
        if event.type() in (QEvent.Type.Move,QEvent.Type.Resize,QEvent.Type.Show,QEvent.Type.Hide,QEvent.Type.ParentChange,QEvent.Type.LayoutRequest,QEvent.Type.ZOrderChange):
            self.invalidate_geometry()
            if self._animations and self.isVisible() and not self._timer.isActive():self._last_tick=time.perf_counter();self._timer.start()
        return False

    def _collect(self):
        if self._geometry_dirty:
            visible=[];sequence=[]
            def walk(widget):
                for child in widget.children():
                    if isinstance(child,QWidget) and child not in (self._canvas,self._error_label):
                        if id(child) in self._registry:sequence.append(id(child))
                        walk(child)
            walk(self)
            scene_bounds=QRectF(self.rect())
            for key in sequence:
                reg=self._registry.get(key);widget=reg.widget() if reg else None
                if widget is None or sip.isdeleted(widget) or not widget.isVisibleTo(self):continue
                # Qt visibleRegion respects scroll-view clipping, tabs and hidden pages.
                region=widget.visibleRegion()
                if region.isEmpty():continue
                origin=widget.mapTo(self,QPoint(0,0));clip=QRectF(region.boundingRect()).translated(float(origin.x()),float(origin.y())).intersected(scene_bounds)
                if clip.isEmpty():continue
                parent=widget.parentWidget();parent_keys=[]
                while parent is not None and parent is not self:
                    if id(parent) in self._registry:parent_keys.append(id(parent))
                    parent=parent.parentWidget()
                visible.append((key,reg,origin,clip,parent_keys))
            self._visible=visible;self._geometry_dirty=False
        result=[];carriers={}
        for key,reg,origin,clip,parents in self._visible:
            widget=reg.widget()
            if widget is None or sip.isdeleted(widget):self._geometry_dirty=True;continue
            surfaces=reg.surfaces()
            for n,surface in enumerate(surfaces):
                if not isinstance(surface,Surface):raise TypeError("Surface provider must return Surface objects")
                rect=QRectF(surface.rect).translated(float(origin.x()),float(origin.y()))
                if rect.width()<=0 or rect.height()<=0 or not rect.adjusted(-12,-12,12,12).intersects(clip):continue
                parent_key=next((carriers[p] for p in parents if p in carriers),None)
                result.append(DrawSurface(surface,rect,clip,(key,n),parent_key))
                if surface.profile in ("card","panel") or surface.veil:carriers[key]=(key,n)
        return result

    def set_scene(self,name):
        if name not in ("paper","garden","grid","aurora","dusk","custom"):raise ValueError(f"Unknown scene: {name}")
        self.scene_name=name;dark=name in ("garden","dusk") or (name=="custom" and self.custom_dark)
        palette=QPalette();ink=QColor("#f3fafb" if dark else "#263340")
        for role in (QPalette.ColorRole.WindowText,QPalette.ColorRole.Text,QPalette.ColorRole.ButtonText):palette.setColor(role,ink)
        palette.setColor(QPalette.ColorRole.Window,QColor("#1f3742" if dark else "#ffffff"));palette.setColor(QPalette.ColorRole.Base,QColor("#213541" if dark else "#f4f7f9"))
        palette.setColor(QPalette.ColorRole.Highlight,QColor("#7d8f9e"));palette.setColor(QPalette.ColorRole.HighlightedText,QColor("white"))
        palette.setColor(QPalette.ColorRole.PlaceholderText,QColor("#b5c6ce" if dark else "#7a8691"))
        self.setPalette(palette);self._revision+=1;self._bg_key=None;self.invalidate();self.sceneChanged.emit(name)

    def set_background(self,source,*,dark=None):
        image=QImage(str(source)) if isinstance(source,(str,Path)) else QImage(source)
        if image.isNull():raise ValueError("Cannot decode the supplied native background image")
        if dark is None:
            sample=image.scaled(32,32,Qt.AspectRatioMode.IgnoreAspectRatio,Qt.TransformationMode.SmoothTransformation)
            _,pixels=_rgba(sample)
            light=sum(.2126*pixels[i]+.7152*pixels[i+1]+.0722*pixels[i+2] for i in range(0,len(pixels),4))/1024
            dark=light<128
        theme_changed=self.scene_name!="custom" or self.custom_dark!=bool(dark)
        self.custom_dark=bool(dark);self._source=image
        if theme_changed:self.set_scene("custom")
        else:
            # A map/video frame changes pixels, not every descendant's palette
            # or native style. Explicit calls always mark new pixels, including
            # externally backed QImages whose cacheKey does not change when the
            # host updates its video buffer.
            self._revision+=1;self._bg_key=None;self.invalidate()

    def set_material(self,**options):
        for key,value in options.items():
            if key=="quality":
                if value not in ("auto","high","eco"):raise ValueError("quality must be auto, high or eco")
            elif key in ("refraction","dispersion","roughness","depth"):
                value=float(value)
                if not math.isfinite(value) or value<0:raise ValueError(f"Invalid {key}")
                value=min(value,1 if key=="roughness" else 3)
            else:raise ValueError(f"Unknown material option: {key}")
            self.options[key]=value
        self.invalidate()

    def set_reduced_motion(self,enabled):
        enabled=bool(enabled)
        if self.reduced_motion==enabled:return
        self.reduced_motion=enabled;self.reducedMotionChanged.emit(enabled);self.invalidate()

    def _prepare_background(self,ratio):
        key=(self.scene_name,self.width(),self.height(),ratio,self._revision)
        if key==self._bg_key:return
        source=self._source
        if self.scene_name=="garden":
            if self._garden is None:self._garden=QImage(str(_resources()/"assets/garden.png"))
            source=self._garden
        self._background_image,self._soft=make_background(self.scene_name,self.width(),self.height(),ratio,source)
        self._bg_key=key

    def _fail(self,message):
        self._timer.stop();self._animations.clear()
        if self._error==message:return
        self._error=message
        self._error_label.setText("原生光学渲染不可用\n"+message+"\n请运行 python diagnose.py 查看图形环境。")
        self._error_label.setGeometry(16,16,max(100,self.width()-32),120);self._error_label.show();self._error_label.raise_();self.errorOccurred.emit(message)

    def stats(self):
        backend=self._canvas.backend
        return {"renderer":"Native OpenGL" if backend and not self._error else "unavailable","supported":bool(backend and not self._error),"error":self._error,"scene":self.scene_name,"registered_controls":len(self._registry),"visible_controls":len(self._visible),"animation_timer_active":self._timer.isActive(),"animation_owners":len(self._animations),"gpu_contexts":1,"driver":backend.driver if backend else None,"gl_version":backend.version if backend else None,"frames":backend.frames if backend else 0,"last_draw_calls":backend.draw_calls if backend else 0,"frame_cache_hits":backend.cache_hits if backend else 0,"prefix_cache_hits":backend.prefix_hits if backend else 0,"damage_cache_hits":backend.damage_hits if backend else 0,"last_damage_fraction":round(backend.last_damage_fraction,4) if backend else 0,"last_cpu_submit_ms":round(backend.cpu_ms,3) if backend else 0,"estimated_texture_bytes":backend.texture_bytes if backend else 0}

    def resizeEvent(self,event):
        self._canvas.setGeometry(self.rect());self._canvas.lower();self._bg_key=None;self._revision+=1;self.invalidate_geometry();super().resizeEvent(event)

    def showEvent(self,event):
        self._canvas.lower();self.invalidate_geometry()
        if self._animations:self._last_tick=time.perf_counter();self._timer.start()
        QTimer.singleShot(400,self._check_context);super().showEvent(event)

    def _check_context(self):
        if self.isVisible() and not self._canvas.isValid():self._fail("Qt could not create an OpenGL 3.2 core context. No CSS or raster imitation was substituted.")

    def hideEvent(self,event):
        self._timer.stop();super().hideEvent(event)

    def closeEvent(self,event):
        self._timer.stop();self._animations.clear();super().closeEvent(event)


ensure_surface_format()
