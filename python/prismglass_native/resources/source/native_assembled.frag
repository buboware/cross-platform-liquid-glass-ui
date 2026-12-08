
    precision highp float;
    uniform sampler2D uBackdrop;
    uniform sampler2D uSoft;
    // Optical carriers are copied on the GPU before any of their children.
    // This is the already-rendered glass image, never a DOM screenshot.
    uniform sampler2D uCarrier;
    uniform vec4 uCarrierRect;
    uniform vec4 uCarrierScale;
    uniform float uInteriorSurface;
    uniform vec2 uViewport;
    uniform vec4 uRect;
    uniform vec3 uTint;
    uniform float uRadius;
    uniform float uDepth;
    // Optional physical rear-cap ratio for targeted optical body presets.
    uniform float uRearRatio;
    uniform float uRefraction;
    uniform float uDispersion;
    uniform float uRoughness;
    // Legacy profile slot, filtered roughness, and compact edge antialiasing.
    // Reflectance itself is determined exclusively by the shared dielectric IOR.
    uniform vec3 uSurfaceFinish;
    uniform float uThinSurface;
    uniform float uNestedSurface;
    // Identity finish: enabled, restrained body tint, compact crown taper.
    // Existing materials keep their established transport and geometry.
    uniform vec3 uIdentityFinish;
    uniform float uMaterial;
    uniform float uDark;
    uniform float uPaper;
    uniform float uActive;
    uniform float uOpacity;
    // enabled, clockwise phase, nested carrier. The light remains world-fixed.
    uniform vec3 uSpinner;
    // Arc sweep, thickness ratio, signed head/tail flow. The controller owns
    // one shared clock; the optical arc never creates its own timer.
    uniform vec3 uSpinnerMorph;
    // enabled, actual liquid-body interval start/end, nested carrier.
    // Empty track pixels stay transparent: there is no enclosing glass pipe.
    uniform vec4 uProgress;
    // Signed front velocity in fractions/second, bounded traveling phase.
    uniform vec2 uProgressMotion;
    uniform float uEdgeSoftness;
    // press, signed recoil amplitude, elapsed wave seconds, drag stretch
    uniform vec4 uFluid;
    uniform vec2 uTouch;
    uniform vec2 uVelocity;
    uniform vec2 uTilt;
    uniform vec2 uShapePower;
    uniform float uCornerIntegration;
    // A control's flat track and optical body share the same canvas frame.
    // The same analytic track is sampled at the optical ray's exit point;
    // neither pass requires repainting/uploading the scene during a drag.
    uniform float uTrackPass;
    // A shallow, quiet support material using the same closed dielectric body.
    uniform float uVeilPass;
    uniform float uVeilStrength;
    uniform vec4 uSubstrateRect;
    uniform vec2 uSubstrateShape;
    uniform vec4 uSubstrateTrack;
    uniform vec4 uSubstrateFill;
    varying vec2 vScreen;
    varying vec2 vLocal;
    float gEnvironmentDerivatives;

    float roundedBox(vec2 p, vec2 halfSize, float r) {
      vec2 q = abs(p) - halfSize + r;
      return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r;
    }
    vec2 boxNormal(vec2 p, vec2 halfSize, float r) {
      vec2 q = abs(p) - halfSize + r;
      vec2 outer = max(q, 0.);
      float len = length(outer);
      vec2 n = len > .0001 ? outer / len :
               (q.x > q.y ? vec2(1., 0.) : vec2(0., 1.));
      return n * sign(p + vec2(.00001));
    }
    vec2 sampleUV(vec2 screen) {
      // Canvas pixels and DOM geometry both use top-left origins.
      return clamp(screen / uViewport, vec2(.0002), vec2(.9998));
    }
    // Uniform geometry is shared by every sample and every internal hit of
    // this fragment. Only point-dependent field terms remain in the solver.
    struct ClosedGeometry {
      vec2 halfSize;
      vec2 safeHalfSize;
      vec2 touch;
      vec2 spread;
      vec2 spreadSquare;
      vec2 waveScale;
      vec2 waveSquare;
      vec2 flow;
      vec2 archAxis;
      float smallSide;
      float fluid;
      float size;
      float trailingSize;
      float breathingDenominator;
      float deformationScale;
      float cornerMix;
      float archStrength;
      float tolerance;
      bool roundedEnds;
    };
    ClosedGeometry gClosedGeometry;
    void prepareClosedGeometry(float radius){
      gClosedGeometry.halfSize=uRect.zw*.5;
      gClosedGeometry.safeHalfSize=max(vec2(1.),gClosedGeometry.halfSize);
      gClosedGeometry.smallSide=min(uRect.z,uRect.w);
      gClosedGeometry.fluid=clamp(abs(uFluid.y)+uFluid.x+uFluid.w*.5+length(uVelocity)*.12,0.,2.);
      gClosedGeometry.roundedEnds=any(greaterThan(uShapePower,vec2(2.001)));
      vec2 corner=1.-.292893218*radius/gClosedGeometry.safeHalfSize;
      vec2 corner2=corner*corner;
      if(gClosedGeometry.roundedEnds)corner2=pow(corner,uShapePower);
      gClosedGeometry.cornerMix=clamp((corner2.x+corner2.y-1.)/max(.0001,corner2.x*corner2.y),0.,.999);
      gClosedGeometry.archAxis=vec2(step(2.001,uShapePower.x)*(1.-step(2.001,uShapePower.y)),
                                    step(2.001,uShapePower.y)*(1.-step(2.001,uShapePower.x)));
      gClosedGeometry.archStrength=.24*smoothstep(2.05,5.5,max(uShapePower.x,uShapePower.y));
      gClosedGeometry.tolerance=max(.00006,max(uRect.z,uRect.w)*.0000002);
      if(gClosedGeometry.fluid>=.001){
        gClosedGeometry.touch=(uTouch-.5)*uRect.zw;
        gClosedGeometry.spread=max(vec2(26.),vec2(uRect.z*.43,uRect.w*.85));
        gClosedGeometry.spreadSquare=gClosedGeometry.spread*gClosedGeometry.spread;
        float compact=max(25.,min(uRect.z,uRect.w)*.72);
        gClosedGeometry.waveScale=max(vec2(compact),uRect.zw*.44);
        gClosedGeometry.waveSquare=gClosedGeometry.waveScale*gClosedGeometry.waveScale;
        gClosedGeometry.flow=uVelocity/max(1.,length(uVelocity));
        gClosedGeometry.size=min(4.8,gClosedGeometry.smallSide*.105);
        gClosedGeometry.trailingSize=min(2.8,gClosedGeometry.smallSide*.065);
        gClosedGeometry.breathingDenominator=max(18.,gClosedGeometry.halfSize.x);
        gClosedGeometry.deformationScale=2./max(1.,max(gClosedGeometry.halfSize.x,gClosedGeometry.halfSize.y));
      }
    }
    float fluidAmount() {
      return gClosedGeometry.fluid;
    }
    vec2 liquidWaveScale(){
      return gClosedGeometry.waveScale;
    }
    float liquidDistance(vec2 p, vec2 halfSize, float radius) {
      float base = roundedBox(p, halfSize, radius);
      if (fluidAmount() < .001) return base;
      float smallSide = gClosedGeometry.smallSide;
      vec2 touch = gClosedGeometry.touch;
      vec2 spread = gClosedGeometry.spread;
      vec2 fromTouch = (p - touch) / spread;
      float falloff = exp(-dot(fromTouch, fromTouch) * 1.12);
      float radial = length((p-touch)/liquidWaveScale());
      float wave = sin(radial * 5.8 - uFluid.z * 18.0);
      float breathing = sin(p.x / gClosedGeometry.breathingDenominator * 2.5 + uFluid.z * 12.0);
      float waveEnvelope = exp(-radial * .55);
      float size = gClosedGeometry.size;
      float pressure = uFluid.x * size * .62 * falloff;
      float recoil = uFluid.y * size * (wave * .74 + breathing * .26) * waveEnvelope;
      vec2 flow = gClosedGeometry.flow;
      float drag = dot(p / gClosedGeometry.safeHalfSize, flow);
      float trailingLobe = drag * abs(drag) * uFluid.w * gClosedGeometry.trailingSize;
      // The contour itself expands and recedes locally. This is distinct from
      // the DOM transform used to keep text and interaction hit targets stable.
      return base - pressure - recoil - trailingLobe;
    }


    vec2 contourNormal(vec2 p,vec2 halfSize,float radius,float sd){
      vec2 gradient=boxNormal(p,halfSize,radius);
      if(fluidAmount()<.001)return gradient;
      // Exact derivative of the same liquidDistance field. Keeping its length
      // matters: the deformed field is not a unit-gradient signed distance.
      float smallSide=gClosedGeometry.smallSide;
      vec2 delta=p-gClosedGeometry.touch;
      vec2 spread=gClosedGeometry.spread;
      float falloff=exp(-dot(delta/spread,delta/spread)*1.12);
      vec2 waveScale=liquidWaveScale();
      float radial=length(delta/waveScale);
      vec2 gradRadial=delta/gClosedGeometry.waveSquare/max(.0001,radial);
      float size=gClosedGeometry.size;
      vec2 gradPressure=uFluid.x*size*.62*falloff*(-2.24*delta/gClosedGeometry.spreadSquare);
      float wavePhase=radial*5.8-uFluid.z*18.;
      float breathingPhase=p.x/gClosedGeometry.breathingDenominator*2.5+uFluid.z*12.;
      float combined=.74*sin(wavePhase)+.26*sin(breathingPhase);
      float envelope=exp(-radial*.55);
      vec2 gradRecoil=(.74*5.8*cos(wavePhase)-.55*combined)*gradRadial;
      gradRecoil.x+=.26*2.5/gClosedGeometry.breathingDenominator*cos(breathingPhase);
      gradRecoil*=uFluid.y*size*envelope;
      vec2 flow=gClosedGeometry.flow;
      vec2 gradDrag=flow/gClosedGeometry.safeHalfSize;
      float drag=dot(p/gClosedGeometry.safeHalfSize,flow);
      vec2 gradTrailing=2.*abs(drag)*uFluid.w*gClosedGeometry.trailingSize*gradDrag;
      return gradient-gradPressure-gradRecoil-gradTrailing;
    }
    // A single homogeneous dome spans the entire footprint. There is no
    // separate narrow bevel multiplied into a flatter centre.
    vec4 faceField(vec2 p,float radius){
      vec2 halfSize=gClosedGeometry.halfSize;
      // Match the rounded rectangle's 45-degree corner while maintaining a
      // full curved dome along the short axis. Long carriers widen their end
      // curvature analytically; the field has no interior SDF joins.
      bool roundedEnds=gClosedGeometry.roundedEnds;
      float c=gClosedGeometry.cornerMix;
      vec2 normalized=p/gClosedGeometry.safeHalfSize;
      vec2 bounded=clamp(normalized,vec2(-1.),vec2(1.));
      vec2 squared=bounded*bounded;
      vec2 fieldDerivative=2.*bounded;
      if(roundedEnds){
        squared=pow(abs(bounded),uShapePower);
        fieldDerivative=uShapePower*pow(abs(bounded),uShapePower-1.)*sign(bounded);
      }
      vec2 outside=max(abs(normalized)-1.,vec2(0.));
      vec2 boundarySlope=uShapePower*(1.-c*squared.yx);
      // Linear continuation outside the bounding rectangle prevents spurious
      // exterior lobes of the quartic without altering the visible surface.
      float q=squared.x+squared.y-c*squared.x*squared.y+dot(boundarySlope,outside);
      vec2 gradient=fieldDerivative*(1.-c*squared.yx-c*uShapePower.yx*outside.yx);
      gradient=mix(gradient,boundarySlope*sign(normalized),step(vec2(1.),abs(normalized)));
      gradient/=gClosedGeometry.safeHalfSize;
      if(fluidAmount()>.001){
        float sd=liquidDistance(p,halfSize,radius);
        float rawDelta=sd-roundedBox(p,halfSize,radius);
        vec2 rawGradient=contourNormal(p,halfSize,radius,sd)-boxNormal(p,halfSize,radius);
        // A smooth bounded displacement preserves the centre dome instead of
        // clipping q, while limiting extreme press/drag/recoil combinations.
        float deltaLimit=5.2;
        float inverse=inversesqrt(1.+rawDelta*rawDelta/(deltaLimit*deltaLimit));
        float delta=rawDelta*inverse;
        vec2 deltaGradient=rawGradient*inverse*inverse*inverse;
        // Retain the complete in-rectangle interaction field. Only exterior
        // deformation relaxes over 4px, so the old quadratic drag cannot create
        // remote lobes or escape the 12px intersection/renderer bounds.
        vec2 excess=max(abs(p)-halfSize,vec2(0.));
        float fade=exp(-dot(excess,excess)/16.);
        vec2 fadeGradient=-.125*excess*sign(p)*fade;
        float scale=gClosedGeometry.deformationScale;
        q+=delta*fade*scale;
        gradient+=(deltaGradient*fade+delta*fadeGradient)*scale;
      }
      float sd=(q-1.)/max(.0001,length(gradient));
      return vec4(q,gradient,sd);
    }
    float deformedHeightBound(float height){
      if(fluidAmount()<.001)return height;
      vec2 halfSize=gClosedGeometry.halfSize;
      vec2 normalizedBound=1.+12./gClosedGeometry.safeHalfSize;
      float smallSide=gClosedGeometry.smallSide;
      float size=gClosedGeometry.size;
      float rawBound=uFluid.x*size*.62+abs(uFluid.y)*size
                    +dot(normalizedBound,normalizedBound)*uFluid.w*gClosedGeometry.trailingSize;
      float deltaLimit=5.2;
      float deltaBound=rawBound*inversesqrt(1.+rawBound*rawBound/(deltaLimit*deltaLimit));
      float scale=gClosedGeometry.deformationScale;
      return height*(1.+uFluid.x*.18+abs(uFluid.y)*.11)*sqrt(1.+scale*deltaBound);
    }
    vec4 capField(vec2 p,float radius,float shoulder,float height,float crown){
      vec4 face=faceField(p,radius);
      // High end powers keep a long control's footprint rectangular, but
      // otherwise leave most of its long-axis crown almost cylindrical.
      // Add a bounded arch to its height only: q=1 and the entire silhouette
      // are unchanged. Ordinary cards, thin fields and round controls retain
      // their existing two-axis crown.
      vec2 archAxis=gClosedGeometry.archAxis;
      float archStrength=gClosedGeometry.archStrength;
      vec2 halfSize=gClosedGeometry.safeHalfSize;
      vec2 axial=p/halfSize*archAxis;
      float axialCrown=1.-archStrength*dot(axial,axial);
      float factor=max(.20,axialCrown);
      vec2 gradFactor=axialCrown>.20?-2.*archStrength*axial/halfSize:vec2(0.);
      if(fluidAmount()>.001){
        vec2 delta=p-gClosedGeometry.touch;
        vec2 spread=gClosedGeometry.spread;
        float falloff=exp(-dot(delta/spread,delta/spread)*.84);
        vec2 gradFalloff=-1.68*delta/gClosedGeometry.spreadSquare*falloff;
        vec2 waveScale=liquidWaveScale();
        float radial=length(delta/waveScale);
        vec2 gradRadial=delta/gClosedGeometry.waveSquare/max(.0001,radial);
        float wave=sin(radial*5.8-uFluid.z*18.);
        float envelope=exp(-radial*.55);
        factor+=uFluid.x*.18*falloff+uFluid.y*.11*wave*envelope;
        gradFactor+=uFluid.x*.18*gradFalloff+uFluid.y*.11*envelope
                    *(5.8*cos(radial*5.8-uFluid.z*18.)-.55*wave)*gradRadial;
      }
      float amplitude=height*factor;
      float square=amplitude*amplitude*(1.-face.x);
      vec2 gradient=2.*amplitude*height*gradFactor*(1.-face.x)
                   -amplitude*amplitude*face.yz;
      if(uIdentityFinish.z>.001){
        // A small identity lens rolls continuously across its face instead
        // of concentrating almost all visible curvature in a thick rim.
        // Taper the closed cap, not its coverage: the centre height and q=1
        // silhouette are unchanged. The multiplier never exceeds one, so
        // the existing intersection bounds remain conservative under motion.
        float taper=clamp(uIdentityFinish.z,0.,.75);
        float shape=1.-taper*clamp(face.x,0.,1.);
        vec2 shapeGradient=face.x>0.&&face.x<1.?-taper*face.yz:vec2(0.);
        gradient=gradient*shape+square*shapeGradient;
        square*=shape;
      }
      return vec4(square,gradient,face.w);
    }
    // The body is closed. An internal reflection may next hit either cap,
    // including the same cap; choosing by the sign of ray.z is incorrect.
    vec4 closedField(vec3 point,vec2 slope,float rearRatio,float radius,float shoulder,float height,float crown){
      vec4 cap=capField(point.xy,radius,shoulder,height,crown);
      float planeZ=point.z-dot(point.xy,slope);
      float ratio=planeZ>=0. ? 1. : rearRatio;
      float scale=max(1.,2.*height);
      float value=(planeZ*planeZ/(ratio*ratio)-cap.x)/scale;
      vec3 gradient=(2.*planeZ/(ratio*ratio)*vec3(-slope,1.)-vec3(cap.yz,0.))/scale;

      return vec4(value,gradient);
    }
    vec4 closedIntersection(vec3 origin,vec3 direction,vec2 slope,float rearRatio,
                            float radius,float shoulder,float height,float crown,out vec4 hitField){
      float hBound=deformedHeightBound(height);
      vec2 xyBound=uRect.zw*.5+vec2(12.);
      float zBound=hBound+dot(abs(slope),xyBound)+6.;
      vec3 bounds=vec3(xyBound,zBound);
      vec3 farAxis=vec3(100000.);
      if(abs(direction.x)>.0001)farAxis.x=(sign(direction.x)*bounds.x-origin.x)/direction.x;
      if(abs(direction.y)>.0001)farAxis.y=(sign(direction.y)*bounds.y-origin.y)/direction.y;
      if(abs(direction.z)>.0001)farAxis.z=(sign(direction.z)*bounds.z-origin.z)/direction.z;
      float nearT=.0001;
      float farT=max(.001,min(farAxis.x,min(farAxis.y,farAxis.z))+.25);
      float t=(nearT+farT)*.5;
      // The implicit field is not a unit-gradient distance. A fixed absolute
      // derivative threshold incorrectly forces shallow/wide bodies into a
      // short bisection fallback. Test conditioning relative to its gradient,
      // and judge the final root in CSS-distance units as well.
      float tolerance=gClosedGeometry.tolerance;
      for(int i=0;i<24;i++){
        vec4 field=closedField(origin+direction*t,slope,rearRatio,radius,shoulder,height,crown);
        float gradientLength=max(.000001,length(field.yzw));
        if(abs(field.x)/gradientLength<tolerance){
          hitField=field;
          return vec4(origin+direction*t,1.);
        }
        if(field.x<0.)nearT=t;else farT=t;
        float derivative=dot(field.yzw,direction);
        float proposed=t-field.x/max(.00000001,derivative);
        if(derivative<=.00001*gradientLength||proposed<=nearT||proposed>=farT)
          proposed=(nearT+farT)*.5;
        t=proposed;
      }
      vec3 point=origin+direction*t;
      vec4 field=closedField(point,slope,rearRatio,radius,shoulder,height,crown);
      float distanceError=abs(field.x)/max(.000001,length(field.yzw));
      float valid=1.-step(tolerance*4.,distanceError);
      hitField=field;
      return vec4(point,valid);
    }
    float fresnelExact(float cosine,float eta){
      float c=clamp(cosine,0.,1.);
      float k=1.-eta*eta*(1.-c*c);
      if(k<=0.)return 1.;
      float ct=sqrt(k);
      float rs=(eta*c-ct)/max(.00001,eta*c+ct);
      float rp=(c-eta*ct)/max(.00001,c+eta*ct);
      return .5*(rs*rs+rp*rp);
    }
    vec3 snellDirection(vec3 incident,vec3 normal,float eta){
      float cosine=dot(normal,incident);
      float k=1.-eta*eta*(1.-cosine*cosine);
      // Continuation is only for stable derivative fields. Fresnel supplies
      // zero transmitted energy when k<=0; a trapped ray never samples outside.
      return normalize(eta*incident-(eta*cosine+sqrt(max(k,0.)))*normal);
    }
    // Analytic box integration over a pixel's angular ray footprint. The
    // environment remains sharp where it is resolved, while subpixel grazing
    // reflections converge continuously rather than becoming broken rims.
    float smoothPrimitive(float x){
      float t=clamp(x,0.,1.);
      return t*t*t*(1.-.5*t)+max(x-1.,0.);
    }
    float filteredStep(float a,float b,float x,float span){
      if(x+.5*span<=a)return 0.;
      if(x-.5*span>=b)return 1.;
      if(span<.001)return smoothstep(a,b,x);
      float width=max(.0001,b-a);
      float t=(x-a)/width,r=.5*span/width;
      return clamp((smoothPrimitive(t+r)-smoothPrimitive(t-r))/(2.*r),0.,1.);
    }
    float directionZSpan(vec3 direction,float fallback){
      float span=fallback;
      #if LG_DERIVATIVES
        if(gEnvironmentDerivatives>.5)span=fwidth(direction.z);
      #endif
      return span;
    }
    float studioAreaLight(vec3 origin,vec3 direction,vec3 axis,vec2 size,
                          float roll,float softness,float distance,float footprint){
      axis=normalize(axis);
      vec3 horizontal=normalize(cross(vec3(0.,1.,0.),axis));
      vec3 vertical=cross(axis,horizontal);
      float facing=dot(direction,axis);
      float travel=(distance-dot(origin,axis))/max(.045,facing);
      vec3 hit=origin+direction*travel-axis*distance;
      vec2 angular=vec2(dot(hit,horizontal),dot(hit,vertical))/distance;
      float cr=cos(roll),sr=sin(roll);
      angular=mat2(cr,-sr,sr,cr)*angular;
      vec2 filterWidth=vec2(softness);
      float facingSpan=footprint;
      #if LG_DERIVATIVES
        if(gEnvironmentDerivatives>.5){
          filterWidth+=max(vec2(.0015),fwidth(angular)*.85);
          facingSpan=fwidth(facing);
        }else filterWidth+=vec2(footprint);
      #else
        filterWidth+=vec2(footprint);
      #endif
      vec2 aperture=1.-smoothstep(-filterWidth,filterWidth,abs(angular)-size);
      // A real diffusing emitter has a softly illuminated face, not a white
      // rectangle of constant radiance. Integrate this broad variation over
      // the angular pixel footprint as well as the emitter's perimeter.
      vec2 spread=size*vec2(.93,1.13)+filterWidth*.5;
      vec2 at=angular/spread;
      float face=.32+.68*exp(-.95*dot(at,at));
      return aperture.x*aperture.y*face*filteredStep(.035,.12,facing,facingSpan);
    }
    vec3 environmentReflection(vec3 origin,vec3 direction,float roughness,float footprint){
      // One fixed V25 studio is shared by every optical body. Emitter geometry
      // and flag intensity never depend on widget size, type or selected state.
      // The angled finite softboxes vary in both axes across a long carrier;
      // reflected directions and world position determine the highlights.
      float softness=.16+roughness*.22;
      float roomAngle=direction.y*.86+direction.x*.36,roomSpan=footprint;
      #if LG_DERIVATIVES
        if(gEnvironmentDerivatives>.5)roomSpan=fwidth(roomAngle);
      #endif
      float roomGradient=filteredStep(-.92,1.02,roomAngle,roomSpan);
      vec3 room=mix(vec3(.56,.59,.62),vec3(.77,.79,.81),roomGradient);
      vec3 darkRoom=mix(vec3(.075,.12,.21),vec3(.29,.38,.52),roomGradient);
      vec3 frontRoom=mix(room,darkRoom,uDark);
      vec3 sideRoom=mix(vec3(.83),vec3(.53,.63,.77),uDark);
      vec3 ambient=mix(sideRoom,frontRoom,
        filteredStep(-.12,.67,direction.z,directionZSpan(direction,footprint)));
      float key=studioAreaLight(origin,direction,vec3(-.25,-.18,.951),
                               vec2(.72,.52),-.43,softness*1.2,.95,footprint);
      float fill=studioAreaLight(origin,direction,vec3(.57,.41,.71),
                                vec2(.32,.52),.28,softness*1.45,2.3,footprint);
      float returning=studioAreaLight(origin,direction,vec3(-.31,.38,-.87),
                                     vec2(.48,.47),.14,softness*1.7,2.8,footprint);
      // Room and emitter radiance share the displayed backdrop's exposure.
      // Keeping the sources within that white point preserves the curvature's
      // continuous highlight instead of clipping a broad white band.
      vec3 ambientLinear=pow(max(ambient,vec3(0.)),vec3(2.2));
      vec3 whiteLinear=pow(max(mix(vec3(.985,.991,.998),vec3(.82,.93,1.04),uDark),vec3(0.)),vec3(2.2));
      float flag=studioAreaLight(vec3(0.),direction,vec3(.10,-.12,.988),
                                vec2(.26,.80),-.4,softness*1.6,3.5,footprint);
      float flagWeight=.50*(1.-roughness*.18);
      vec3 flagColor=pow(mix(vec3(.47,.50,.53),vec3(.08,.105,.14),uDark),vec3(2.2));
      vec3 env=mix(ambientLinear,flagColor,flag*flagWeight);
      // The distant room/flag is behind the finite emitting faces. Composite
      // those existing sources in depth order, without a per-widget light.
      env=mix(env,whiteLinear*1.00,returning*.72);
      env=mix(env,whiteLinear*1.00,fill*.48);
      env=mix(env,whiteLinear*1.00,key*.985);
      return mix(env,ambientLinear,roughness*.16);
    }


    vec4 controlSubstratePaint(vec2 screen,float softness){
      if(uSubstrateRect.z<.5)return vec4(0.);
      vec2 halfSize=uSubstrateRect.zw*.5;
      vec2 local=screen-uSubstrateRect.xy-halfSize;
      float radius=min(uSubstrateShape.x,min(halfSize.x,halfSize.y));
      float coverage=1.-smoothstep(-softness,softness,roundedBox(local,halfSize,radius));
      float fillWidth=clamp(uSubstrateShape.y,0.,uSubstrateRect.z);
      float filled=1.-smoothstep(fillWidth-softness,fillWidth+softness,screen.x-uSubstrateRect.x);
      if(fillWidth<.001)filled=0.;
      if(fillWidth>uSubstrateRect.z-.001)filled=1.;
      // Fill and unfilled track are alternative paints, like the DOM's two
      // gradient stops, rather than two alpha layers stacked over one another.
      vec4 paint=mix(uSubstrateTrack,uSubstrateFill,filled);
      return vec4(paint.rgb,coverage*paint.a);
    }
    vec3 controlSubstrate(vec3 under,vec2 screen,float softness){
      vec4 paint=controlSubstratePaint(screen,softness);
      return mix(under,paint.rgb,paint.a);
    }

    vec4 carrierTexel(vec2 screen){
      if(uCarrierRect.z<.5)return vec4(0.);
      vec2 at=(screen-uCarrierRect.xy)/uCarrierRect.zw;
      vec2 inside=step(vec2(0.),at)*step(at,vec2(1.));
      // copyTexSubImage2D retains the framebuffer's bottom-left orientation.
      vec2 uv=vec2(at.x,1.-at.y)*uCarrierScale.xy;
      uv=clamp(uv,.5*uCarrierScale.zw,uCarrierScale.xy-.5*uCarrierScale.zw);
      vec4 layer=texture2D(uCarrier,uv);
      float valid=inside.x*inside.y;
      return layer*valid;
    }
    vec4 filteredCarrier(vec2 screen,float roughness){
      // Integrate the ray's display-pixel footprint in the carrier plane.
      // Strongly compressed parent rims therefore resolve as finite radiance,
      // rather than disconnected one-pixel lines in a child's grazing return.
      vec2 dx=vec2(1.,0.),dy=vec2(0.,1.);
      #if LG_DERIVATIVES
        if(gEnvironmentDerivatives>.5){dx=dFdx(screen);dy=dFdy(screen);}
      #endif
      float lx=max(.0001,length(dx)),ly=max(.0001,length(dy));
      float scattering=.55+roughness*1.8;
      vec2 x=dx/lx*clamp(max(scattering,lx*.45),.55,24.);
      vec2 y=dy/ly*clamp(max(scattering,ly*.45),.55,24.);
      return carrierTexel(screen)*.28+
        (carrierTexel(screen+x+y)+carrierTexel(screen+x-y)+
         carrierTexel(screen-x+y)+carrierTexel(screen-x-y))*.18;
    }

    vec3 exteriorRadiance(vec3 point,vec3 direction,float backgroundZ,vec2 worldCenter,
                          float roughness,float footprint){
      float worldScale=max(uViewport.x,uViewport.y);
      vec3 origin=vec3(worldCenter+point.xy,point.z)/worldScale;
      // Derivative-based front reflections retain their original evaluation
      // order. Fully covered derivative-free transmitted footprints need no
      // studio lookup: their environment weight is exactly zero.
      bool environmentReady=gEnvironmentDerivatives>.5;
      vec3 environment=vec3(0.);
      if(environmentReady)environment=environmentReflection(origin,direction,roughness,footprint);
      float zSpan=directionZSpan(direction,footprint);
      float down=-direction.z,halfSpan=.5*zSpan;
      // Use the centroid of the footprint's valid background-facing interval.
      // This avoids a hard sign gate at the horizon or a reversed sample ray.
      if(down+halfSpan<=0.||point.z<=backgroundZ)
        return environmentReady?environment:environmentReflection(origin,direction,roughness,footprint);
      if(!environmentReady&&down-halfSpan>=.0001&&uPaper>.5&&
         (uInteriorSurface<.5||uCarrierRect.z<.5)&&uSubstrateRect.z<.5)
        return vec3(1.);
      float validLo=max(0.,down-halfSpan);
      float validHi=max(0.,down+halfSpan);
      float sampleDown=max(.0001,down>halfSpan?down:.5*(validLo+validHi));
      float t=max(0.,point.z-backgroundZ)/sampleDown;
      vec2 samplePoint=point.xy+direction.xy*t;
      vec2 displacement=samplePoint-vLocal;
      vec2 screen=vScreen+displacement;
      vec2 spectral=displacement*(.008*uDispersion);
      spectral*=min(1.,1.6/max(.001,length(spectral)));
      vec3 transmitted=vec3(1.),scattered=vec3(1.);
      if(uPaper<.5){
        transmitted.r=texture2D(uBackdrop,sampleUV(screen+spectral)).r;
        transmitted.g=texture2D(uBackdrop,sampleUV(screen)).g;
        transmitted.b=texture2D(uBackdrop,sampleUV(screen-spectral)).b;
        scattered=texture2D(uSoft,sampleUV(screen)).rgb;
      }
      if(uNestedSurface>.5&&uCarrierRect.z>.5){
        // The child lens refracts the carrier's optical image through its own
        // front and rear interfaces. Siblings share the pristine snapshot.
        vec4 carrier=filteredCarrier(screen,roughness);
        transmitted=transmitted*(1.-carrier.a)+carrier.rgb;
        scattered=scattered*(1.-carrier.a)+carrier.rgb;
      }
      if(uSubstrateRect.z>.5){
        vec3 base=transmitted;
        transmitted.r=controlSubstrate(base,screen+spectral,.65).r;
        transmitted.g=controlSubstrate(base,screen,.65).g;
        transmitted.b=controlSubstrate(base,screen-spectral,.65).b;
        scattered=controlSubstrate(scattered,screen,3.8);
      }
      float sourceFilter=roughness;
      #if LG_DERIVATIVES
        // The widened ends of a long carrier compress many backdrop texels
        // into a display pixel. Reuse the existing prefiltered texture only
        // for that unresolved footprint; ordinary controls stay unchanged.
        if(gEnvironmentDerivatives>.5&&any(greaterThan(uShapePower,vec2(2.001)))){
          vec2 resolvedUV=sampleUV(screen);
          float sourceSpan=max(length(dFdx(resolvedUV)*uViewport),length(dFdy(resolvedUV)*uViewport));
          float minification=smoothstep(1.8,9.,sourceSpan);
          sourceFilter=1.-(1.-roughness)*(1.-minification*.98);
        }
      #endif
      vec3 source=mix(transmitted,scattered,sourceFilter);
      // A finite studio backdrop meets the distant room through a soft horizon.
      // Near-horizontal escaping rays must not switch abruptly from a gray
      // wall to an infinite pure-white plane and cut white wedges into a lens.
      float backdropWeight=filteredStep(-.0001,.0001,down,zSpan);
      vec3 sourceLinear=pow(max(source,vec3(0.)),vec3(2.2));
      if(!environmentReady){
        if(backdropWeight>=1.)return sourceLinear;
        environment=environmentReflection(origin,direction,roughness,footprint);
      }
      return mix(environment,sourceLinear,backdropWeight);
    }

    // A circular tube swept along an open arc. Its centre and gap are truly
    // empty; both ends use the same round cross section as the tube.
    vec2 spinnerAxis(vec2 p,float radius,float phase,float sweep){
      float a=mod(atan(p.y,p.x)-phase+6.28318530718,6.28318530718);
      if(a>sweep)a=(a-sweep<6.28318530718-a)?sweep:0.;
      return vec2(cos(a+phase),sin(a+phase))*radius;
    }
    float spinnerDistance(vec3 p,float radius,float tube,float phase,float sweep){
      return length(vec3(p.xy-spinnerAxis(p.xy,radius,phase,sweep),p.z))-tube;
    }
    float progressSpeed(){return clamp(abs(uProgressMotion.x)*1.8,0.,1.);}
    void progressSection(float x,float radius,out vec3 section,out vec3 derivative){
      float start=uProgress.y*uRect.z-uRect.z*.5;
      float end=uProgress.z*uRect.z-uRect.z*.5;
      float left=start+radius,right=max(left,end-radius);
      float axisX=clamp(x,left,right);
      float axisDerivative=(x>left&&x<right)?1.:0.;
      float centreY=0.,localRadius=radius,dY=0.,dRadius=0.;
      float speed=progressSpeed();
      float front=end-radius;
      float behind=front-x;
      // The traveling shoulder is confined to a few tube diameters near the
      // advancing meniscus; the settled body and inactive rail remain still.
      if(speed>.001&&abs(behind)<radius*11.){
        float span=max(1.,radius*5.2);
        float at=behind/span;
        float envelope=exp(-at*at*.75);
        float dEnvelope=1.5*behind/(span*span)*envelope;
        float wave=uProgressMotion.y*6.28318530718-behind/max(1.,radius*2.6);
        float dWave=1./max(1.,radius*2.6);
        float amplitude=radius*.065*speed;
        localRadius+=amplitude*envelope*sin(wave);
        dRadius=amplitude*(dEnvelope*sin(wave)+envelope*cos(wave)*dWave);
        centreY=radius*.045*speed*envelope*cos(wave);
        dY=radius*.045*speed*(dEnvelope*cos(wave)-envelope*sin(wave)*dWave);
      }
      section=vec3(axisX,centreY,localRadius);
      derivative=vec3(axisDerivative,dY,dRadius);
    }
    vec4 progressField(vec3 p,float radius,float zScale){
      vec3 section,derivative;
      progressSection(p.x,radius,section,derivative);
      vec3 delta=vec3(p.xy-section.xy,p.z/zScale);
      float distance=max(.00001,length(delta));
      vec3 normal=vec3(delta.x*(1.-derivative.x)-delta.y*derivative.y,
                       delta.y,delta.z/zScale)/distance;
      normal.x-=derivative.z;
      // The derivative bound makes this a conservative marching distance even
      // while the small front shoulder is stretching.
      float stepScale=min(1.,zScale)/1.14;
      return vec4((distance-section.z)*stepScale,normal);
    }

    // PRISM 27: one dielectric transport for every shape. Geometry changes
    // normals and ray intersections; no material adds a painted highlight,
    // reflection floor, angular glow, or fabricated unresolved escape light.
    struct OpticalSolid {
      float kind;
      float radius;
      float shoulder;
      float height;
      float rearRatio;
      float crown;
      float tube;
      float sweep;
      float zScale;
      vec2 slope;
    };
    float dielectricIOR(){return 1.+.42*uRefraction;}
    vec3 dielectricAbsorption(float height,float kind){
      // Common nominal optical depth; local scale is normalized per body.
      // This does not assert a constant material density per CSS pixel.
      // Small loading bodies use a denser neutral optical-medium preset.
      // Their Fresnel, IOR, sources and geometry remain the shared dielectric.
      float nominalDepth=kind>.5?.15:.045;
      vec3 sigma=vec3(nominalDepth/max(2.,height*2.));
      // Optional semantic color belongs to the absorbing medium. Front
      // dielectric reflection remains the color of the common environment.
      if(uMaterial>1.5){
        float amount=uIdentityFinish.x>.5?uIdentityFinish.y:.04;
        sigma+=-log(clamp(uTint,vec3(.02),vec3(1.)))*amount/max(2.,height*2.);
      }
      return sigma;
    }
    vec4 compactField(vec3 point,OpticalSolid solid){
      if(solid.kind<1.5){
        vec3 delta=vec3(point.xy-spinnerAxis(point.xy,solid.radius,uSpinner.y,solid.sweep),point.z);
        float d=length(delta);
        return vec4(d-solid.tube,delta/max(.000001,d));
      }
      return progressField(point,solid.radius,solid.zScale);
    }
    float sphereExitDistance(vec3 origin,vec3 direction,float radius){
      float a=dot(direction,direction);
      float center=-dot(origin,direction)/max(.00000001,a);
      vec3 closest=origin+direction*center;
      float square=radius*radius-dot(closest,closest);
      if(square<0.)return -1.;
      return center+sqrt(square/max(.00000001,a));
    }
    float capsuleExitDistance(vec3 origin,vec3 direction,float radius,float axisRadius,float zScale){
      // Undo the z scale to obtain an exact circular capsule. Its cylinder
      // and two hemispheres give the nearest valid exit directly, including
      // near-axial rays that would barely advance in a distance marcher.
      vec3 o=vec3(origin.xy,origin.z/zScale);
      vec3 d=vec3(direction.xy,direction.z/zScale);
      float start=uProgress.y*uRect.z-uRect.z*.5;
      float end=uProgress.z*uRect.z-uRect.z*.5;
      float left=start+axisRadius,right=max(left,end-axisRadius);
      float best=100000000.;
      if(dot(d.yz,d.yz)>.00000001){
        float t=sphereExitDistance(vec3(o.yz,0.),vec3(d.yz,0.),radius);
        float x=o.x+d.x*t;
        if(t>.0000001&&x>=left&&x<=right)best=t;
      }
      float tLeft=sphereExitDistance(o-vec3(left,0.,0.),d,radius);
      if(tLeft>.0000001&&o.x+d.x*tLeft<=left+.000001)best=min(best,tLeft);
      float tRight=sphereExitDistance(o-vec3(right,0.,0.),d,radius);
      if(tRight>.0000001&&o.x+d.x*tRight>=right-.000001)best=min(best,tRight);
      return best>99999999.?-1.:best;
    }
    vec4 settledProgressIntersection(vec3 origin,vec3 direction,OpticalSolid solid,out vec4 field){
      float distance=capsuleExitDistance(origin,direction,solid.radius,solid.radius,solid.zScale);
      if(distance<0.){field=compactField(origin,solid);return vec4(origin,0.);}
      vec3 point=origin+direction*distance;
      field=compactField(point,solid);
      return vec4(point,1.);
    }
    vec4 movingProgressBracket(vec3 origin,vec3 direction,OpticalSolid solid,
                               float reached,float previous,out vec4 field){
      // The moving radius and centre offset fit inside a 1.12-radius capsule.
      // A nearly axial ray can make tiny SDF steps for a long distance; only
      // after that marcher exhausts, bracket the first observed sign change
      // of the actual moving field inside this finite outer bound.
      float end=capsuleExitDistance(origin,direction,solid.radius*1.12,solid.radius,solid.zScale);
      if(end<0.){field=compactField(origin,solid);return vec4(origin,0.);}
      end+=.001;
      float lo=reached,hi=end;
      bool found=false;
      field=compactField(origin+direction*reached,solid);
      if(field.x>=0.){lo=previous;hi=reached;found=true;}
      if(!found){
        float before=reached;
        for(int scan=0;scan<128;scan++){
          float at=mix(reached,end,float(scan+1)/128.);
          field=compactField(origin+direction*at,solid);
          if(field.x>=0.){lo=before;hi=at;found=true;break;}
          before=at;
        }
      }
      if(!found)return vec4(origin+direction*reached,0.);
      for(int refine=0;refine<20;refine++){
        float at=(lo+hi)*.5;
        field=compactField(origin+direction*at,solid);
        if(field.x<0.)lo=at;else hi=at;
      }
      vec3 point=origin+direction*((lo+hi)*.5);
      field=compactField(point,solid);
      return vec4(point,dot(field.yzw,direction)>0.?1.:0.);
    }
    vec4 opticalIntersection(vec3 origin,vec3 direction,OpticalSolid solid,out vec4 field){
      if(solid.kind<.5)
        return closedIntersection(origin,direction,solid.slope,solid.rearRatio,
                                  solid.radius,solid.shoulder,solid.height,solid.crown,field);
      if(solid.kind>1.5&&progressSpeed()<.001)
        return settledProgressIntersection(origin,direction,solid,field);
      float t=0.,previousT=0.;
      float tolerance=max(.00035,min(.0012,solid.height*.0002));
      field=compactField(origin,solid);
      // The exact tube field / conservative variable-radius field is marched
      // from inside to its actual next interface. A miss remains unresolved;
      // it is never replaced by an invented exit a fixed distance away.
      for(int stepIndex=0;stepIndex<48;stepIndex++){
        vec3 point=origin+direction*t;
        field=compactField(point,solid);
        if(field.x>=-tolerance&&t>tolerance&&dot(field.yzw,direction)>0.){
          if(field.x>0.){
            float lo=previousT,hi=t;
            for(int refine=0;refine<6;refine++){
              float mid=(lo+hi)*.5;
              if(compactField(origin+direction*mid,solid).x<0.)lo=mid;else hi=mid;
            }
            t=(lo+hi)*.5;point=origin+direction*t;field=compactField(point,solid);
          }
          return vec4(point,1.);
        }
        previousT=t;
        t+=max(-field.x*.92,tolerance*.65);
      }
      if(solid.kind>1.5)return movingProgressBracket(origin,direction,solid,t,previousT,field);
      return vec4(origin+direction*t,0.);
    }
    vec3 traceDielectric(vec3 frontPoint,vec3 frontNormal,OpticalSolid solid,
                         float backgroundZ,vec2 worldCenter,float roughness,float footprint,
                         float derivatives){
      float ior=dielectricIOR();
      vec3 incident=vec3(0.,0.,-1.);
      float frontF=fresnelExact(dot(frontNormal,-incident),1./ior);
      gEnvironmentDerivatives=derivatives;
      vec3 radiance=frontF*exteriorRadiance(frontPoint,reflect(incident,frontNormal),
                                           backgroundZ,worldCenter,roughness,footprint);
      vec3 throughput=vec3(1.-frontF);
      vec3 sigma=dielectricAbsorption(solid.height,solid.kind);
      vec3 ray=snellDirection(incident,frontNormal,1./ior);
      float offset=clamp(solid.height*.0003,.0008,.012);
      vec3 point=frontPoint-frontNormal*offset,previousHit=frontPoint;
      // Most face rays terminate after a few interactions. Preserved rounded
      // rectangular bodies have long TIR paths at their contour: continue
      // those real paths instead of darkening them at an arbitrary twelfth hit.
      // TIR keeps all remaining energy inside and continues its reflected ray.
      // Below .002 throughput or at the bound, residual energy is explicitly
      // omitted. No environment lobe is substituted for an untraced path.
      for(int bounce=0;bounce<96;bounce++){
        if(max(throughput.r,max(throughput.g,throughput.b))<.002)break;
        vec4 field;
        vec4 hit=opticalIntersection(point,ray,solid,field);
        if(hit.w<.5)break;
        vec3 outward=normalize(field.yzw);
        float cosine=clamp(dot(ray,outward),0.,1.);
        float f=fresnelExact(cosine,ior);
        throughput*=exp(-sigma*length(hit.xyz-previousHit));
        if(f<1.){
          vec3 outgoing=snellDirection(ray,-outward,ior);
          // This branch is nonuniform near TIR; an explicit finite angular
          // footprint avoids derivatives of an undefined neighboring exit.
          gEnvironmentDerivatives=0.;
          vec3 light=exteriorRadiance(hit.xyz,outgoing,backgroundZ,worldCenter,
                                     roughness,footprint);
          radiance+=throughput*(1.-f)*light;
        }
        throughput*=f;
        previousHit=hit.xyz;
        point=hit.xyz-outward*offset;
        ray=reflect(ray,outward);
      }
      return radiance;
    }
    vec3 closedSample(vec2 entry,OpticalSolid solid,float backgroundZ,vec2 worldCenter,
                      float roughness,float footprint,float derivatives){
      vec4 cap=capField(entry,solid.radius,solid.shoulder,solid.height,solid.crown);
      // A clipped cell centroid is inside its linearized contour. Resolve the
      // minute curvature difference against the same actual footprint before
      // constructing the ray; never clamp every edge pixel to a fixed inset.
      if(cap.x<=0.){
        for(int refine=0;refine<2;refine++){
          vec4 face=faceField(entry,solid.radius);
          entry-=normalize(face.yz+vec2(.0000001))*max(0.,face.w+.0001);
        }
        cap=capField(entry,solid.radius,solid.shoulder,solid.height,solid.crown);
      }
      float height=sqrt(max(.00000001,cap.x));
      vec2 gradient=cap.yz/(2.*height);
      vec3 point=vec3(entry,height+dot(entry,solid.slope));
      vec3 normal=normalize(vec3(-gradient-solid.slope,1.));
      return traceDielectric(point,normal,solid,backgroundZ,worldCenter,roughness,footprint,derivatives);
    }
    // Area and first moments of a pixel clipped by a plane perpendicular to
    // its contour normal. Differences of these moments give thin integration
    // slices along the steep curvature, without wasting most rays in the
    // nearly constant tangent direction. The optical sample is the actual
    // slice centroid, and its weight is the covered area, not a highlight mask.
    vec3 pixelMoments(vec2 n,vec2 halfExtent,float t){
      vec2 a=abs(n)*halfExtent;
      float extent=a.x+a.y;
      if(t>=extent)return vec3(0.,0.,1.);
      if(t<=-extent)return vec3(0.);
      if(min(a.x,a.y)<max(a.x,a.y)*.002){
        bool horizontal=a.x>=a.y;
        float major=horizontal?a.x:a.y;
        float end=clamp(t,-major,major);
        float weight=(end+major)/(2.*major);
        float mean=(end-major)*.5;
        vec2 offset=horizontal?vec2(mean/n.x,0.):vec2(0.,mean/n.y);
        return vec3(offset*weight,weight);
      }
      // Inclusion/exclusion of four right triangles gives exact box moments
      // for a planar cut. Normalize first to retain float precision at 2× DPR.
      float scale=max(a.x,a.y);
      vec2 extent2=2.*a/scale;
      float s=t/scale+(a.x+a.y)/scale;
      vec4 q=max(vec4(s,s-extent2.x,s-extent2.y,s-extent2.x-extent2.y),vec4(0.));
      vec4 square=q*q,cube=square*q;
      vec4 signs=vec4(1.,-1.,-1.,1.);
      float area=.5*dot(square,signs);
      float cubic=dot(cube,signs)/6.;
      vec2 moment=vec2(cubic-.5*extent2.x*(square.y-square.w),
                       cubic-.5*extent2.y*(square.z-square.w));
      float weight=clamp(area/(extent2.x*extent2.y),0.,1.);
      vec2 mean=moment/max(.000001,area)-a/scale;
      vec2 offset=mean*scale/n;
      return vec3(clamp(offset,-halfExtent,halfExtent)*weight,weight);
    }
    vec4 shadeClosedGlass(){
      if(uDepth<.0001||uRefraction<.0001)return vec4(0.);
      float veil=step(.5,uVeilPass),thin=step(.5,uThinSurface);
      if(veil>.5&&uVeilStrength<.0001)return vec4(0.);
      vec2 halfSize=uRect.zw*.5;
      float smallSide=min(uRect.z,uRect.w);
      float radius=min(uRadius,min(halfSize.x,halfSize.y));
      prepareClosedGeometry(radius);
      vec4 footprintField=faceField(vLocal,radius);
      float sd=footprintField.w;
      if(sd>7.)return vec4(0.);
      OpticalSolid solid;
      solid.kind=0.;solid.radius=radius;solid.tube=0.;solid.sweep=0.;solid.zScale=1.;
      float panel=smoothstep(90.,175.,smallSide);
      solid.shoulder=min(max(2.,radius*.985),mix(smallSide*.5,min(52.,smallSide*.24),panel));
      // Ordinary V25 crown, footprint and paired rear surface are restored.
      solid.height=mix(smallSide*.405,min(64.,smallSide*.27),panel)*uDepth;
      solid.rearRatio=mix(mix(.97,.93,panel),.66,uInteriorSurface);
      if(uRearRatio>0.)solid.rearRatio=uRearRatio;
      solid.crown=mix(.74,.82,panel);
      solid.slope=vec2(-tan(uTilt.y*.205),tan(uTilt.x*.205));
      if(veil>.5){
        solid.height=min(14.,smallSide*.035)*uDepth*clamp(uVeilStrength,0.,2.);
        solid.rearRatio=.93;solid.crown=.82;
      }else if(thin>.5){
        solid.height=min(10.,smallSide*.15)*uDepth*mix(1.,.65,uNestedSurface);
        solid.rearRatio=.93;solid.crown=.82;
        solid.slope=vec2(-tan(uTilt.y*.14),tan(uTilt.x*.14));
      }
      float poseEnvelope=dot(abs(solid.slope),halfSize);
      float hBound=deformedHeightBound(solid.height);
      float gap=clamp(smallSide*.14,3.,40.)*(.55+.45*uDepth);
      if(veil>.5||thin>.5)gap=max(1.5,solid.height*.25);
      float backgroundZ=-solid.rearRatio*hBound-poseEnvelope-gap;
      float softMaterial=step(.5,uMaterial)*(1.-step(1.5,uMaterial));
      float roughness=clamp(uRoughness+softMaterial*.22+uSurfaceFinish.y,0.,.86);
      float footprint=clamp(2.05/max(5.,solid.shoulder),.04,.32);
      vec2 worldCenter=uRect.xy+halfSize-uViewport*.5;
      vec2 pixel=vec2(1.);
      #if LG_DERIVATIVES
        pixel=max(vec2(.125),fwidth(vLocal));
      #endif
      float coverage=1.;
      vec3 linear=vec3(0.);
      if(sd>-2.*max(pixel.x,pixel.y)){
        coverage=0.;
        vec2 halfPixel=pixel*.5;
        vec2 normal=normalize(footprintField.yz+vec2(.0000001));
        float extent=dot(abs(normal),halfPixel);
        float start=-extent,end=min(extent,-sd);
        if(end<=start)return vec4(0.);
        vec3 previous=vec3(0.);
        for(int sampleIndex=0;sampleIndex<16;sampleIndex++){
          float at=mix(start,end,float(sampleIndex+1)/16.);
          vec3 moments=pixelMoments(normal,halfPixel,at);
          float weight=max(0.,moments.z-previous.z);
          if(weight>.00001){
            vec2 entry=vLocal+clamp((moments.xy-previous.xy)/weight,-halfPixel,halfPixel);
            // A tangent cut is a local coverage approximation. Reject a
            // centroid outside the actual curved footprint instead of moving
            // an exterior ray onto an invented strip of glass.
            if(faceField(entry,radius).x<1.){
              linear+=weight*closedSample(entry,solid,backgroundZ,worldCenter,roughness,footprint,0.);
              coverage+=weight;
            }
          }
          previous=moments;
        }
        if(coverage<.00001)return vec4(0.);
        linear/=coverage;
      }else linear=closedSample(vLocal,solid,backgroundZ,worldCenter,roughness,footprint,1.);
      vec3 body=pow(max(linear,vec3(0.)),vec3(1./2.2));
      float alpha=coverage*uOpacity;
      return vec4(clamp(body,0.,1.)*alpha,alpha);
    }
    vec4 shadeSpinner(){
      if(uDepth<.0001||uRefraction<.0001)return vec4(0.);
      float size=min(uRect.z,uRect.w);
      OpticalSolid solid;
      solid.kind=1.;solid.radius=size*.326;
      solid.tube=size*.112*clamp(uSpinnerMorph.y,.80,1.14);
      solid.sweep=clamp(uSpinnerMorph.x,.25,5.70);
      solid.height=solid.tube;solid.zScale=1.;solid.rearRatio=1.;
      solid.shoulder=solid.tube;solid.crown=1.;solid.slope=vec2(0.);
      vec2 radial=vLocal-spinnerAxis(vLocal,solid.radius,uSpinner.y,solid.sweep);
      float sd=length(radial)-solid.tube;
      if(sd>4.)return vec4(0.);
      float coverage=1.-smoothstep(-.55,.55,sd);
      vec2 entry=vLocal-normalize(radial+vec2(.000001))*max(0.,sd+.035);
      radial=entry-spinnerAxis(entry,solid.radius,uSpinner.y,solid.sweep);
      float z=sqrt(max(.000001,solid.tube*solid.tube-dot(radial,radial)));
      vec3 point=vec3(entry,z),normal=normalize(vec3(radial,z));
      vec2 worldCenter=uRect.xy+uRect.zw*.5-uViewport*.5;
      float backgroundZ=-solid.tube-max(1.,solid.tube*.65);
      vec3 linear=traceDielectric(point,normal,solid,backgroundZ,worldCenter,
                                 clamp(uRoughness+.012,0.,.86),clamp(.7/max(1.,solid.tube),.04,.25),1.);
      vec3 body=pow(max(linear,vec3(0.)),vec3(1./2.2));
      float shadowSD=spinnerDistance(vec3(vLocal-vec2(0.,.85),0.),solid.radius,solid.tube,uSpinner.y,solid.sweep);
      float shadow=exp(-max(0.,shadowSD)*1.15)*.075*(1.-coverage);
      vec3 shadowColor=mix(vec3(.22,.27,.31),vec3(.025,.04,.06),uDark);
      float a=coverage;
      return vec4((clamp(body,0.,1.)*a+shadowColor*shadow)*uOpacity,(a+shadow)*uOpacity);
    }
    vec4 shadeProgress(){
      if(uDepth<.0001||uRefraction<.0001)return vec4(0.);
      float intervalWidth=(uProgress.z-uProgress.y)*uRect.z;
      if(intervalWidth<.01)return vec4(0.);
      OpticalSolid solid;
      solid.kind=2.;solid.radius=min(uRect.w*.46,intervalWidth*.5/(1.+.07*progressSpeed()));
      solid.zScale=clamp(.78*uDepth,.32,1.2);solid.height=solid.radius*solid.zScale;
      solid.tube=0.;solid.sweep=0.;solid.rearRatio=1.;
      solid.shoulder=solid.radius;solid.crown=1.;solid.slope=vec2(0.);
      vec3 section,derivative;progressSection(vLocal.x,solid.radius,section,derivative);
      vec2 radial=vLocal-section.xy;
      float sd=length(radial)-section.z;
      if(sd>4.)return vec4(0.);
      float coverage=1.-smoothstep(-.68,.58,sd);
      float railSD=roundedBox(vLocal,uRect.zw*.5,uRect.w*.5);
      coverage*=1.-smoothstep(-.65,.55,railSD);
      vec2 entry=vLocal-normalize(radial+vec2(.000001))*max(0.,sd+.035);
      progressSection(entry.x,solid.radius,section,derivative);radial=entry-section.xy;
      float z=sqrt(max(.000001,section.z*section.z-dot(radial,radial)))*solid.zScale;
      vec3 point=vec3(entry,z),normal=normalize(progressField(point,solid.radius,solid.zScale).yzw);
      vec2 worldCenter=uRect.xy+uRect.zw*.5-uViewport*.5;
      float backgroundZ=-solid.height-max(1.,solid.height*.65);
      vec3 linear=traceDielectric(point,normal,solid,backgroundZ,worldCenter,
                                 clamp(uRoughness+.012,0.,.86),clamp(.7/max(1.,solid.radius),.04,.25),1.);
      vec3 body=pow(max(linear,vec3(0.)),vec3(1./2.2));
      float shadowSD=progressField(vec3(vLocal-vec2(0.,.65),0.),solid.radius,solid.zScale).x;
      float railCoverage=1.-smoothstep(-.6,.6,railSD);
      float shadow=exp(-max(0.,shadowSD)*1.05)*.045*(1.-coverage)*railCoverage;
      vec3 shadowColor=mix(vec3(.27,.30,.34),vec3(.025,.04,.06),uDark);
      float a=coverage;
      return vec4((clamp(body,0.,1.)*a+shadowColor*shadow)*uOpacity,(a+shadow)*uOpacity);
    }
    
// Prism Native 2.1: bounded, screen-space, two-interface optical surface.
// This is deliberately a UI material approximation, not the original closed
// volume path tracer. Geometry produces the normal and Fresnel response;
// highlights are reflected light, not a painted bright band or a dark border.
//
// A local slab sums its repeated front/back Fresnel energy as a geometric
// series. A spatially varying lens would bend each later bounce differently;
// that expensive effect is approximated here by the first pair of interfaces.
// Parent carrier pixels are premultiplied optical radiance WITHOUT backdrop.
// The child resolves that carrier over the backdrop exactly once, then emits
// its own covered optical color. It never samples already drawn siblings.
uniform vec4 uOpticalShape; // height/short side, shoulder/short side, crown, rear
uniform float uRenderQuality; // -1 eco, 0 balanced, 1 high (four edge samples)

vec4 nativeCap(vec2 p,float radius,float height,float shoulder){
  vec2 halfSize=gClosedGeometry.halfSize;
  vec4 face=faceField(p,radius);
  float q=clamp(face.x,0.,1.);
  // A continuous rounded-rectangle dome has no SDF shoulder/face join and no
  // nearest-edge diagonal seam. The broad cap of a button uses power near 1;
  // a large carrier uses a higher power and therefore a quieter, flatter face.
  // Regularizing the square root bounds the edge slope without adding a bevel.
  float power=clamp(gClosedGeometry.smallSide/(2.*shoulder),1.,6.);
  float powered=pow(q,power);
  float epsilon=.14;
  float root=sqrt(max(.000001,1.-powered+epsilon*epsilon));
  float normalization=sqrt(1.+epsilon*epsilon)-epsilon;
  float roll=(root-epsilon)/normalization;
  float derivative=-.5*power*pow(max(.000001,q),power-1.)/(root*normalization);
  vec2 rollGradient=face.yz*derivative;
  vec2 normalized=clamp(p/gClosedGeometry.safeHalfSize,vec2(-1.),vec2(1.));
  vec2 arch=1.-normalized*normalized;
  float crown=clamp(uOpticalShape.z,0.,.35);
  float lift=1.+crown*arch.x*arch.y;
  vec2 liftGradient=-2.*crown*normalized*arch.yx/gClosedGeometry.safeHalfSize;
  // Press shortens the height while the existing local displacement field
  // supplies the small liquid recoil. Input/text bounds stay native and fixed.
  float pressScale=1.-clamp(uFluid.x,0.,1.)*.12;
  float amplitude=height*pressScale;
  vec2 delta=normalized-(clamp(uTouch,vec2(0.),vec2(1.))-.5)*2.;
  float localRecoil=exp(-2.*dot(delta,delta));
  float recoil=clamp(uFluid.y,-.35,.35)*.18;
  float deform=1.+recoil*localRecoil;
  vec2 deformGradient=-4.*recoil*localRecoil*delta/gClosedGeometry.safeHalfSize;
  float z=amplitude*lift*roll*deform;
  vec2 gradient=amplitude*((liftGradient*roll+lift*rollGradient)*deform+lift*roll*deformGradient);
  return vec4(z,gradient,face.w);
}

vec3 nativeSource(vec2 screen,vec2 spectral,float roughness){
  vec3 sharp=vec3(1.),soft=vec3(1.);
  if(uPaper<.5){
    if(uRenderQuality<-.5||length(spectral)<.015){
      sharp=texture2D(uBackdrop,sampleUV(screen)).rgb;
    }else{
      sharp.r=texture2D(uBackdrop,sampleUV(screen+spectral)).r;
      sharp.g=texture2D(uBackdrop,sampleUV(screen)).g;
      sharp.b=texture2D(uBackdrop,sampleUV(screen-spectral)).b;
    }
    soft=texture2D(uSoft,sampleUV(screen)).rgb;
  }
  if(uNestedSurface>.5&&uCarrierRect.z>.5){
    vec4 carrier=uRenderQuality<-.5?carrierTexel(screen):filteredCarrier(screen,roughness*.35);
    sharp=sharp*(1.-carrier.a)+carrier.rgb;
    soft=soft*(1.-carrier.a)+carrier.rgb;
  }
  if(uSubstrateRect.z>.5){
    sharp=controlSubstrate(sharp,screen,.65);
    soft=controlSubstrate(soft,screen,2.4);
  }
  return pow(max(mix(sharp,soft,roughness),vec3(0.)),vec3(2.2));
}

vec3 nativeOpticalSample(vec2 entry,float radius,float height,float shoulder,
                         float roughness,float footprint){
  vec4 cap=nativeCap(entry,radius,height,shoulder);
  vec2 slope=vec2(-tan(uTilt.y*.14),tan(uTilt.x*.14));
  vec3 front=vec3(entry,cap.x+dot(entry,slope));
  vec3 normal=normalize(vec3(-cap.yz-slope,1.));
  vec3 incident=vec3(0.,0.,-1.);
  float ior=dielectricIOR();
  float frontF=fresnelExact(dot(normal,-incident),1./ior);
  vec3 internal=snellDirection(incident,normal,1./ior);
  float rearRatio=clamp(uOpticalShape.w,.04,.55);
  float travel=cap.x*(1.+rearRatio)/max(.18,-internal.z);
  vec2 rearXY=entry+internal.xy*travel;
  // Two fixed-point corrections place the exit on the shallow rear cap.
  // These are bounded independent of control count and animation amplitude.
  for(int refine=0;refine<2;refine++){
    vec4 rearCap=nativeCap(rearXY,radius,height,shoulder);
    travel=max(0.,front.z-dot(rearXY,slope)+rearRatio*rearCap.x)/max(.18,-internal.z);
    rearXY=entry+internal.xy*travel;
  }
  vec4 rearCap=nativeCap(rearXY,radius,height,shoulder);
  vec3 rearNormal=normalize(vec3(slope-rearRatio*rearCap.yz,-1.));
  float rearF=fresnelExact(clamp(dot(internal,rearNormal),0.,1.),ior);
  vec3 outgoing=snellDirection(internal,-rearNormal,ior);
  // Spatially varying lenses do not have an exact slab series. Summing the
  // local interface energies avoids artificial loss from a bounce-count cap.
  float denominator=max(.0001,1.-frontF*rearF);
  float transmit=(1.-rearF)/denominator;
  float returning=rearF*(1.-frontF)/denominator;
  vec2 center=uRect.xy+uRect.zw*.5-uViewport*.5;
  float worldScale=max(uViewport.x,uViewport.y);
  vec3 origin=vec3(center+entry,front.z)/worldScale;
  gEnvironmentDerivatives=0.;
  vec3 frontLight=environmentReflection(origin,reflect(incident,normal),roughness,footprint);
  vec3 reflected=reflect(internal,rearNormal);
  vec3 returnDirection=snellDirection(reflected,-normal,ior);
  vec3 rearLight=environmentReflection(origin,returnDirection,roughness,footprint);
  float gap=clamp(height*.38,1.,4.5);
  vec2 displacement=rearXY+outgoing.xy*(gap/max(.18,-outgoing.z))-entry;
  // UI lenses have a bounded projection footprint. This continuous bound
  // prevents near-horizontal rays from fetching an unrelated panel rim.
  float limit=min(24.,gClosedGeometry.smallSide*.42);
  displacement*=limit/sqrt(limit*limit+dot(displacement,displacement));
  vec2 screen=uRect.xy+uRect.zw*.5+entry+displacement;
  vec2 spectral=displacement*(.008*uDispersion);
  vec3 source=nativeSource(screen,spectral,roughness);
  source=mix(rearLight,source,smoothstep(.035,.20,-outgoing.z));
  vec3 attenuation=exp(-dielectricAbsorption(height,0.)*max(.01,travel)-vec3(.13,.065,.015)*clamp(uActive,0.,1.));
  return frontF*frontLight+(1.-frontF)*attenuation*(transmit*source+returning*rearLight);
}

vec4 shadeNativeGlass(){
  if(uDepth<.0001||uRefraction<.0001)return vec4(0.);
  if(uVeilPass>.5&&uVeilStrength<.0001)return vec4(0.);
  vec2 halfSize=uRect.zw*.5;
  float smallSide=min(uRect.z,uRect.w);
  float radius=clamp(uRadius,0.,smallSide*.5);
  prepareClosedGeometry(radius);
  float selection=clamp(uActive,0.,1.);
  float height=clamp(smallSide*uOpticalShape.x,.3,18.)*uDepth*(1.+.12*selection);
  float shoulder=clamp(smallSide*uOpticalShape.y,2.4,32.);
  shoulder=min(shoulder,max(2.4,smallSide*.5));
  if(uVeilPass>.5)height*=.55*clamp(uVeilStrength,0.,2.);
  vec4 face=faceField(vLocal,radius);
  float sd=face.w;
  if(sd>8.)return vec4(0.);
  vec2 normal=normalize(face.yz+vec2(.0000001));
  vec2 pixel=vec2(1.);
  #if LG_DERIVATIVES
    pixel=max(vec2(.125),fwidth(vLocal));
  #endif
  float aa=max(.12,dot(abs(normal),pixel)*.58);
  float coverage=1.-smoothstep(-aa,aa,sd);
  float softMaterial=step(.5,uMaterial)*(1.-step(1.5,uMaterial));
  float roughness=clamp(uRoughness*.72+softMaterial*.22+uSurfaceFinish.y+.06*selection,0.,.82);
  float footprint=clamp(1.25/max(5.,shoulder),.035,.22);
  vec3 linear=vec3(0.);
  if(coverage>.00001){
    // Sampling a covered centroid keeps a partly covered pixel's normal on
    // the real shoulder. Four samples are reserved for the high-quality rim.
    vec2 entry=vLocal-normal*max(0.,sd+aa*.36);
    if(uRenderQuality>.5&&sd>-1.5*max(pixel.x,pixel.y)){
      float weight=0.;
      for(int sampleIndex=0;sampleIndex<4;sampleIndex++){
        vec2 offset=vec2((sampleIndex==0||sampleIndex==2)?-.25:.25,
                         sampleIndex<2?-.25:.25)*pixel;
        vec2 point=vLocal+offset;
        float sampleSD=faceField(point,radius).w;
        float w=1.-smoothstep(-aa*.55,aa*.55,sampleSD);
        if(w>.001){
          point-=normal*max(0.,sampleSD+aa*.16);
          linear+=w*nativeOpticalSample(point,radius,height,shoulder,roughness,footprint);
          weight+=w;
        }
      }
      linear=weight>.0001?linear/weight:nativeOpticalSample(entry,radius,height,shoulder,roughness,footprint);
    }else linear=nativeOpticalSample(entry,radius,height,shoulder,roughness,footprint);
  }
  vec3 body=pow(max(linear,vec3(0.)),vec3(1./2.2));
  // A small height-dependent contact shadow separates a raised control from
  // its receiving panel. It occupies only uncovered pixels, never the face.
  float shadowSD=roundedBox(vLocal-vec2(height*.025,height*.16),halfSize,radius);
  float shadow=exp(-max(0.,shadowSD)/(1.+height*.12))*.095*(1.-coverage);
  vec3 shadowColor=mix(vec3(.14,.17,.20),vec3(.018,.025,.035),uDark);
  float alpha=coverage+shadow;
  return vec4((clamp(body,0.,1.)*coverage+shadowColor*shadow)*uOpacity,alpha*uOpacity);
}

void main(){
      if(uSpinner.x>.5){gl_FragColor=shadeSpinner();return;}
      if(uProgress.x>.5){gl_FragColor=shadeProgress();return;}
      if(uTrackPass>.5){
        vec4 paint=controlSubstratePaint(vScreen,.65);
        float alpha=paint.a*uOpacity;
        gl_FragColor=vec4(paint.rgb*alpha,alpha);return;
      }
      gl_FragColor=shadeNativeGlass();
    }


